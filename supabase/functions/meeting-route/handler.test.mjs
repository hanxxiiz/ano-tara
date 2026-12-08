import test from 'node:test';
import assert from 'node:assert/strict';
import { createMeetingRouteHandler, normalizeRoute } from './handler.mjs';

const tripId = '00000000-0000-0000-0000-000000000001';
const activeMap = () => ({ routing_enabled: true, meeting_point: {
  key: 'meeting-1', latitude: 11.15, longitude: 123.8, ends_at: '2026-12-05T02:00:00Z',
} });
const provider = () => ({ routes: [{ summary: { lengthInMeters: 1000, travelTimeInSeconds: 120, trafficDelayInSeconds: 30 },
  legs: [{ points: [{ latitude: 11, longitude: 123 }, { latitude: 11.1, longitude: 123.5 }, { latitude: 11.15, longitude: 123.8 }] }],
  sections: [{ sectionType: 'TRAFFIC', startPointIndex: 1, endPointIndex: 2, simpleCategory: 'JAM', delayInSeconds: 30, magnitudeOfDelay: 2 }],
}] });
function setup({ map = activeMap(), latest = map, authError = false, rpcError = null, fetchImpl } = {}) {
  const calls = [], fetches = [];
  const handler = createMeetingRouteHandler({
    env: { get: (name) => ({ SUPABASE_URL: 'https://test.supabase.co', SUPABASE_ANON_KEY: 'anon', TOMTOM_API_KEY: 'secret' })[name] },
    createClient: (_url, key, options) => {
      assert.equal(key, 'anon');
      assert.equal(options.global.headers.Authorization, 'Bearer token');
      return { auth: { getUser: async () => ({ data: { user: authError ? null : { id: 'user-1' } }, error: authError }) },
        rpc: async (name, args) => { calls.push({ name, args }); return { data: calls.length === 1 ? map : latest, error: rpcError }; } };
    },
    fetchImpl: async (...args) => { fetches.push(args); return fetchImpl ? fetchImpl(...args) : Response.json(provider()); },
  });
  const request = (body = {}, headers = { Authorization: 'Bearer token' }) => handler(new Request('https://example.com/meeting-route', {
    method: 'POST', headers, body: JSON.stringify({ trip_id: tripId, latitude: 11, longitude: 123, accuracy_meters: 10, ...body }),
  }));
  const memberRequest = (memberId, extra = {}) => handler(new Request('https://example.com/meeting-route', {
    method: 'POST', headers: { Authorization: 'Bearer token' },
    body: JSON.stringify({ trip_id: tripId, member_id: memberId, ...extra }),
  }));
  return { handler, request, memberRequest, calls, fetches };
}

test('returns GeoJSON routing and only traffic along the route using a protected TomTom key', async () => {
  const app = setup();
  const response = await app.request();
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  const body = await response.json();
  assert.deepEqual(body.route.geometry.coordinates[0], [123, 11]);
  assert.deepEqual(body.traffic_points[0].point.coordinates, [123.5, 11.1]);
  assert.equal(body.route.traffic_delay_seconds, 30);
  assert.equal(body.valid_until, activeMap().meeting_point.ends_at);
  assert.equal(app.calls[0].name, 'anotara_claim_meeting_route');
  assert.equal(app.calls[1].name, 'anotara_get_trip_route_map');
  const url = app.fetches[0][0];
  assert.equal(url.searchParams.get('sectionType'), 'traffic');
  assert.equal(url.searchParams.get('traffic'), 'true');
  assert.equal(url.searchParams.get('key'), 'secret');
  assert.ok(!JSON.stringify(body).includes('secret'));
});

test('does not call TomTom after meetup, on arrival, or on ended/upcoming trips', async () => {
  for (const phase of ['itinerary', 'meetup', 'ended', 'upcoming']) {
    const app = setup({ map: { ...activeMap(), phase, routing_enabled: false } });
    const response = await app.request();
    assert.equal(response.status, 200);
    assert.equal((await response.json()).route, null);
    assert.equal(app.fetches.length, 0);
  }
});

