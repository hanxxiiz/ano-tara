import { test } from 'node:test';
import assert from 'node:assert/strict';
import { prepareRankedCandidates } from './candidate-workflow.mjs';
import { phase4Context, phase4Config, phase4Options, mockCandidateFetch, restaurantRows } from './fixtures/candidate-discovery.mjs';

async function run(context = phase4Context, input = {}, config = phase4Config, options = phase4Options, overrides = {}) {
  const requests = [], original = globalThis.fetch;
  globalThis.fetch = mockCandidateFetch(requests, overrides);
  try { return { result: await prepareRankedCandidates(context, input, config, options), requests }; }
  finally { globalThis.fetch = original; }
}

test('balanced day obtains four activity selections, three restaurant selections and seven alternatives', async () => {
  const { result, requests } = await run();
  assert.equal(result.dayPlans[0].activityTarget.remainingCount, 4);
  assert.equal(result.pool.filter((candidate) => candidate.kind === 'restaurant').length, 6);
  assert.equal(result.pool.filter((candidate) => candidate.kind === 'attraction').length, 8);
  assert.equal(result.rankings.mode, 'groq');
  assert.equal(result.rankings.restaurants.length, 3);
  assert.equal(result.rankings.activities.length, 4);
  assert.equal(result.rankings.alternatives.restaurants.length + result.rankings.alternatives.activities.length, 7);
  assert.deepEqual(result.unresolved, []);
  assert.ok(result.pool.some((candidate) => candidate.activityMatches.some((match) => match.value === 'Museums')));
  assert.ok(result.pool.some((candidate) => candidate.activityMatches.some((match) => match.value === 'Sightseeing')));
  assert.ok(requests.every((request) => !request.url.includes('routing')));
  assert.ok(result.pool.every((candidate) => candidate.providerPlaceId && candidate.id && candidate.position));
});

test('whole-trip discovery reuses one pool and bounded query counts while reporting shared shortages', async () => {
  const context = structuredClone(phase4Context); context.trip.ends_at = '2027-01-17';
  const single = await run(context, { scope: 'day', selected_day: 2 });
  const whole = await run(context, { scope: 'trip' });
  assert.equal(single.result.dayPlans[0].dayNumber, 2);
  assert.equal(whole.result.dayPlans.length, 3);
  assert.equal(single.result.usage.tavilyRestaurant, whole.result.usage.tavilyRestaurant);
  assert.equal(single.result.usage.tomtomRestaurant, whole.result.usage.tomtomRestaurant);
  assert.equal(whole.result.pool.filter((candidate) => candidate.kind === 'restaurant').length, 6);
  assert.ok(whole.result.limitations.some((item) => item.code === 'shared_activity_pool_below_trip_target'));
});

test('TomTom-only discovery retains grounded candidates with unknown research evidence', async () => {
  const { result } = await run(phase4Context, {}, { ...phase4Config, tavilyKey: undefined });
  assert.ok(result.pool.length >= 14);
  assert.ok(result.pool.filter((candidate) => candidate.kind === 'restaurant').every((candidate) => candidate.suitability.provisional));
  assert.ok(result.limitations.some((item) => item.code === 'tavily_unconfigured'));
  assert.equal(result.usage.tavilyActivity, 0);
});

test('missing TomTom produces unresolved requirements instead of ungrounded AI venues', async () => {
  const { result } = await run(phase4Context, {}, { ...phase4Config, tomtomKey: undefined });
  assert.equal(result.pool.length, 0);
  assert.equal(result.rankings.mode, 'not_needed');
  assert.equal(result.usage.groq, 0);
  assert.ok(result.unresolved.some((requirement) => requirement.type === 'breakfast'));
});

test('smaller request and pool ceilings return bounded partial results', async () => {
  const { result } = await run(phase4Context, {}, phase4Config, { ...phase4Options, limits: { ...phase4Options.limits, maxCandidates: 4, tavilyActivity: 1, tavilyRestaurant: 1, tavilySupport: 0, tomtomActivity: 1, tomtomRestaurant: 1, tomtomIdentity: 0 } });
  assert.equal(result.pool.length, 4);
  assert.ok(result.pool.some((candidate) => candidate.kind === 'restaurant'));
  assert.ok(result.pool.some((candidate) => candidate.kind === 'attraction'));
  assert.equal(result.usage.tomtomIdentity, 0);
  assert.ok(result.unresolved.length > 0);
});

