import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadGenerationContext } from './context.mjs';
import { generateDraft } from './pipeline.mjs';
import { buildDayPlans } from './day-planning.mjs';
import { createCandidateRuntime } from './candidate-runtime.mjs';
import { GENERATION_LIMITS } from './pipeline.mjs';
import { validModelRanking } from './fixtures/candidate-discovery.mjs';

const id = '12345678-1234-1234-1234-123456789abc';
test('rejects unauthorized callers before privileged database access', async () => {
  const user = { auth: { getUser: async () => ({ data: { user: { id: 'u' } } }) },
    rpc: async () => ({ data: false }) };
  const privileged = { from: () => { throw new Error('must not read'); } };
  await assert.rejects(loadGenerationContext(user, privileged, id), /Organizer permission/);
});

test('rejects unauthenticated callers before checking permissions', async () => {
  const user = { auth: { getUser: async () => ({ data: { user: null } }) },
    rpc: () => { throw new Error('must not check'); } };
  await assert.rejects(loadGenerationContext(user, {}, id), /Authentication required/);
});

// Apply the same projections and filters as Supabase so eligibility assertions
// exercise the actual query construction, rather than a prefiltered fixture.
function clients(tables, errors = {}) {
  const queries = [];
  const user = { auth: { getUser: async () => ({ data: { user: { id: 'organizer' } } }) }, rpc: async () => ({ data: true }) };
  const service = { from(table) {
    const query = { table, filters: [] };
    queries.push(query);
    const execute = () => {
      const rows = (tables[table] ?? []).filter((row) => query.filters.every(([field, value, kind]) => kind === 'in' ? value.includes(row[field]) : row[field] === value))
        .map((row) => Object.fromEntries(query.columns.split(',').map((column) => [column, row[column]])));
      return { data: query.single ? rows[0] : rows, error: errors[table] ?? null };
    };
    const builder = {
      select(columns) { query.columns = columns; return builder; },
      eq(field, value) { query.filters.push([field, value, 'eq']); return builder; },
      in(field, value) { query.filters.push([field, value, 'in']); return builder; },
      single() { query.single = true; return builder; },
      then(resolve, reject) { return Promise.resolve(execute()).then(resolve, reject); },
    };
    return builder;
  } };
  return { user, service, queries };
}

function fixture() {
  return {
    trips: [{ id, group_id: 'group', destination_name: 'Cebu City', starts_at: '2027-01-15T00:00:00+08:00', ends_at: '2027-01-15T23:00:00+08:00', budget_per_person: 8000 }],
    trip_members: [
      ['one', 'active', 'going'], ['empty', 'active', 'going'], ['missing', 'active', 'going'],
      ['declined', 'active', 'not_going'], ['inactive-trip', 'left', 'going'], ['inactive-group', 'active', 'going'],
    ].map(([user_id, membership_status, response]) => ({ trip_id: id, user_id, membership_status, response })),
    group_members: ['one', 'empty', 'missing', 'declined', 'inactive-trip'].map((user_id) => ({ group_id: 'group', user_id, status: 'active' }))
      .concat([{ group_id: 'group', user_id: 'inactive-group', status: 'left' }]),
    member_preferences: [
      { user_id: 'one', preferred_activities: [' hiking ', 'HIKING'], dietary_preferences: ['vegan'], allergies: ['peanuts'], budget_min: 500, budget_max: 2000, travel_pace: 'relaxed', email: 'private@example.test' },
      { user_id: 'empty', preferred_activities: [], dietary_preferences: null, allergies: [], budget_min: null, budget_max: null, travel_pace: null },
      ...['declined', 'inactive-trip', 'inactive-group', 'unrelated'].map((user_id) => ({ user_id, preferred_activities: ['Must not appear'], budget_min: 0, budget_max: 0, travel_pace: 'packed' })),
    ],
    itinerary_items: [],
  };
}

test('only eligible Going group members contribute; missing rows differ from empty rows', async () => {
  const { user, service, queries } = clients(fixture());
  const result = await loadGenerationContext(user, service, id);
  assert.equal(result.groupProfile.participantCount, 3);
  assert.equal(result.groupProfile.preferenceCoverage.withPreferenceRows, 2);
  assert.equal(result.groupProfile.preferenceCoverage.missingPreferenceRows, 1);
  assert.deepEqual(result.groupProfile.activities, [{ value: 'Hiking', count: 1, percentage: 33.33 }]);
  assert.equal(result.groupProfile.pace.chosen, 'relaxed');
  assert.equal(result.groupProfile.budget.planningTarget, 8000);
  assert.equal(result.groupProfile.budget.participantMinimum, 2000);
  assert.deepEqual(result.groupProfile.budget.participantRanges, [{ min: 500, max: 2000, count: 1 }]);
  assert.equal(result.missingPreferences, 1);
  assert.deepEqual(queries.find((query) => query.table === 'member_preferences').filters, [['user_id', ['one', 'empty', 'missing'], 'in']]);
  assert.equal(queries.find((query) => query.table === 'member_preferences').columns, 'preferred_activities,dietary_preferences,allergies,budget_min,budget_max,travel_pace');
  // The legacy context shape remains compatible; the active pipeline does not send it.
  assert.deepEqual(result.preferences, { activities: [' hiking ', 'HIKING'], dietaryPreferences: ['vegan'], allergies: ['peanuts'], travelPaces: ['relaxed'], lowestBudget: 2000 });
  assert.ok(!JSON.stringify(result.groupProfile).includes('private@example.test'));
  assert.equal(result.trip.group_id, undefined);
});

