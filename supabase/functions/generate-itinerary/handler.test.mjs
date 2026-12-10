import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createGenerationHandler } from './handler.mjs';
import { phase4Context, mockCandidateFetch, activityRows, restaurantRows } from './fixtures/candidate-discovery.mjs';

const tripId = '12345678-1234-1234-1234-123456789abc';
function backend({ authenticated = true, organizer = true, quotaError = false, requestError = null, eligible = true, databaseError = false } = {}) {
  const events = [], queries = [], charges = [];
  const values = { SUPABASE_URL: 'https://example.test', SUPABASE_ANON_KEY: 'anon', SUPABASE_SERVICE_ROLE_KEY: 'service',
    GROQ_API_KEY: 'groq', GROQ_ITINERARY_MODEL: 'test-model', TAVILY_API_KEY: 'tavily', TOMTOM_API_KEY: 'tomtom' };
  const tables = {
    trips: [{ id: tripId, group_id: 'private-group', ...phase4Context.trip }],
    trip_members: [{ trip_id: tripId, user_id: 'eligible', membership_status: 'active', response: eligible ? 'going' : 'not_going' },
      { trip_id: tripId, user_id: 'declined', membership_status: 'active', response: 'not_going' }],
    group_members: [{ group_id: 'private-group', user_id: 'eligible', status: 'active' }, { group_id: 'private-group', user_id: 'declined', status: 'active' }],
    member_preferences: [{ user_id: 'eligible', preferred_activities: ['Nature Trips', 'Museums', 'Sightseeing'], dietary_preferences: ['Vegan'], allergies: ['Peanuts'], budget_preference: 2000, travel_pace: 'balanced' },
      { user_id: 'declined', preferred_activities: ['must-not-send'], travel_pace: 'packed' }],
    itinerary_items: [],
  };
  const user = {
    auth: { getUser: async () => { events.push('auth'); return { data: { user: authenticated ? { id: 'organizer-private-id' } : null } }; } },
    rpc: async (name, args) => {
      events.push(name);
      if (name === 'anotara_p3_manage_trip') return { data: organizer };
      assert.equal(name, 'anotara_request_itinerary_generation');
      charges.push(args);
      return { error: quotaError ? { code: 'P0001', hint: 'quota_exceeded:ai_generations' } : requestError };
    },
  };
  const service = { from(table) {
    assert.ok(events.includes('anotara_p3_manage_trip') && organizer && authenticated);
    events.push(`read:${table}`);
    const query = { table, filters: [], single: false }; queries.push(query);
    const builder = {
      select(columns) { query.columns = columns.split(','); return builder; },
      eq(field, value) { query.filters.push((row) => row[field] === value); return builder; },
      in(field, values) { query.filters.push((row) => values.includes(row[field])); return builder; },
      single() { query.single = true; return builder; },
      then(resolve, reject) {
        const rows = tables[table].filter((row) => query.filters.every((filter) => filter(row)))
          .map((row) => Object.fromEntries(query.columns.map((column) => [column, row[column]])));
        return Promise.resolve({ data: query.single ? rows[0] : rows, error: databaseError ? {} : null }).then(resolve, reject);
      },
    };
    return builder;
  } };
  const handler = createGenerationHandler({ env: { get: (key) => values[key] }, createClient: (_url, key, options) => {
    if (key === 'anon') { assert.equal(options.global.headers.Authorization, 'Bearer test-token'); return user; }
    assert.equal(key, 'service'); return service;
  } });
  const request = (input = {}, headers = { Authorization: 'Bearer test-token' }) => new Request('https://example.test/generate-itinerary', {
    method: 'POST', headers, body: JSON.stringify({ trip_id: tripId, scope: 'trip', ...input }),
  });
  return { handler, request, events, charges, queries, tables, values };
}

async function withProviders(state, work, intercept) {
  const requests = [], original = globalThis.fetch, search = mockCandidateFetch(requests);
  globalThis.fetch = async (url, options) => {
    assert.equal(state.charges.length, 1, 'providers must run after one successful quota charge');
    state.events.push('provider');
    const replaced = intercept?.(new URL(url));
    if (replaced) { requests.push({ url: String(url) }); return replaced; }
    if (String(url).includes('/routing/')) { requests.push({ url: String(url) }); return Response.json({ routes: [{ summary: { travelTimeInSeconds: 600 } }] }); }
    return search(url, options);
  };
  try { await work(requests); } finally { globalThis.fetch = original; }
}

test('HTTP authentication and organizer permission guard privileged reads and all quota/provider work', async () => {
  for (const [options, status] of [[{ authenticated: false }, 401], [{ organizer: false }, 403]]) {
    const state = backend(options);
    await withProviders(state, async (requests) => {
      assert.equal((await state.handler(state.request())).status, status);
      assert.equal(state.queries.length, 0); assert.equal(state.charges.length, 0); assert.equal(requests.length, 0);
    });
  }
  const state = backend();
  assert.equal((await state.handler(state.request({}, {}))).status, 401);
  assert.deepEqual(state.events, []);
});

