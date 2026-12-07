-- Live map snapshots and meetup-only navigation. Existing consent/publish RPCs
-- and location_shares RLS remain the authority for shared coordinates.
BEGIN;

CREATE TABLE public.trip_live_map_settings (
  trip_id uuid PRIMARY KEY REFERENCES public.trips(id) ON DELETE CASCADE,
  meeting_itinerary_item_id uuid REFERENCES public.itinerary_items(id) ON DELETE SET NULL,
  meetup_ends_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.trip_meetup_arrivals (
  trip_id uuid NOT NULL REFERENCES public.trips(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  meeting_key text NOT NULL,
  arrived_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (trip_id, user_id)
);
ALTER TABLE public.trip_live_map_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.trip_meetup_arrivals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.trip_live_map_settings, public.trip_meetup_arrivals FROM PUBLIC, anon, authenticated;

CREATE INDEX IF NOT EXISTS anotara_live_map_schedule
  ON public.itinerary_items(trip_id, starts_at, sort_order, id);

CREATE FUNCTION public.anotara_configure_trip_live_map(
  p_trip_id uuid, p_meeting_itinerary_item_id uuid DEFAULT NULL,
  p_meetup_ends_at timestamptz DEFAULT NULL
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  IF NOT public.anotara_p3_manage_trip(p_trip_id) THEN
    RAISE EXCEPTION 'Organizer permission required' USING ERRCODE = '42501';
  END IF;
  IF p_meeting_itinerary_item_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.itinerary_items WHERE id = p_meeting_itinerary_item_id
      AND trip_id = p_trip_id AND starts_at IS NOT NULL AND ends_at > starts_at
      AND latitude IS NOT NULL AND longitude IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Meetup must be a scheduled activity with coordinates in this trip' USING ERRCODE = '22023';
  END IF;
  IF p_meetup_ends_at IS NOT NULL AND NOT isfinite(p_meetup_ends_at) THEN
    RAISE EXCEPTION 'Invalid meetup deadline' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.trip_live_map_settings(trip_id, meeting_itinerary_item_id, meetup_ends_at)
  VALUES (p_trip_id, p_meeting_itinerary_item_id, p_meetup_ends_at)
  ON CONFLICT (trip_id) DO UPDATE SET
    meeting_itinerary_item_id = EXCLUDED.meeting_itinerary_item_id,
    meetup_ends_at = EXCLUDED.meetup_ends_at, updated_at = now();
  IF p_meetup_ends_at IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.anotara_live_map_meeting(p_trip_id) m
    WHERE p_meetup_ends_at > (m->>'starts_at')::timestamptz
      AND p_meetup_ends_at = (m->>'ends_at')::timestamptz
  ) THEN
    RAISE EXCEPTION 'Meetup deadline must follow its start and be within the trip' USING ERRCODE = '22023';
  END IF;
  RETURN true;
END;
$fn$;

-- Private resolver. Never infer a meetup from an activity's title/category.
-- Prefer an explicitly linked itinerary entry, then the first saved meeting
-- point, then the trip's meeting location. A fallback meetup ends at the first
-- activity starting at/after the meeting, or one hour after the meeting time.
CREATE FUNCTION public.anotara_live_map_meeting(p_trip_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
  WITH candidates AS (
    SELECT i.id::text AS id, 'itinerary'::text AS source, i.title, i.location_name AS name,
      i.address, i.latitude, i.longitude, i.starts_at, i.ends_at, 0 AS priority
    FROM public.trip_live_map_settings s JOIN public.itinerary_items i
      ON i.id = s.meeting_itinerary_item_id AND i.trip_id = s.trip_id
    WHERE s.trip_id = p_trip_id
    UNION ALL
    SELECT m.id::text, 'meeting_point', 'Meet Up !!!', m.name, m.address,
      m.latitude, m.longitude, coalesce(m.scheduled_at, t.starts_at), NULL, 1
    FROM public.meeting_points m JOIN public.trips t ON t.id = m.trip_id
    WHERE m.trip_id = p_trip_id
    UNION ALL
    SELECT t.id::text, 'trip', 'Meet Up !!!', t.meeting_location_name, t.meeting_location_address,
      t.meeting_latitude, t.meeting_longitude, t.starts_at, NULL, 2
    FROM public.trips t WHERE t.id = p_trip_id
      AND t.meeting_latitude IS NOT NULL AND t.meeting_longitude IS NOT NULL
  ), chosen AS (
    SELECT * FROM candidates WHERE latitude IS NOT NULL AND longitude IS NOT NULL
      AND starts_at IS NOT NULL AND isfinite(starts_at)
    ORDER BY priority, starts_at, id LIMIT 1
  ), resolved AS (
    SELECT c.*, least(t.ends_at, coalesce(s.meetup_ends_at, c.ends_at,
      (SELECT min(i.starts_at) FROM public.itinerary_items i
       WHERE i.trip_id = p_trip_id AND i.id::text <> c.id AND i.starts_at >= c.starts_at),
      c.starts_at + interval '1 hour')) AS deadline
    FROM chosen c JOIN public.trips t ON t.id = p_trip_id
    LEFT JOIN public.trip_live_map_settings s ON s.trip_id = t.id
  )
  SELECT jsonb_build_object('id', id, 'source', source, 'title', title,
    'location_name', name, 'address', address, 'latitude', latitude, 'longitude', longitude,
    'starts_at', starts_at, 'ends_at', deadline,
    'key', md5(concat_ws('|', source, id, latitude::text, longitude::text,
      extract(epoch FROM starts_at)::text, extract(epoch FROM deadline)::text)))
  FROM resolved;
$fn$;

-- One consistent server-clock snapshot. Half-open intervals ensure that at
-- 10:00 the 10:00 activity replaces the 09:00-10:00 activity immediately.
CREATE FUNCTION public.anotara_get_trip_live_map(p_trip_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_trip public.trips%ROWTYPE;
  v_meeting jsonb; v_activity jsonb; v_next jsonb; v_pins jsonb; v_members jsonb;
  v_now timestamptz := statement_timestamp(); v_deadline timestamptz;
  v_phase text; v_arrived boolean; v_route boolean; v_next_change timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.anotara_p3_active_trip_member(p_trip_id) OR NOT EXISTS (
    SELECT 1 FROM public.trip_members WHERE trip_id = p_trip_id
      AND user_id = auth.uid() AND response = 'going'
  ) THEN
    RAISE EXCEPTION 'Active Going participant required' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO STRICT v_trip FROM public.trips WHERE id = p_trip_id;
  v_meeting := public.anotara_live_map_meeting(p_trip_id);
  v_deadline := (v_meeting->>'ends_at')::timestamptz;
  v_phase := CASE
    WHEN v_trip.status IN ('completed', 'cancelled') OR v_trip.ends_at <= v_now THEN 'ended'
    WHEN v_trip.status <> 'ongoing' THEN 'upcoming'
    WHEN v_meeting IS NOT NULL AND v_now < v_deadline THEN 'meetup'
    ELSE 'itinerary' END;
  SELECT EXISTS (SELECT 1 FROM public.trip_meetup_arrivals
    WHERE trip_id = p_trip_id AND user_id = auth.uid()
      AND meeting_key = v_meeting->>'key') INTO v_arrived;
  v_route := v_phase = 'meetup' AND NOT v_arrived;

  IF v_phase NOT IN ('ended', 'upcoming') THEN
    SELECT to_jsonb(a) INTO v_activity FROM (
      SELECT id, title, location_name, address, latitude, longitude, starts_at, ends_at, category
      FROM public.itinerary_items WHERE trip_id = p_trip_id
        AND starts_at <= v_now AND ends_at > v_now
      ORDER BY starts_at DESC, sort_order, id LIMIT 1
    ) a;
    IF v_activity IS NULL AND v_phase = 'meetup' THEN v_activity := v_meeting; END IF;
  END IF;
  SELECT to_jsonb(a) INTO v_next FROM (
    SELECT id, title, location_name, address, latitude, longitude, starts_at, ends_at, category
    FROM public.itinerary_items WHERE trip_id = p_trip_id AND starts_at > v_now
    ORDER BY starts_at, sort_order, id LIMIT 1
  ) a;
  SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.starts_at, p.sort_order, p.id), '[]'::jsonb)
    INTO v_pins FROM (
      SELECT id, title, location_name, address, latitude, longitude, starts_at, ends_at, sort_order,
        (id::text = coalesce(v_activity->>'id', '')) AS is_current
      FROM public.itinerary_items WHERE trip_id = p_trip_id
        AND latitude IS NOT NULL AND longitude IS NOT NULL
    ) p;
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'user_id', ls.user_id, 'latitude', ls.latitude, 'longitude', ls.longitude,
    'accuracy_meters', ls.accuracy_meters, 'captured_at', ls.captured_at, 'expires_at', ls.expires_at
  ) ORDER BY ls.user_id), '[]'::jsonb) INTO v_members
  FROM public.location_shares ls
  WHERE ls.trip_id = p_trip_id AND v_phase IN ('meetup', 'itinerary')
    AND ls.is_active AND ls.expires_at > v_now
    AND public.anotara_p3_can_read_location(p_trip_id, ls.user_id);

  SELECT min(boundary) INTO v_next_change FROM (
    SELECT starts_at AS boundary FROM public.itinerary_items WHERE trip_id = p_trip_id
    UNION ALL SELECT ends_at FROM public.itinerary_items WHERE trip_id = p_trip_id
    UNION ALL SELECT v_deadline UNION ALL SELECT v_trip.ends_at
  ) b WHERE boundary > v_now;
  RETURN jsonb_build_object('trip_id', p_trip_id, 'server_time', v_now,
    'timezone_name', v_trip.timezone_name, 'phase', v_phase,
    'current_activity', v_activity, 'next_activity', v_next,
    'meeting_point', v_meeting, 'activity_pins', v_pins, 'members', v_members,
    'sharing_enabled', coalesce((SELECT enabled FROM public.trip_location_permissions
      WHERE trip_id = p_trip_id AND user_id = auth.uid()), false),
    'arrived_at_meeting', v_arrived, 'routing_enabled', v_route, 'traffic_enabled', v_route,
    'next_change_at', v_next_change, 'refresh_after_seconds', 15);
