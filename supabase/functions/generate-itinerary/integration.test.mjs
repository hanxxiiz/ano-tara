import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { generateDraft, GENERATION_LIMITS } from './pipeline.mjs';
import { createCandidateRuntime } from './candidate-runtime.mjs';
import { buildDayPlans } from './day-planning.mjs';
import { phase4Context, phase4Config, phase4Options, mockCandidateFetch, activityRows, restaurantRows } from './fixtures/candidate-discovery.mjs';

export async function runPipeline({ context = structuredClone(phase4Context), input = { scope: 'trip' }, intercept, limits = {}, config = phase4Config } = {}) {
  const requests = [], original = globalThis.fetch;
  const runtime = createCandidateRuntime({ ...GENERATION_LIMITS, minProviderIntervalMs: 0, ...limits }, { now: phase4Options.now });
  const search = mockCandidateFetch(requests);
  globalThis.fetch = async (url, options = {}) => {
    const intercepted = await intercept?.(new URL(url), options, requests);
    if (intercepted) { requests.push({ url: String(url), body: options.body ? JSON.parse(options.body) : null }); return intercepted; }
    if (String(url).includes('/routing/')) {
      requests.push({ url: String(url) });
      return Response.json({ routes: [{ summary: { travelTimeInSeconds: 600 } }] });
    }
    return search(url, options);
  };
  try { return { result: await generateDraft(context, input, config, { runtime }), runtime, requests }; }
  finally { globalThis.fetch = original; }
}

