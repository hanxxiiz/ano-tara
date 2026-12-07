import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildDayPlans } from './day-planning.mjs';
import { buildGroupProfile } from './preferences.mjs';
import { buildResearchPlan } from './targeted-research.mjs';
import { buildCandidate, classifyCandidate, deduplicatePlaces, discoverCandidatePool, discoverTomTom, matchResearchPlaces } from './candidates.mjs';
import { createCandidateRuntime } from './candidate-runtime.mjs';
import { phase4Context, phase4Config, phase4Options, poi, mockCandidateFetch } from './fixtures/candidate-discovery.mjs';

function setup(rows = [{ dietary_preferences: ['Vegan'], allergies: ['Peanuts'] }]) {
  const context = structuredClone(phase4Context);
  context.groupProfile = buildGroupProfile({ participantCount: rows.length, preferenceRows: rows });
  const runtime = createCandidateRuntime(phase4Options.limits, { now: phase4Options.now });
  return { context, runtime, plan: buildResearchPlan(context, buildDayPlans(context)) };
}
const source = (excerpt, id = 'source-one', title = 'Fixture Cafe') => ({ id, title, url: `https://example.test/${id}`, excerpt, retrievedAt: '2027-01-01T00:00:00Z' });
function candidate(sources = [], rows, row = poi('fixture', 'Fixture Cafe')) {
  const { context, runtime, plan } = setup(rows);
  const places = deduplicatePlaces([row]);
  return buildCandidate(places[0], places, sources, context, plan, runtime, 0);
}
async function withFetch(fetch, work) {
  const original = globalThis.fetch; globalThis.fetch = fetch;
  try { await work(); } finally { globalThis.fetch = original; }
}

test('classification relies on provider codes; search labels cannot turn an unknown POI into a restaurant', () => {
  assert.equal(classifyCandidate(poi('r', 'Restaurant Name')).kind, 'restaurant');
  assert.equal(classifyCandidate(poi('a', 'Museum', 'MUSEUM')).kind, 'attraction');
  assert.equal(classifyCandidate(poi('h', 'Hotel', 'HOTEL_MOTEL')).kind, 'accommodation');
  assert.equal(classifyCandidate(poi('u', 'Restaurant Name', null)).kind, 'other');
  assert.equal(classifyCandidate(poi('c', 'Cafe', 'CAFE_PUB')).kind, 'other');
  const ambiguous = poi('multi', 'Hotel Restaurant');
  ambiguous.poi.classifications.push({ code: 'HOTEL_MOTEL' });
  assert.equal(classifyCandidate(ambiguous).ambiguous, true);
  const numeric = poi('numeric', 'Restaurant', null); numeric.poi.categorySet = [{ id: 7315 }];
  assert.equal(classifyCandidate(numeric).kind, 'restaurant');
});

test('deduplicates provider IDs and reliable aliases while preserving separate branch locations', () => {
  const first = poi('one', 'Fixture Cafe');
  const alias = { ...structuredClone(first), id: 'alias' };
  const branch = poi('two', 'Fixture Cafe', 'RESTAURANT', { position: { lat: 16.42, lon: 120.61 }, address: { municipality: 'Baguio', freeformAddress: 'Different Road, Baguio' } });
  const places = deduplicatePlaces([first, first, alias, branch]);
  assert.equal(places.length, 2);
  assert.ok(places.some((place) => place.ids.length === 2));
});

test('conflicting coordinates for one provider ID make its candidate ineligible', () => {
  const { context, runtime, plan } = setup();
  const first = poi('one', 'Fixture Cafe');
  const places = deduplicatePlaces([first, { ...first, position: { lat: 16.5, lon: 120.7 } }], runtime);
  const built = buildCandidate(places[0], places, [], context, plan, runtime, 0);
  assert.equal(built.suitability.eligible, false);
  assert.ok(built.suitability.rejectionReasons.includes('provider_identity_conflict'));
});