test('participants without preference rows still produce a server-only profile and existing warning count', async () => {
  const tables = fixture();
  tables.member_preferences = [];
  const { user, service } = clients(tables);
  const result = await loadGenerationContext(user, service, id);
  assert.equal(result.missingPreferences, 3);
  assert.deepEqual(result.groupProfile.requirementProfiles, []);
  assert.equal(result.groupProfile.pace.defaulted, true);
  assert.equal(result.groupProfile.budget.planningTarget, 8000);
  assert.deepEqual(result.preferences, { activities: [], dietaryPreferences: [], allergies: [], travelPaces: [] });
});

test('no eligible members abort before preference retrieval', async () => {
  const tables = fixture();
  tables.group_members = [];
  const { user, service, queries } = clients(tables);
  await assert.rejects(loadGenerationContext(user, service, id), /No participating members/);
  assert.ok(!queries.some((query) => query.table === 'member_preferences'));
});

test('database errors are not mistaken for missing preference rows', async () => {
  const { user, service } = clients(fixture(), { member_preferences: { message: 'private database details' } });
  await assert.rejects(loadGenerationContext(user, service, id), /^Error: Unable to load trip context$/);
});

test('invalid trip IDs abort before authentication or database calls', async () => {
  await assert.rejects(loadGenerationContext({}, {}, 'invalid'), /Invalid trip ID/);
});

test('active pipeline minimizes provider preferences and excludes identities and private entries from payloads, logs and response', async () => {
  const tables = fixture();
  tables.itinerary_items = [{ trip_id: id, id: 'private-entry-id', title: 'Breakfast', category: 'Food', description: 'private meal notes', starts_at: '2027-01-15T07:00:00+08:00', ends_at: '2027-01-15T08:00:00+08:00' }];
  const { user, service, queries } = clients(tables);
  const context = await loadGenerationContext(user, service, id);
  assert.ok(queries.find((query) => query.table === 'itinerary_items').columns.split(',').includes('description'));
  const [plan] = buildDayPlans(context, { scope: 'day', selected_day: 1 });
  assert.equal(plan.meals[0].status, 'covered_existing');
  assert.equal(plan.meals[0].existingEntryId, 'private-entry-id');
  const originalFetch = globalThis.fetch;
  const originalInfo = console.info;
  const requests = [], logs = [];
  let groqCalls = 0;
  console.info = (...args) => logs.push(args);
  globalThis.fetch = async (url, options) => {
    requests.push({ url: String(url), body: options?.body });
    if (String(url).includes('groq.com')) {
      groqCalls++;
      const content = validModelRanking(JSON.parse(JSON.parse(options.body).messages[1].content));
      return Response.json({ choices: [{ finish_reason: 'stop', message: { content: JSON.stringify(content) } }] });
    }
    if (String(url).includes('tavily.com')) return Response.json({ results: [{ url: 'https://example.test/place', title: 'Place', content: 'Attraction in Cebu City' }] });
    if (String(url).includes('/routing/')) return Response.json({ routes: [{ summary: { travelTimeInSeconds: 600 } }] });
    if (String(url).includes('tomtom.com')) return Response.json({ results: [{ type: 'POI', id: 'place-one', poi: { name: 'Magellan Cross', classifications: [{ code: 'IMPORTANT_TOURIST_ATTRACTION' }] }, position: { lat: 10.3, lon: 123.9 }, address: { municipality: 'Cebu City' } }] });
    throw new Error('Unexpected provider');
  };
  try {
    const runtime = createCandidateRuntime({ ...GENERATION_LIMITS, minProviderIntervalMs: 0 });
    const result = await generateDraft(context, { scope: 'day', selected_day: 1 }, { groqKey: 'x', itineraryModel: 'i', tavilyKey: 'x', tomtomKey: 'x' }, { runtime });
    assert.equal(result.suggestions.length, 1);
    assert.ok(groqCalls >= 1 && groqCalls <= 3);
    const serialized = JSON.stringify({ requests, logs, result });
    for (const forbidden of ['groupProfile', 'participantDistribution', 'private@example.test', 'user_id', 'organizer', 'private-entry-id', 'private meal notes', 'boundaryAssumptions', id]) assert.ok(!serialized.includes(forbidden), forbidden);
    assert.ok(!JSON.stringify(result).includes('requirementProfiles'));
    const groqBodies = requests.filter((request) => request.url.includes('groq.com')).map((request) => JSON.parse(JSON.parse(request.body).messages[1].content));
    assert.ok(groqBodies.every((body) => body.preferences === undefined && body.requirementProfiles.some((profile) => profile.dietaryRequirements.includes('Vegan'))));
    assert.equal(result.warnings.filter((warning) => warning.includes('saved preferences')).length, 1);
  } finally {
    globalThis.fetch = originalFetch;
    console.info = originalInfo;
  }
});