test('discards in-flight routes at meetup end, after arrival, or if the destination changes', async () => {
  for (const latest of [{ routing_enabled: false }, { ...activeMap(), meeting_point: { key: 'new-meeting' } }]) {
    const app = setup({ latest });
    const body = await (await app.request()).json();
    assert.equal(body.route, null);
    assert.deepEqual(body.traffic_points, []);
  }
});

test('rejects unauthenticated and invalid tokens before reading trip data', async () => {
  const app = setup({ authError: true });
  assert.equal((await app.request({}, {})).status, 401);
  assert.equal((await app.request()).status, 401);
  assert.equal(app.calls.length, 0);
});

test('rejects invalid coordinates and client-selected destination or time overrides', async () => {
  const app = setup();
  for (const body of [{ latitude: 91 }, { longitude: -181 }, { latitude: '11' }, { trip_id: 'bad' },
    { accuracy_meters: -1 }, { destination: [1, 2] }, { now: '2026-12-05T01:00:00Z' }]) {
    assert.equal((await app.request(body)).status, 400);
  }
  assert.equal(app.calls.length, 0);
  assert.equal(app.fetches.length, 0);
});

test('forbidden and rate-limited requests do not call the provider', async () => {
  for (const [error, status] of [[{ code: '42501' }, 403], [{ code: 'P0001', message: '10 seconds' }, 429]]) {
    const app = setup({ rpcError: error });
    assert.equal((await app.request()).status, status);
    assert.equal(app.fetches.length, 0);
  }
});

test('provider failures and invalid payloads return no stale route or secret details', async () => {
  for (const fetchImpl of [async () => new Response('secret error', { status: 429 }),
    async () => Response.json({ routes: [] }), async () => { throw new Error('GPS secret'); }]) {
    const app = setup({ fetchImpl });
    const response = await app.request();
    assert.equal(response.status, 502);
    const body = await response.json();
    assert.equal(body.route, null);
    assert.deepEqual(body.traffic_points, []);
    assert.ok(!JSON.stringify(body).includes('secret'));
  }
});

test('provider authorization failures have a specific safe diagnostic code', async () => {
  const app = setup({ fetchImpl: async () => new Response('secret provider details', { status: 403 }) });
  const response = await app.request();
  assert.equal(response.status, 502);
  const body = await response.json();
  assert.equal(body.error_code, 'routing_provider_access_denied');
  assert.equal(body.route, null);
  assert.ok(!JSON.stringify(body).includes('secret'));
});

test('rejects out-of-bounds traffic geometry and accepts routes without incidents', () => {
  const bad = provider();
  bad.routes[0].sections[0].endPointIndex = 99;
  assert.throws(() => normalizeRoute(bad));
  const clear = provider();
  delete clear.routes[0].sections;
  assert.deepEqual(normalizeRoute(clear).traffic_points, []);
});

test('handles preflight and unsupported HTTP methods', async () => {
  const { handler } = setup();
  assert.equal((await handler(new Request('https://example.com', { method: 'OPTIONS' }))).status, 200);
  assert.equal((await handler(new Request('https://example.com'))).status, 405);
});

