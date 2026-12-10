import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildDayPlans } from './day-planning.mjs';
import { buildResearchPlan } from './targeted-research.mjs';
import { createCandidateRuntime } from './candidate-runtime.mjs';
import { buildCandidate, deduplicatePlaces } from './candidates.mjs';
import { buildRankingPayload, deterministicRanking, rankCandidates, validateRankingResponse } from './candidate-ranking.mjs';
import { phase4Context, phase4Config, phase4Options, restaurantRows, activityRows, validModelRanking, mockCandidateFetch } from './fixtures/candidate-discovery.mjs';

function discovery(overrides = {}) {
  const runtime = createCandidateRuntime({ ...phase4Options.limits, ...overrides }, { now: phase4Options.now });
  const context = structuredClone(phase4Context);
  const plan = buildResearchPlan(context, buildDayPlans(context), runtime.limits);
  const places = deduplicatePlaces([...restaurantRows, ...activityRows]);
  const pool = places.map((place, index) => buildCandidate(place, places, [], context, plan, runtime, index));
  return { context, runtime, plan, pool };
}

test('ranking payload is bounded and projects no full profiles, identifiers or raw research excerpts', () => {
  const input = discovery({ maxInputCharacters: 8000 });
  const payload = buildRankingPayload(input.context, input);
  assert.ok(payload.candidates.length < input.pool.length);
  assert.ok(input.runtime.limitations.some((item) => item.code === 'ranking_input_ceiling'));
  for (const key of ['participantCount', 'participantDistribution', 'participantRanges', 'existingEntryId', 'providerPlaceId', 'excerpt', 'url']) assert.ok(!JSON.stringify(payload).includes(`"${key}"`));
  assert.equal(payload.budget.scope, 'whole_trip_per_person');
  assert.ok(payload.requirementProfiles.every((profile) => !Object.hasOwn(profile, 'count')));
});

test('accepts supplied eligible IDs with grounded reason codes and internal score labels', () => {
  const input = discovery();
  const payload = buildRankingPayload(input.context, input);
  const result = validateRankingResponse(validModelRanking(payload), input.pool, payload);
  assert.equal(result.restaurants.length, 3);
  assert.equal(result.activities.length, 4);
  assert.ok(result.activities.every((item) => item.scoreKind === 'internal_preference_fit' && item.durationBasis === 'ai_inference'));
});

const invalidChanges = [
  ['unknown IDs', (value) => { value.restaurants[0].candidateId = 'invented'; }],
  ['fabricated destination names', (value) => { value.restaurants[0].name = 'Invented Restaurant'; }],
  ['unsupported source references', (value) => { value.restaurants[0].sourceIds = ['fake-source']; }],
  ['unsupported allergy verification', (value) => { value.restaurants[0].allergySafe = true; }],
  ['unsupported verification reason', (value) => { value.restaurants[0].reasonCodes = ['verified_allergen_safe']; }],
  ['wrong candidate kind', (value) => { value.restaurants[0].candidateId = value.activities[0].candidateId; }],
  ['duplicate selection', (value) => { value.restaurants[1] = { ...value.restaurants[0] }; }],
  ['duplicate alternative', (value) => { value.alternatives.restaurants.push(value.restaurants[0].candidateId); }],
  ['missing fields', (value) => { delete value.restaurants[0].sourceIds; }],
  ['invalid fields', (value) => { value.activities[0].preferenceFitScore = 'five'; }],
  ['invalid durations', (value) => { value.activities[0].estimatedDurationMinutes = 0; }],
  ['unsupported meal types', (value) => { value.restaurants[0].mealTypes = ['brunch']; }],
  ['unsupported factual price', (value) => { value.restaurants[0].price = 100; }],
  ['missing arrays', (value) => { delete value.alternatives.activities; }],
  ['free-form claims', (value) => { value.activities[0].reasonCodes = ['best five star venue']; }],
];
for (const [label, change] of invalidChanges) test(`deterministically rejects ${label}`, () => {
  const input = discovery(), payload = buildRankingPayload(input.context, input), value = validModelRanking(payload);
  change(value);
  assert.throws(() => validateRankingResponse(value, input.pool, payload), /Invalid candidate ranking/);
});

