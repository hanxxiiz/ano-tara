const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const reply = (body, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
});
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const coordinate = (value, bound) => typeof value === 'number' && Number.isFinite(value) && Math.abs(value) <= bound;

// Traffic is taken from sections on the calculated route, so unrelated traffic
// elsewhere in the viewport never appears as a meeting-route traffic marker.
export function normalizeRoute(payload) {
  const route = payload?.routes?.[0];
  const points = route?.legs?.flatMap((leg) => leg.points ?? []);
  if (!points || points.length < 2 || points.some((p) => !coordinate(p.latitude, 90) || !coordinate(p.longitude, 180))) {
    throw new Error('Invalid provider route');
  }
  const geometry = { type: 'LineString', coordinates: points.map((p) => [p.longitude, p.latitude]) };
  const traffic = (route.sections ?? []).filter((section) => section.sectionType === 'TRAFFIC').map((section) => {
    const start = section.startPointIndex, end = section.endPointIndex;
    if (!Number.isInteger(start) || !Number.isInteger(end) || start < 0 || end < start || end >= points.length) {
      throw new Error('Invalid provider traffic section');
    }
    return {
      point: { type: 'Point', coordinates: geometry.coordinates[start] },
      geometry: { type: 'LineString', coordinates: geometry.coordinates.slice(start, end + 1) },
      category: section.simpleCategory ?? 'OTHER',
      delay_seconds: section.delayInSeconds ?? null,
      severity: section.magnitudeOfDelay ?? null,
    };
  });
  const summary = route.summary;
  if (!Number.isFinite(summary?.lengthInMeters) || summary.lengthInMeters < 0
    || !Number.isFinite(summary?.travelTimeInSeconds) || summary.travelTimeInSeconds < 0) {
    throw new Error('Invalid provider summary');
  }
  return {
    route: { geometry, distance_meters: summary.lengthInMeters,
      travel_time_seconds: summary.travelTimeInSeconds,
      traffic_delay_seconds: summary.trafficDelayInSeconds ?? 0,
      departure_time: summary.departureTime ?? null, arrival_time: summary.arrivalTime ?? null },
    traffic_points: traffic,
  };
}

function rpcError(error) {
  console.error('Meeting route RPC failed', { code: error.code ?? 'unknown' });
  if (error.code === '42501') return reply({ error: 'Active Going participant required' }, 403);
  if (error.code === '22023') return reply({ error: 'Invalid location' }, 400);
  if (error.code === 'P0001' && error.message?.includes('10 seconds')) {
    return reply({ error: 'Wait 10 seconds before refreshing directions', retry_after_seconds: 10 }, 429);
  }
  return reply({ error: 'Unable to load live map' }, 503);
}