test('geographic discovery rejects remote and non-POI results and uses hard radius constraints', async () => {
  const { context, runtime, plan } = setup();
  const requests = [];
  await withFetch(mockCandidateFetch(requests, { tomtom: () => [poi('local', 'Local Cafe'), poi('remote', 'Remote Cafe', 'RESTAURANT', { position: { lat: 14.6, lon: 121 } }), { ...poi('address', 'Address'), type: 'Point Address' }] }), async () => {
    const rows = await discoverTomTom(plan, context, phase4Config, runtime);
    assert.ok(rows.length > 0 && rows.every((row) => row.id === 'local'));
    assert.ok(requests.every((request) => new URL(request.url).searchParams.get('radius') === '40000'));
    assert.ok(requests.every((request) => new URL(request.url).searchParams.get('openingHours') === 'nextSevenDays'));
  });
});

test('without trip coordinates discovery uses POI searches and validates locality', async () => {
  const { context, runtime, plan } = setup();
  delete context.trip.destination_latitude; delete context.trip.destination_longitude;
  const requests = [];
  await withFetch(mockCandidateFetch(requests, { tomtom: () => [poi('local', 'Local Cafe'), poi('wrong', 'Wrong Cafe', 'RESTAURANT', { address: { municipality: 'Manila' } })] }), async () => {
    const rows = await discoverTomTom(plan, context, phase4Config, runtime);
    assert.ok(rows.every((row) => row.id === 'local'));
    assert.ok(requests.every((request) => request.url.includes('/poiSearch/')));
  });
});

test('research names must uniquely match a real local POI; ambiguous branch names are not guessed', async () => {
  const { context, runtime, plan } = setup();
  const first = poi('first', 'Fixture Cafe');
  const branch = poi('second', 'Fixture Cafe', 'RESTAURANT', { position: { lat: 16.43, lon: 120.61 } });
  await withFetch(async () => Response.json({ results: [first, branch] }), async () => {
    assert.deepEqual(await matchResearchPlaces([source('Fixture Cafe is listed.')], [], plan, context, phase4Config, runtime), []);
    assert.equal(runtime.usage.tomtomIdentity, 1);
    assert.ok(runtime.limitations.some((item) => item.code === 'ambiguous_named_place'));
  });
});

test('unique research matches ground their identity and identical result rows do not create ambiguity', async () => {
  const { context, runtime, plan } = setup();
  const row = poi('one', 'Fixture Cafe');
  await withFetch(async () => Response.json({ results: [row, row] }), async () => {
    const matched = await matchResearchPlaces([source('Fixture Cafe is listed.')], [], plan, context, phase4Config, runtime);
    assert.equal(matched.length, 1);
    assert.equal(matched[0].id, 'one');
  });
});

test('missing or unsupported category data stays explicit and ineligible for meal ranking', () => {
  const result = candidate([source('Fixture Cafe offers vegan options.')], undefined, poi('unknown', 'Fixture Cafe', null));
  assert.equal(result.kind, 'other');
  assert.equal(result.suitability.eligible, false);
  assert.equal(result.categoryEvidence.ambiguous, true);
});

test('provider identity confirms no menus, allergens, affordability or future opening hours', () => {
  const result = candidate();
  assert.equal(result.evidence.find((item) => item.claim === 'place_identity_and_location').status, 'confirmed');
  assert.equal(result.evidence.find((item) => item.claim === 'reported_price').status, 'unknown');
  assert.equal(result.evidence.find((item) => item.claim === 'reported_opening_hours').status, 'unknown');
  assert.equal(result.evidence.find((item) => item.claim === 'allergen_handling').status, 'unknown');
  assert.equal(result.suitability.provisional, true);
});

test('dietary evidence references a subject-specific supporting statement, not just a source URL', () => {
  const unrelated = candidate([source('A different place offers vegan options.')]);
  assert.equal(unrelated.evidence.find((item) => item.claim === 'dietary_options_reported').status, 'unknown');
  const supported = candidate([source('Fixture Cafe offers vegan options.')]);
  const claim = supported.evidence.find((item) => item.claim === 'dietary_options_reported');
  assert.equal(claim.status, 'confirmed');
  assert.equal(claim.basis, 'research');
  assert.deepEqual(claim.sourceIds, ['source-one']);
  assert.equal(claim.details.excerpt, 'Fixture Cafe offers vegan options.');
  assert.equal(supported.suitability.profileResults[0].status, 'unknown');
});