const memberId = '00000000-0000-0000-0000-000000000002';
function memberContext() {
  return { map: { ...activeMap(), phase: 'meetup', routing_enabled: false,
    server_time: '2026-12-05T01:00:00Z' },
    member: { user_id: memberId, latitude: 11.01, longitude: 123.01,
      captured_at: '2026-12-05T01:00:00Z', expires_at: '2026-12-05T01:02:00Z' } };
}
test('other member route derives origin from DB and works after the viewer has arrived', async () => {
  const context = memberContext();
  const app = setup({ map: context });
  const response = await app.memberRequest(memberId);
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.member_id, memberId);
  assert.equal(body.valid_until, '2026-12-05T01:00:30.000Z');
  assert.deepEqual(body.traffic_points, []);
  assert.match(app.fetches[0][0].pathname, /11.01,123.01/);
  assert.equal(app.calls[0].name, 'anotara_claim_member_meeting_route');
  assert.equal(app.calls[1].name, 'anotara_get_member_meeting_route_context');
});
test('other member endpoints reject coordinate overrides', async () => {
  const app = setup({ map: memberContext() });
  assert.equal((await app.memberRequest(memberId, { latitude: 11, longitude: 123 })).status, 400);
  assert.equal(app.fetches.length, 0);
});
test('hidden, expired, arrived and nonmember targets never call TomTom', async () => {
  const app = setup({ map: { ...memberContext(), member: null } });
  const body = await (await app.memberRequest(memberId)).json();
  assert.equal(body.route, null);
  assert.equal(app.fetches.length, 0);
});
test('in-flight member routes are discarded on revocation, arrival or newer GPS sample', async () => {
  for (const member of [null, { ...memberContext().member, captured_at: '2026-12-05T01:00:05Z' }]) {
    const app = setup({ map: memberContext(), latest: { ...memberContext(), member } });
    const body = await (await app.memberRequest(memberId)).json();
    assert.equal(body.route, null);
  }
});

function destinationContext() {
  const context = memberContext();
  context.map.trip_ends_at = '2026-12-05T05:00:00Z';
  return context;
}

test('route to a member uses viewer GPS as origin and the authorized member as destination', async () => {
  const app = setup({ map: destinationContext() });
  const response = await app.request({ target_member_id: memberId });
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.target_member_id, memberId);
  assert.equal(body.target_captured_at, destinationContext().member.captured_at);
  assert.equal(body.valid_until, '2026-12-05T01:00:30.000Z');
  assert.equal(body.travel_mode, 'car');
  assert.match(app.fetches[0][0].pathname, /11,123:11.01,123.01/);
  assert.equal(app.calls[0].name, 'anotara_claim_member_destination_route');
  assert.equal(app.calls[1].name, 'anotara_get_member_destination_context');
  assert.ok(!JSON.stringify(body).includes('secret'));
});

test('hidden destinations and changed member samples return no direct route', async () => {
  const hidden = setup({ map: { ...destinationContext(), member: null } });
  assert.equal((await (await hidden.request({ target_member_id: memberId })).json()).route, null);
  assert.equal(hidden.fetches.length, 0);
  for (const member of [null, { ...destinationContext().member, captured_at: '2026-12-05T01:00:05Z' }]) {
    const app = setup({ map: destinationContext(), latest: { ...destinationContext(), member } });
    assert.equal((await (await app.request({ target_member_id: memberId })).json()).route, null);
  }
});

test('direct member requests reject invalid IDs, missing origins and destination overrides', async () => {
  const app = setup();
  for (const input of [{ target_member_id: 'bad' }, { target_member_id: memberId, latitude: null },
    { target_member_id: memberId, destination: [1, 2] }, { target_member_id: memberId, member_id: memberId }]) {
    assert.equal((await app.request(input)).status, 400);
  }
  assert.equal(app.fetches.length, 0);
});

test('self directions use the authorized current place and discard a changed activity', async () => {
  const context = destinationContext();
  context.map.phase = 'itinerary';
  const app = setup({ map: context });
  const response = await app.request({ to_current_place: true });
  assert.equal(response.status, 200);
  assert.equal(app.calls[0].name, 'anotara_claim_place_route');
  assert.equal(app.calls[1].name, 'anotara_get_place_route_context');
  const changed = setup({ map: context, latest: { ...context, member: { ...context.member, captured_at: 'new-place' } } });
  assert.equal((await (await changed.request({ to_current_place: true })).json()).route, null);
});