END;
$fn$;

-- Also usable without enabling sharing: coordinates are checked transiently
-- and only an arrival timestamp is stored. The route endpoint uses this RPC.
CREATE FUNCTION public.anotara_check_meeting_arrival(
  p_trip_id uuid, p_latitude double precision, p_longitude double precision,
  p_accuracy_meters numeric DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE v_map jsonb; v_meeting jsonb; v_distance double precision;
BEGIN
  IF p_latitude IS NULL OR p_longitude IS NULL
    OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180
    OR (p_accuracy_meters IS NOT NULL AND NOT (p_accuracy_meters BETWEEN 0 AND 100000)) THEN
    RAISE EXCEPTION 'Invalid location' USING ERRCODE = '22023';
  END IF;
  v_map := public.anotara_get_trip_live_map(p_trip_id);
  IF NOT (v_map->>'routing_enabled')::boolean THEN RETURN v_map; END IF;
  v_meeting := v_map->'meeting_point';
  v_distance := 2 * 6371000 * asin(sqrt(least(1.0,
    power(sin(radians((v_meeting->>'latitude')::double precision - p_latitude) / 2), 2)
    + cos(radians(p_latitude)) * cos(radians((v_meeting->>'latitude')::double precision))
    * power(sin(radians((v_meeting->>'longitude')::double precision - p_longitude) / 2), 2))));
  IF p_accuracy_meters IS NOT NULL AND p_accuracy_meters <= 100 AND v_distance <= 100 THEN
    INSERT INTO public.trip_meetup_arrivals(trip_id, user_id, meeting_key)
    VALUES (p_trip_id, auth.uid(), v_meeting->>'key')
    ON CONFLICT (trip_id, user_id) DO UPDATE SET
      meeting_key = EXCLUDED.meeting_key, arrived_at = now();
    v_map := v_map || jsonb_build_object('arrived_at_meeting', true,
      'routing_enabled', false, 'traffic_enabled', false);
  END IF;
  RETURN v_map;
END;
$fn$;

-- Publish remains compatible with the existing client API. Arrival detection
-- shares the exact same validation and resolver used by the directions API.
CREATE FUNCTION public.anotara_live_location_arrival_trigger()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  IF NEW.is_active AND NEW.expires_at > statement_timestamp()
    AND NEW.user_id = auth.uid() THEN
    PERFORM public.anotara_check_meeting_arrival(NEW.trip_id, NEW.latitude,
      NEW.longitude, NEW.accuracy_meters);
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER anotara_live_location_arrival
AFTER INSERT OR UPDATE OF latitude, longitude, captured_at ON public.location_shares
FOR EACH ROW EXECUTE FUNCTION public.anotara_live_location_arrival_trigger();

CREATE TABLE public.trip_live_route_requests (
  trip_id uuid NOT NULL REFERENCES public.trips(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  requested_at timestamptz NOT NULL,
  PRIMARY KEY (trip_id, user_id)
);
ALTER TABLE public.trip_live_route_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.trip_live_route_requests FROM PUBLIC, anon, authenticated;

-- Atomic per-user/per-trip provider budget; coordinates are never persisted.
CREATE FUNCTION public.anotara_claim_meeting_route(
  p_trip_id uuid, p_latitude double precision, p_longitude double precision,
  p_accuracy_meters numeric DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE v_map jsonb; v_claimed boolean;
BEGIN
  v_map := public.anotara_check_meeting_arrival(p_trip_id, p_latitude, p_longitude, p_accuracy_meters);
  IF NOT (v_map->>'routing_enabled')::boolean THEN RETURN v_map; END IF;
  INSERT INTO public.trip_live_route_requests(trip_id, user_id, requested_at)
  VALUES (p_trip_id, auth.uid(), clock_timestamp())
  ON CONFLICT (trip_id, user_id) DO UPDATE SET requested_at = EXCLUDED.requested_at
    WHERE public.trip_live_route_requests.requested_at <= clock_timestamp() - interval '10 seconds'
  RETURNING true INTO v_claimed;
  IF v_claimed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Route refresh limited to once per 10 seconds' USING ERRCODE = 'P0001';
  END IF;
  RETURN v_map;
END;
$fn$;

REVOKE ALL ON FUNCTION public.anotara_live_map_meeting(uuid),
  public.anotara_live_location_arrival_trigger() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.anotara_configure_trip_live_map(uuid, uuid, timestamptz),
  public.anotara_get_trip_live_map(uuid),
  public.anotara_claim_meeting_route(uuid, double precision, double precision, numeric),
  public.anotara_check_meeting_arrival(uuid, double precision, double precision, numeric)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.anotara_configure_trip_live_map(uuid, uuid, timestamptz),
  public.anotara_get_trip_live_map(uuid),
  public.anotara_claim_meeting_route(uuid, double precision, double precision, numeric),
  public.anotara_check_meeting_arrival(uuid, double precision, double precision, numeric)
  TO authenticated;

COMMIT;