test('targeted initial enrichment is bounded and is not an additional discovery/replacement round', async () => {
  const { result, requests } = await run();
  assert.equal(result.usage.tavilySupport, 2);
  assert.ok(result.usage.tomtomActivity <= 3);
  assert.ok(result.usage.tomtomRestaurant <= 2);
  assert.ok(result.usage.tomtomIdentity <= 6);
  assert.equal(requests.filter((request) => request.url.includes('groq.com')).length, 1);
});

test('sensitive custom text, internal entry IDs, descriptions and credentials never appear in new external payloads or returned data', async () => {
  const context = structuredClone(phase4Context);
  context.groupProfile.activities.push({ value: 'My name is PRIVATE PERSON private@example.test', count: 1, percentage: 33.33 });
  context.groupProfile.requirementProfiles[0].allergies.push('Call 09123456789');
  context.existingItems.push({ id: 'private-entry-id', title: 'Private event', description: 'private@example.test', category: 'Activity', starts_at: '2027-01-14T10:00:00+08:00', ends_at: '2027-01-14T11:00:00+08:00' });
  const { result, requests } = await run(context);
  const externalBodies = JSON.stringify(requests.map((request) => request.body));
  for (const value of ['PRIVATE PERSON', 'private@example.test', 'private-entry-id', '09123456789', 'participantCount', 'participantDistribution', 'existingEntryId']) assert.ok(!externalBodies.includes(value), value);
  const response = JSON.stringify({ pool: result.pool, rankings: result.rankings, limitations: result.limitations });
  for (const secret of ['test-tomtom', 'test-tavily', 'test-groq']) assert.ok(!response.includes(secret));
  assert.ok(result.limitations.some((item) => item.code === 'custom_data_withheld'));
});

test('supported category fallback uses POI search within the same request ceiling', async () => {
  const requests = [], original = globalThis.fetch;
  globalThis.fetch = async (url) => {
    requests.push(String(url));
    return String(url).includes('categorySearch') ? Response.json({}, { status: 400 }) : Response.json({ results: restaurantRows });
  };
  try {
    const context = structuredClone(phase4Context);
    const result = await prepareRankedCandidates(context, {}, { tomtomKey: 'x' }, { ...phase4Options, limits: { minProviderIntervalMs: 0, tomtomActivity: 0, tomtomIdentity: 0 } });
    assert.equal(result.usage.tomtomRestaurant, 2);
    assert.equal(result.pool.filter((candidate) => candidate.kind === 'restaurant').length, 6);
    assert.ok(result.limitations.some((item) => item.code === 'category_search_fallback'));
    assert.ok(requests.some((url) => url.includes('poiSearch')));
  } finally { globalThis.fetch = original; }
});

test('rate limits stop further provider calls and preserve structured partial output', async () => {
  const original = globalThis.fetch; let tomtomCalls = 0;
  globalThis.fetch = async (url) => {
    if (String(url).includes('tomtom.com')) tomtomCalls++;
    return Response.json({}, { status: 429 });
  };
  try {
    const result = await prepareRankedCandidates(phase4Context, {}, phase4Config, { ...phase4Options, limits: { concurrency: 1, minProviderIntervalMs: 0 } });
    assert.equal(tomtomCalls, 1);
    assert.equal(result.pool.length, 0);
    assert.ok(result.limitations.some((item) => item.code === 'rate_limited'));
    assert.equal(result.usage.groq, 0);
  } finally { globalThis.fetch = original; }
});

test('fully occupied days perform no research, discovery, ranking or routing', async () => {
  const context = structuredClone(phase4Context);
  context.existingItems = [{ category: 'Activity', starts_at: '2027-01-15T07:00:00+08:00', ends_at: '2027-01-15T20:00:00+08:00' }];
  const { result, requests } = await run(context);
  assert.equal(requests.length, 0);
  assert.equal(result.pool.length, 0);
  assert.equal(result.unresolved.filter((item) => item.reason === 'insufficient_scheduling_capacity').length, 3);
});

test('zero candidate allocation performs no provider work and preserves unresolved needs', async () => {
  const { result, requests } = await run(phase4Context, {}, phase4Config, { ...phase4Options, limits: { minProviderIntervalMs: 0, maxCandidates: 0 } });
  assert.equal(requests.length, 0);
  assert.equal(result.pool.length, 0);
  assert.ok(result.unresolved.length > 0);
});