export function createMeetingRouteHandler({ createClient, env, fetchImpl = fetch }) {
  return async (req) => {
    if (req.method === 'OPTIONS') return new Response(null, { headers: cors });
    if (req.method !== 'POST') return reply({ error: 'Method not allowed' }, 405);
    const authorization = req.headers.get('Authorization');
    if (!authorization?.startsWith('Bearer ')) return reply({ error: 'Authentication required' }, 401);
    let input;
    try {
      const text = await req.text();
      if (text.length > 2048) return reply({ error: 'Request too large' }, 413);
      input = JSON.parse(text);
      if (!input || Array.isArray(input) || !uuid.test(input.trip_id)
        || (input.member_id != null
          ? !uuid.test(input.member_id)
          : !coordinate(input.latitude, 90) || !coordinate(input.longitude, 180))
        || (input.accuracy_meters != null && (typeof input.accuracy_meters !== 'number'
          || !Number.isFinite(input.accuracy_meters) || input.accuracy_meters < 0 || input.accuracy_meters > 100000))
        || (input.target_member_id != null && (!uuid.test(input.target_member_id) || input.member_id != null))
        || (input.to_current_place != null && (input.to_current_place !== true || input.member_id != null || input.target_member_id != null))
        || Object.keys(input).some((key) => !(input.member_id != null
          ? ['trip_id', 'member_id'] : ['trip_id', 'latitude', 'longitude', 'accuracy_meters', 'target_member_id', 'to_current_place']).includes(key))) {
        return reply({ error: 'Invalid request' }, 400);
      }
    } catch { return reply({ error: 'Invalid request' }, 400); }

    const url = env.get('SUPABASE_URL'), anonKey = env.get('SUPABASE_ANON_KEY');
    if (!url || !anonKey) return reply({ error: 'Service is not configured' }, 503);
    // No service-role client: every DB operation runs as the authenticated user.
    const user = createClient(url, anonKey, {
      global: { headers: { Authorization: authorization } }, auth: { persistSession: false },
    });
    try {
      const { data: auth, error: authError } = await user.auth.getUser();
      if (authError || !auth?.user) return reply({ error: 'Authentication required' }, 401);
      if (input.target_member_id != null) return await routeToMember(user, input, env, fetchImpl);
      if (input.to_current_place === true) return await routeToMember(user, input, env, fetchImpl, true);
      const otherMember = input.member_id != null;
      const { data: context, error } = await user.rpc(otherMember ? 'anotara_claim_member_meeting_route' : 'anotara_claim_meeting_route', otherMember ? {
        p_trip_id: input.trip_id, p_member_id: input.member_id,
      } : {
        p_trip_id: input.trip_id, p_latitude: input.latitude, p_longitude: input.longitude,
        p_accuracy_meters: input.accuracy_meters ?? null,
      });
      if (error) return rpcError(error);
      const map = otherMember ? context.map : context;
      const member = otherMember ? context.member : null;
      if (otherMember ? !member : !map.routing_enabled) return reply({ map, route: null, traffic_points: [], member_id: input.member_id ?? null });
      const key = env.get('TOMTOM_API_KEY');
      if (!key) return reply({ error: 'Routing service is not configured', route: null, traffic_points: [] }, 503);
      const meeting = map.meeting_point;
      const origin = member ?? input;
      const target = `${origin.latitude},${origin.longitude}:${meeting.latitude},${meeting.longitude}`;
      const providerUrl = new URL(`https://api.tomtom.com/routing/1/calculateRoute/${target}/json`);
      providerUrl.search = new URLSearchParams({ key, traffic: 'true', departAt: 'now',
        travelMode: 'car', routeType: 'fastest', routeRepresentation: 'polyline', sectionType: 'traffic' }).toString();
      const response = await fetchImpl(providerUrl, { signal: AbortSignal.timeout(8000) });
      if (!response.ok) {
        console.error('Meeting route provider rejected request', { status: response.status });
        const code = response.status === 401 || response.status === 403
          ? 'routing_provider_access_denied' : response.status === 429
          ? 'routing_provider_rate_limited' : 'routing_provider_unavailable';
        return reply({ error: 'Routing provider could not serve directions', error_code: code,
          route: null, traffic_points: [] }, 502);
      }
      const route = normalizeRoute(await response.json());
      // Re-check after the network request: a schedule boundary, trip completion,
      // changed meeting, arrival, or removal must discard an in-flight route.
      const { data: checked, error: latestError } = await user.rpc(otherMember ? 'anotara_get_member_meeting_route_context' : 'anotara_get_trip_route_map',
        otherMember ? { p_trip_id: input.trip_id, p_member_id: input.member_id } : { p_trip_id: input.trip_id });
      if (latestError) return rpcError(latestError);
      const latest = otherMember ? checked.map : checked;
      const eligible = otherMember ? checked.member && checked.member.captured_at === member.captured_at : latest.routing_enabled;
      if (!eligible || latest.meeting_point?.key !== meeting.key) {
        return reply({ map: latest, route: null, traffic_points: [] });
      }
      if (otherMember) {
        const validUntil = new Date(Math.min(Date.parse(member.expires_at), Date.parse(latest.meeting_point.ends_at),
          Date.parse(latest.server_time) + 30000)).toISOString();
        return reply({ map: latest, route: route.route, traffic_points: [], member_id: input.member_id,
          meeting_key: meeting.key, origin_captured_at: member.captured_at,
          origin_expires_at: member.expires_at, valid_until: validUntil, refresh_after_seconds: 10, provider: 'TomTom' });
      }
      return reply({ map: latest, ...route, provider: 'TomTom',
        valid_until: latest.meeting_point.ends_at, refresh_after_seconds: 15 });
    } catch (error) {
      // Never return/log provider URLs (API keys and GPS coordinates).
      const code = error?.name === 'TimeoutError' || error?.name === 'AbortError'
        ? 'routing_provider_timeout' : 'routing_failed';
      console.error('Meeting route failed', { code });
      return reply({ error: 'Unable to calculate meeting directions', error_code: code,
        route: null, traffic_points: [] }, 502);
    }
  };
}

async function routeToMember(user, input, env, fetchImpl, currentPlace = false) {
  const args = { p_trip_id: input.trip_id, ...(!currentPlace ? { p_member_id: input.target_member_id } : {}) };
  const { data: context, error } = await user.rpc(currentPlace ? 'anotara_claim_place_route' : 'anotara_claim_member_destination_route', {
    ...args, p_latitude: input.latitude, p_longitude: input.longitude,
    ...(currentPlace ? { p_accuracy_meters: input.accuracy_meters ?? null } : {}),
  });
  if (error) return rpcError(error);
  const { map, member } = context;
  if (!member) return reply({ map, route: null, traffic_points: [] });
  const key = env.get('TOMTOM_API_KEY');
  if (!key) return reply({ error: 'Routing service is not configured', route: null }, 503);
  const path = `${input.latitude},${input.longitude}:${member.latitude},${member.longitude}`;
  const url = new URL(`https://api.tomtom.com/routing/1/calculateRoute/${path}/json`);
  url.search = new URLSearchParams({ key, traffic: 'true', departAt: 'now', travelMode: 'car',
    routeType: 'fastest', routeRepresentation: 'polyline', sectionType: 'traffic' }).toString();
  const response = await fetchImpl(url, { signal: AbortSignal.timeout(8000) });
  if (!response.ok) {
    const code = [401, 403].includes(response.status) ? 'routing_provider_access_denied'
      : response.status === 429 ? 'routing_provider_rate_limited' : 'routing_provider_unavailable';
    return reply({ error: 'Unable to load directions', error_code: code, route: null }, 502);
  }
  const route = normalizeRoute(await response.json());
  const { data: latest, error: latestError } = await user.rpc(currentPlace ? 'anotara_get_place_route_context' : 'anotara_get_member_destination_context', args);
  if (latestError) return rpcError(latestError);
  if (!latest.member || latest.member.captured_at !== member.captured_at
      || latest.member.latitude !== member.latitude || latest.member.longitude !== member.longitude) {
    return reply({ map: latest.map, route: null, traffic_points: [] });
  }
  const validUntil = new Date(Math.min(Date.parse(latest.member.expires_at),
    Date.parse(latest.map.trip_ends_at), Date.parse(latest.map.server_time) + 30000)).toISOString();
  return reply({ map: latest.map, ...route, target_member_id: input.target_member_id,
    target_captured_at: member.captured_at, valid_until: validUntil, provider: 'TomTom', travel_mode: 'car' });
}
