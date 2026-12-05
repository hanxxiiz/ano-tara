-- Other members' estimated routes use only their fresh, consented positions.
-- The viewer's own arrival must not prevent watching other members approach.
CREATE FUNCTION public.anotara_get_trip_route_map(p_trip_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_map jsonb := public.anotara_get_trip_live_map(p_trip_id);
  v_member jsonb; v_members jsonb := '[]'::jsonb; v_arrived boolean;
BEGIN
  FOR v_member IN SELECT value FROM jsonb_array_elements(v_map->'members') LOOP
    SELECT EXISTS(SELECT 1 FROM public.trip_meetup_arrivals a
      WHERE a.trip_id=p_trip_id AND a.user_id=(v_member->>'user_id')::uuid
        AND a.meeting_key=v_map->'meeting_point'->>'key') INTO v_arrived;
    v_members := v_members || jsonb_build_array(v_member || jsonb_build_object(
      'arrived_at_meeting',v_arrived,
      'routing_enabled',v_map->>'phase'='meetup' AND NOT v_arrived));
  END LOOP;
  RETURN v_map || jsonb_build_object('members',v_members,
    'trip_ends_at',(SELECT ends_at FROM public.trips WHERE id=p_trip_id));
END;
$fn$;

CREATE FUNCTION public.anotara_get_member_meeting_route_context(p_trip_id uuid,p_member_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE v_map jsonb; v_member jsonb;
BEGIN
  v_map := public.anotara_get_trip_route_map(p_trip_id);
  IF p_member_id IS NULL OR p_member_id=auth.uid() THEN
    RAISE EXCEPTION 'Use View Directions for your own route' USING ERRCODE='22023';
  END IF;
  IF v_map->>'phase'='meetup' THEN
    SELECT value INTO v_member FROM jsonb_array_elements(v_map->'members')
    WHERE value->>'user_id'=p_member_id::text AND (value->>'routing_enabled')::boolean;
  END IF;
  -- Hidden/expired/nonconsenting/arrived/nonmember targets all return no route.
  RETURN jsonb_build_object('map',v_map,'member',v_member);
END;
$fn$;

CREATE TABLE public.trip_member_route_requests (
  trip_id uuid NOT NULL REFERENCES public.trips(id) ON DELETE CASCADE,
  viewer_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  requested_at timestamptz NOT NULL,
  PRIMARY KEY(trip_id,viewer_id,member_id),
  CHECK(viewer_id<>member_id)
);
ALTER TABLE public.trip_member_route_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.trip_member_route_requests FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.anotara_claim_member_meeting_route(p_trip_id uuid,p_member_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE v_context jsonb; v_claimed boolean;
BEGIN
  v_context := public.anotara_get_member_meeting_route_context(p_trip_id,p_member_id);
  IF v_context->'member'='null'::jsonb THEN RETURN v_context; END IF;
  INSERT INTO public.trip_member_route_requests(trip_id,viewer_id,member_id,requested_at)
  VALUES(p_trip_id,auth.uid(),p_member_id,clock_timestamp())
  ON CONFLICT(trip_id,viewer_id,member_id) DO UPDATE SET requested_at=EXCLUDED.requested_at
  WHERE public.trip_member_route_requests.requested_at <= clock_timestamp()-interval '10 seconds'
  RETURNING true INTO v_claimed;
  IF v_claimed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Route refresh limited to once per 10 seconds' USING ERRCODE='P0001';
  END IF;
  RETURN v_context;
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_get_trip_route_map(uuid),
  public.anotara_get_member_meeting_route_context(uuid,uuid),
  public.anotara_claim_member_meeting_route(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.anotara_get_trip_route_map(uuid),
  public.anotara_get_member_meeting_route_context(uuid,uuid),
  public.anotara_claim_member_meeting_route(uuid,uuid) TO authenticated;