test('documented dietary and allergen incompatibilities reject restaurants despite positive fit', () => {
  for (const statement of ['Fixture Cafe cannot accommodate vegan diets.', 'Fixture Cafe does not offer vegan options.', 'Fixture Cafe does not serve vegan dishes.', 'Fixture Cafe cannot accommodate peanut allergies.']) {
    const result = candidate([source(statement)]);
    assert.equal(result.suitability.eligible, false, statement);
    assert.equal(result.suitability.provisional, false);
    assert.ok(result.evidence.some((claim) => claim.status === 'contradicted' && claim.basis === 'research'));
  }
});

test('unknown allergy handling stays provisional even with a claimed peanut-free vegan option', () => {
  const result = candidate([source('Fixture Cafe offers vegan options. Fixture Cafe offers a vegan and peanut-free meal.')]);
  assert.equal(result.suitability.eligible, true);
  assert.equal(result.suitability.profileResults[0].status, 'unknown');
  assert.ok(result.suitability.confirmationRequirements.some((item) => item.code === 'direct_allergen_and_combined_option_confirmation'));
  assert.ok(!result.evidence.some((item) => item.claim === 'allergen_handling' && item.status === 'confirmed'));
});

test('separate dietary options do not establish a combined requirement option', () => {
  const rows = [{ dietary_preferences: ['Vegan', 'Gluten-free'], allergies: [] }];
  const separate = candidate([source('Fixture Cafe offers vegan options. Fixture Cafe offers gluten-free meals.')], rows);
  assert.equal(separate.suitability.profileResults[0].status, 'unknown');
  const combined = candidate([source('Fixture Cafe offers a vegan and gluten-free meal.')], rows);
  assert.equal(combined.suitability.profileResults[0].status, 'confirmed');
  assert.equal(combined.suitability.profileResults[0].scope, 'reported_option_only');
  assert.equal(combined.suitability.provisional, true);
});

test('different options can satisfy different anonymous dietary combinations', () => {
  const result = candidate([source('Fixture Cafe offers a vegan meal. Fixture Cafe offers a pescatarian meal.')], [{ dietary_preferences: ['Vegan'] }, { dietary_preferences: ['Pescatarian'] }]);
  assert.ok(result.suitability.profileResults.every((profile) => profile.status === 'confirmed'));
  assert.equal(result.suitability.eligible, true);
});

test('missing rows and empty preferences never become proof that restrictions are absent', () => {
  const { context, runtime } = setup([{}]);
  context.groupProfile = buildGroupProfile({ participantCount: 2, preferenceRows: [{}] });
  const plan = buildResearchPlan(context, buildDayPlans(context));
  const places = deduplicatePlaces([poi('r', 'Fixture Cafe')]);
  const result = buildCandidate(places[0], places, [], context, plan, runtime, 0);
  assert.equal(result.suitability.provisional, true);
  assert.ok(result.suitability.confirmationRequirements.some((item) => item.code === 'participant_preferences_missing'));
  assert.ok(result.suitability.confirmationRequirements.some((item) => item.code.startsWith('empty_preferences')));
});

test('shared brand evidence is not silently applied to multiple branches', () => {
  const { context, runtime, plan } = setup();
  const places = deduplicatePlaces([poi('a', 'Fixture Cafe'), poi('b', 'Fixture Cafe', 'RESTAURANT', { position: { lat: 16.43, lon: 120.61 }, address: { municipality: 'Baguio', freeformAddress: 'Branch Two, Baguio' } })]);
  const result = buildCandidate(places[0], places, [source('Fixture Cafe offers vegan options.')], context, plan, runtime, 0);
  assert.equal(result.evidence.find((item) => item.claim === 'dietary_options_reported').status, 'unknown');
});