test('eligibility overrides even an otherwise valid high-score model selection', () => {
  const input = discovery(), payload = buildRankingPayload(input.context, input), value = validModelRanking(payload);
  input.pool.find((candidate) => candidate.id === value.restaurants[0].candidateId).suitability.eligible = false;
  value.restaurants[0].preferenceFitScore = 100;
  assert.throws(() => validateRankingResponse(value, input.pool, payload), /Invalid candidate ranking/);
  const fallback = deterministicRanking(input.pool, input.plan);
  assert.ok(!fallback.restaurants.some((item) => item.candidateId === value.restaurants[0].candidateId));
});

test('dietary reasons require their actual supporting source, including combined-option evidence', () => {
  const input = discovery();
  const candidate = input.pool.find((item) => item.kind === 'restaurant');
  candidate.evidence.push({ claim: 'combined_dietary_option_reported', status: 'confirmed', basis: 'research', sourceIds: ['menu-source'] });
  candidate.availableReasonCodes.push('dietary_options_reported');
  const payload = buildRankingPayload(input.context, input), value = validModelRanking(payload);
  const row = value.restaurants.find((item) => item.candidateId === candidate.id);
  row.reasonCodes = ['dietary_options_reported']; row.sourceIds = ['menu-source'];
  assert.doesNotThrow(() => validateRankingResponse(value, input.pool, payload));
  row.sourceIds = candidate.evidence[0].sourceIds;
  assert.throws(() => validateRankingResponse(value, input.pool, payload), /Invalid candidate ranking/);
});

test('model cannot reference a grounded candidate excluded by the input ceiling', () => {
  const input = discovery({ maxInputCharacters: 8000 }), payload = buildRankingPayload(input.context, input), value = validModelRanking(payload);
  const omitted = input.pool.find((candidate) => candidate.kind === 'restaurant' && !payload.candidates.some((item) => item.id === candidate.id));
  assert.ok(omitted);
  value.alternatives.restaurants.push(omitted.id);
  assert.throws(() => validateRankingResponse(value, input.pool, payload), /Invalid candidate ranking/);
});

test('valid Groq output retains every unused candidate as an alternative without rescheduling', async () => {
  const input = discovery(), requests = [], original = globalThis.fetch;
  globalThis.fetch = mockCandidateFetch(requests, { ranking: (payload) => ({ ...validModelRanking(payload), alternatives: { restaurants: [], activities: [] } }) });
  try {
    const ranked = await rankCandidates(input.context, input, phase4Config);
    assert.equal(ranked.mode, 'groq');
    assert.equal(ranked.alternatives.restaurants.length + ranked.alternatives.activities.length, 7);
    assert.equal(input.runtime.usage.groq, 1);
    assert.ok(!JSON.stringify(ranked).includes('startTime'));
  } finally { globalThis.fetch = original; }
});

for (const [label, overrides, limitCode] of [
  ['malformed JSON', { ranking: () => '{"restaurants":[' }, 'ranking_invalid'],
  ['valid JSON with truncation finish reason', { finishReason: 'length' }, 'ranking_incomplete'],
  ['unsupported verification fields', { ranking: (payload) => { const value = validModelRanking(payload); value.restaurants[0].verified = true; return value; } }, 'ranking_invalid'],
]) test(`${label} returns safe backend rankings`, async () => {
  const input = discovery(), original = globalThis.fetch;
  globalThis.fetch = mockCandidateFetch([], overrides);
  try {
    const ranked = await rankCandidates(input.context, input, phase4Config);
    assert.equal(ranked.mode, 'deterministic_fallback');
    assert.ok(ranked.restaurants.every((item) => item.selectionSource === 'backend'));
    assert.ok(input.runtime.limitations.some((item) => item.code === limitCode));
  } finally { globalThis.fetch = original; }
});

test('unconfigured Groq preserves eligible candidates and does not issue a request', async () => {
  const input = discovery();
  const ranked = await rankCandidates(input.context, input, {});
  assert.equal(ranked.mode, 'deterministic_fallback');
  assert.equal(input.runtime.usage.groq, 0);
});