test('active entrypoint uses authorized handler and completed pipeline; legacy cap is absent', async () => {
  const index = await readFile(new URL('./index.ts', import.meta.url), 'utf8');
  const handler = await readFile(new URL('./handler.mjs', import.meta.url), 'utf8');
  const pipeline = await readFile(new URL('./pipeline.mjs', import.meta.url), 'utf8');
  assert.match(index, /Deno\.serve\(createGenerationHandler/);
  assert.match(handler, /anotara_request_itinerary_generation/);
  for (const stage of ['prepareRankedCandidates', 'constructSchedule', 'replaceCandidates']) assert.match(pipeline, new RegExp(`await ${stage}`));
  assert.doesNotMatch(pipeline, /findPlace|plan\.activities|length >= 4/);
});

test('complete active pipeline returns four activities plus breakfast, lunch, dinner with grounded reasons and provisional warnings', async () => {
  const { result, runtime, requests } = await runPipeline();
  assert.equal(result.schema_version, 2);
  assert.equal(result.suggestions.length, 7);
  assert.equal(result.suggestions.filter((item) => item.category === 'Activity').length, 4);
  assert.deepEqual(result.suggestions.filter((item) => item.meal_type).map((item) => item.meal_type), ['breakfast', 'lunch', 'dinner']);
  assert.equal(result.partial, false);
  assert.equal(result.replacement_rounds, 0);
  assert.deepEqual(result.days[0].unresolved_requirements, []);
  assert.deepEqual(result.days[0].meals.map((meal) => meal.status), ['scheduled', 'scheduled', 'scheduled']);
  for (const item of result.suggestions) {
    assert.ok(item.reason.includes('TomTom'));
    assert.ok(Number.isFinite(item.latitude) && Number.isFinite(item.longitude));
    assert.ok(item.warnings.some((warning) => warning.includes('Opening hours')));
    if (item.meal_type) {
      assert.equal(item.category, 'Food'); assert.equal(item.provisional, true);
      assert.ok(item.warnings.some((warning) => warning.includes('not confirmed allergy-safe')));
      assert.ok(item.warnings.some((warning) => warning.includes('Dietary suitability')));
    }
  }
  assert.equal(requests.length, Object.values(runtime.usage).reduce((sum, count) => sum + count, 0));
  for (const bucket of Object.keys(result.usage)) assert.ok(result.usage[bucket] <= runtime.limits[bucket]);
  assert.equal(requests.filter((request) => request.url.includes('groq.com')).length, 1);
  const golden = JSON.parse(await readFile(new URL('../../../test/fixtures/ai_itinerary_response.json', import.meta.url), 'utf8'));
  assert.deepEqual(result, golden); // The actual server contract is also parsed by Flutter tests.
});

test('Groq and Tavily failures retain grounded recommendations through deterministic fallback', async () => {
  const { result } = await runPipeline({ intercept: (url) => /groq|tavily/.test(url.hostname) ? new Response('', { status: 429 }) : null });
  assert.ok(result.suggestions.length > 4);
  assert.equal(result.research_mode, 'fallback');
  assert.ok(result.warnings.some((warning) => warning.includes('Web research')));
});

test('routing limits preserve recommendations with estimated transfers and explicit warnings', async () => {
  const { result } = await runPipeline({ limits: { tomtomRouting: 0 } });
  assert.ok(result.suggestions.length > 0);
  assert.equal(result.usage.tomtomRouting, 0);
  assert.ok(result.suggestions.some((item) => item.warnings.some((warning) => warning.includes('Travel time could not be verified'))));
});

test('failed grounding returns an empty partial review with explicit day requirements and bounded requests', async () => {
  const { result, requests, runtime } = await runPipeline({ intercept: (url) => url.hostname === 'api.tomtom.com' ? new Response('', { status: 429 }) : null });
  assert.deepEqual(result.suggestions, []); assert.equal(result.partial, true);
  assert.equal(result.days[0].unresolved_requirements.length, 7);
  assert.ok(result.days[0].unresolved_requirements.every((requirement) => requirement.message.includes('remains unfilled')));
  assert.ok(requests.filter((request) => request.url.includes('tomtom.com')).length <= runtime.limits.concurrency);
});

test('limited candidates return usable partial results; replacements remain request-wide and accepted visits survive', async () => {
  const { result, requests } = await runPipeline({ intercept: (url) => url.hostname === 'api.tomtom.com' && url.pathname.includes('/search/')
    ? Response.json({ results: [activityRows[0], restaurantRows[0]] }) : null });
  assert.ok(result.suggestions.length > 0 && result.suggestions.length < 7);
  assert.equal(result.partial, true);
  assert.equal(result.replacement_rounds, 2);
  assert.equal(new Set(result.suggestions.map((item) => item.provider_place_id)).size, result.suggestions.length);
  assert.ok(result.days[0].unresolved_requirements.some((requirement) => requirement.reasons.includes('replacement:request_wide_round_limit')));
  assert.equal(requests.filter((request) => request.url.includes('groq.com')).length, 3);
});

test('single-day scope uses the server trip dates and ignores client budgets, entries and provider limits', async () => {
  const context = structuredClone(phase4Context);
  context.trip.ends_at = '2027-01-16T00:00:00+08:00';
  const { result } = await runPipeline({ context, input: { scope: 'day', selected_day: 2, destination: 'Wrong place', existing_items: [], provider_limits: { groq: 0 }, budget: 0 } });
  assert.deepEqual(result.days.map((day) => [day.day_number, day.date]), [[2, '2027-01-16']]);
  assert.ok(result.suggestions.every((item) => item.day_number === 2));
  assert.equal(result.usage.groq, 1);
});

test('whole-trip generation preserves existing entries and allocates one shared provider budget', async () => {
  const context = structuredClone(phase4Context);
  context.trip.ends_at = '2027-01-16T00:00:00+08:00';
  context.existingItems = [{ id: 'private-manual', category: 'Food', title: 'Breakfast', location_name: 'Existing cafe', starts_at: '2027-01-15T07:00:00+08:00', ends_at: '2027-01-15T08:00:00+08:00', latitude: 16.41, longitude: 120.6 },
    { id: 'private-custom', category: 'Custom', title: 'Existing custom entry', starts_at: '2027-01-15T12:15:00+08:00', ends_at: '2027-01-15T12:45:00+08:00' }];
  const before = structuredClone(context.existingItems);
  const { result } = await runPipeline({ context });
  assert.deepEqual(context.existingItems, before);
  assert.equal(result.days.length, 2);
  assert.equal(result.days[0].meals[0].status, 'covered_existing');
  assert.ok(result.days[0].warnings.some((warning) => warning.includes('unknown category')));
  assert.ok(!result.days[1].warnings.some((warning) => warning.includes('unknown category')));
  assert.ok(!result.suggestions.some((item) => item.day_number === 1 && item.meal_type === 'breakfast'));
  assert.ok(!JSON.stringify(result).includes('private-manual'));
  assert.ok(result.replacement_rounds <= 2);
  assert.ok(result.usage.tomtomRouting <= GENERATION_LIMITS.tomtomRouting);
});

test('saved provisional meals retain their planned meal identity on the next generation', () => {
  const context = structuredClone(phase4Context);
  context.existingItems = [{ id: 'saved-meal', category: 'Food', title: 'Venue name',
    description: 'Planned meal: breakfast.\nDietary suitability is unconfirmed. Contact the restaurant.',
    starts_at: '2027-01-15T07:00:00+08:00', ends_at: '2027-01-15T08:00:00+08:00' }];
  assert.equal(buildDayPlans(context)[0].meals[0].status, 'covered_existing');
});

test('deadline includes time spent authorizing and loading context before runtime creation', async () => {
  const original = globalThis.fetch;
  globalThis.fetch = () => { throw new Error('must not call providers after deadline'); };
  try {
    const result = await generateDraft(phase4Context, { scope: 'trip' }, phase4Config, { startedAt: Date.now() - 100000 });
    assert.equal(result.partial, true); assert.deepEqual(result.suggestions, []);
    assert.ok(Object.values(result.usage).every((count) => count === 0));
  } finally { globalThis.fetch = original; }
});