test('quota denial is checked once and prevents every provider request', async () => {
  const state = backend({ quotaError: true });
  await withProviders(state, async (requests) => {
    const response = await state.handler(state.request());
    assert.equal(response.status, 403);
    assert.equal(state.charges.length, 1); assert.equal(requests.length, 0);
    assert.deepEqual(await response.json(), {
      error: 'You have reached your AI generation limit for this plan period.',
      code: 'quota_exceeded:ai_generations',
    });
    assert.deepEqual(state.charges[0], { p_trip_id: tripId, p_input_data: {} });
  });
});

test('other request errors are not reported as an exhausted AI quota', async () => {
  const state = backend({ requestError: { code: 'P0001', hint: 'other' } });
  const response = await state.handler(state.request());
  assert.equal(response.status, 403);
  assert.deepEqual(await response.json(), { error: 'Unable to start generation; check permissions and your AI quota.' });
});

test('invalid scope/day, ineligible participants and context failure do not consume credits', async () => {
  for (const [options, input, status] of [[{}, { scope: 'invalid' }, 400], [{}, { scope: 'day', selected_day: 2 }, 400],
    [{ eligible: false }, {}, 400], [{ databaseError: true }, {}, 502]]) {
    const state = backend(options);
    await withProviders(state, async (requests) => {
      assert.equal((await state.handler(state.request(input))).status, status);
      assert.equal(state.charges.length, 0); assert.equal(requests.length, 0);
    });
  }
});

test('actual HTTP pipeline exceeds four stops, filters participants, and consumes exactly one generation credit', async () => {
  const state = backend();
  await withProviders(state, async (requests) => {
    const response = await state.handler(state.request({ provider_limits: { groq: 0 }, existing_items: [{ title: 'client-forged' }] }));
    assert.equal(response.status, 200);
    const body = await response.json();
    assert.equal(body.suggestions.length, 7);
    assert.equal(body.suggestions.filter((item) => item.meal_type).length, 3);
    assert.equal(state.charges.length, 1);
    assert.ok(state.events.indexOf('provider') > state.events.indexOf('anotara_request_itinerary_generation'));
    const serialized = JSON.stringify({ body, requests });
    for (const forbidden of ['must-not-send', 'client-forged', 'organizer-private-id', 'private-group']) assert.ok(!serialized.includes(forbidden));
    assert.equal(body.usage.groq, 1);
  });
});

test('HTTP bounded replacement uses two rounds total and no additional user-facing credits', async () => {
  const state = backend();
  state.tables.trips[0].ends_at = '2027-01-16T00:00:00+08:00';
  await withProviders(state, async () => {
    const response = await state.handler(state.request());
    const body = await response.json();
    assert.equal(response.status, 200); assert.ok(body.suggestions.length > 0); assert.equal(body.partial, true);
    assert.equal(body.replacement_rounds, 2); assert.equal(body.days.length, 2);
    assert.equal(state.charges.length, 1); assert.ok(body.usage.groq <= 3); assert.ok(body.usage.tomtomRouting <= 24);
  }, (url) => url.hostname === 'api.tomtom.com' && url.pathname.includes('/search/') ? Response.json({ results: [activityRows[0], restaurantRows[0]] }) : null);
});

test('HTTP complete provider outage returns an explicit empty partial result after one charge', async () => {
  const state = backend();
  await withProviders(state, async () => {
    const response = await state.handler(state.request());
    const body = await response.json();
    assert.equal(response.status, 200); assert.deepEqual(body.suggestions, []); assert.equal(body.partial, true);
    assert.equal(body.days[0].unresolved_requirements.length, 7); assert.equal(state.charges.length, 1);
  }, () => new Response('', { status: 429 }));
});

test('HTTP selected-day generation returns only the requested server-derived day', async () => {
  const state = backend();
  state.tables.trips[0].ends_at = '2027-01-16T00:00:00+08:00';
  await withProviders(state, async () => {
    const response = await state.handler(state.request({ scope: 'day', selected_day: 2 }));
    const body = await response.json();
    assert.equal(response.status, 200); assert.deepEqual(body.days.map((day) => day.day_number), [2]);
    assert.ok(body.suggestions.length > 4 && body.suggestions.every((item) => item.day_number === 2));
    assert.equal(state.charges.length, 1);
  });
});

test('HTTP preflight, unsupported method, malformed/oversized bodies and missing configuration avoid generation', async () => {
  const state = backend();
  assert.equal((await state.handler(new Request('https://example.test', { method: 'OPTIONS' }))).status, 200);
  assert.equal((await state.handler(new Request('https://example.test'))).status, 405);
  for (const [body, status] of [['{', 400], ['[]', 400], [' '.repeat(8001), 413]]) {
    assert.equal((await state.handler(new Request('https://example.test', { method: 'POST', headers: { Authorization: 'Bearer test-token' }, body }))).status, status);
  }
  delete state.values.GROQ_ITINERARY_MODEL;
  assert.equal((await state.handler(state.request())).status, 503);
  assert.equal(state.charges.length, 0);
});