test('opening hours retain dates and timezone, and reported admission prices retain units and source', () => {
  const row = poi('m', 'Fixture Cafe', 'MUSEUM');
  row.poi.openingHours = { mode: 'nextSevenDays', timeRanges: [{ startTime: { date: '2027-01-01', hour: 9, minute: 0 }, endTime: { date: '2027-01-01', hour: 17, minute: 0 } }] };
  row.poi.timeZone = { ianaId: 'Asia/Manila' };
  const result = candidate([source('Fixture Cafe admission fee is PHP 200 per person.')], undefined, row);
  const hours = result.evidence.find((item) => item.claim === 'reported_opening_hours');
  assert.equal(hours.status, 'confirmed');
  assert.equal(hours.details.ranges[0].end.hour, 17);
  assert.equal(hours.details.timeZone, 'Asia/Manila');
  const price = result.evidence.find((item) => item.claim === 'reported_price');
  assert.equal(price.details.amount, 200);
  assert.equal(price.details.unit, 'admission_per_person');
  assert.equal(price.basis, 'research');
  assert.equal(result.estimatedVisitDuration.verified, false);
});

test('reported visit duration stays an estimate and can exclude a candidate from short requested days', () => {
  const { context, runtime, plan } = setup();
  plan.days[0].maximumFreeInterval = 90;
  const places = deduplicatePlaces([poi('museum', 'Fixture Cafe', 'MUSEUM')]);
  const result = buildCandidate(places[0], places, [source('Fixture Cafe typical visit takes 180 minutes.')], context, plan, runtime, 0);
  assert.deepEqual(result.estimatedVisitDuration, { minutes: 180, basis: 'research_estimate', verified: false });
  assert.equal(result.dayFit[0].activity, 'exceeds_estimated_free_interval');
  assert.equal(result.suitability.eligible, false);
});

test('reported single costs flag affordability concerns without inventing daily allocations or compliance', () => {
  const { context, runtime, plan } = setup();
  plan.budget.planningTarget = 8000; plan.budget.participantMinimum = 2000;
  const places = deduplicatePlaces([poi('r', 'Fixture Cafe')]);
  const result = buildCandidate(places[0], places, [source('Fixture Cafe meal price is PHP 3000 per person.')], context, plan, runtime, 0);
  assert.equal(result.affordability.exceedsTripTarget, false);
  assert.equal(result.affordability.exceedsParticipantMinimum, true);
  assert.equal(result.affordability.complianceVerified, false);
  assert.equal(result.suitability.eligible, true);
  assert.ok(result.availableReasonCodes.includes('affordability_review'));
});

test('multiple supporting sources merge and a reported permanent closure prevents selection', () => {
  const result = candidate([source('Fixture Cafe offers vegan options.', 'menu'), source('Fixture Cafe is permanently closed.', 'closure')]);
  assert.ok(result.sources.some((item) => item.id === 'menu'));
  assert.ok(result.sources.some((item) => item.id === 'closure'));
  assert.equal(result.suitability.eligible, false);
  assert.ok(result.suitability.rejectionReasons.includes('reported_permanent_closure'));
});

test('existing restaurants remain available with internal repeat-visit metadata and no entry IDs', () => {
  const { context, runtime, plan } = setup();
  const row = poi('r', 'Fixture Cafe');
  context.existingItems = [{ id: 'private-entry-id', location_name: row.poi.name, latitude: row.position.lat, longitude: row.position.lon }];
  const places = deduplicatePlaces([row]);
  const result = buildCandidate(places[0], places, [], context, plan, runtime, 0);
  assert.equal(result.existingVisits.matchedCount, 1);
  assert.equal(result.suitability.eligible, true);
  assert.ok(!JSON.stringify(result).includes('private-entry-id'));
});

test('pool exhaustion and ungrounded research produce explicit unresolved requirements', async () => {
  const requests = [];
  await withFetch(mockCandidateFetch(requests, { tomtom: () => [] }), async () => {
    const result = await discoverCandidatePool(phase4Context, buildDayPlans(phase4Context), phase4Config, phase4Options);
    assert.equal(result.pool.length, 0);
    assert.ok(result.unresolved.some((item) => item.reason === 'no_eligible_grounded_restaurant'));
    assert.ok(result.limitations.some((item) => item.code === 'activity_pool_below_goal'));
    assert.ok(result.usage.tomtomIdentity <= 6);
  });
});
