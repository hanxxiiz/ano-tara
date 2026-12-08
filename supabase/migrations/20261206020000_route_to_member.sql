BEGIN;

SET LOCAL lock_timeout = '5s';

CREATE FUNCTION public.anotara_get_member_destination_context(p_trip_id uuid,p_member_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE v_map jsonb; v_member jsonb;
BEGIN
  -- Snapshot enforces active Going membership, consent and location expiry.
  v_map := public.anotara_get_trip_route_map(p_trip_id);
  IF p_member_id IS NULL OR p_member_id=auth.uid() THEN
    RAISE EXCEPTION 'Choose another member' USING ERRCODE='22023';
  END IF;
  IF v_map->>'phase' IN ('meetup','itinerary') THEN
    SELECT value INTO v_member FROM jsonb_array_elements(v_map->'members')
    WHERE value->>'user_id'=p_member_id::text;
  END IF;
  RETURN jsonb_build_object('map',v_map,'member',v_member);
END;
$fn$;

CREATE FUNCTION public.anotara_claim_member_destination_route(
  p_trip_id uuid,p_member_id uuid,p_latitude double precision,p_longitude double precision
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE v_context jsonb; v_claimed boolean;
BEGIN
  IF p_latitude IS NULL OR p_longitude IS NULL
     OR NOT (p_latitude BETWEEN -90 AND 90 AND p_longitude BETWEEN -180 AND 180) THEN
    RAISE EXCEPTION 'Invalid location' USING ERRCODE='22023';
  END IF;
  v_context := public.anotara_get_member_destination_context(p_trip_id,p_member_id);
  IF v_context->'member'='null'::jsonb THEN RETURN v_context; END IF;
  -- Shared viewer budget prevents switching members to bypass the cooldown.
  -- The supplied origin is used transiently and is never published or stored.
  INSERT INTO public.trip_live_route_requests(trip_id,user_id,requested_at)
  VALUES(p_trip_id,auth.uid(),clock_timestamp())
  ON CONFLICT(trip_id,user_id) DO UPDATE SET requested_at=EXCLUDED.requested_at
  WHERE public.trip_live_route_requests.requested_at <= clock_timestamp()-interval '10 seconds'
  RETURNING true INTO v_claimed;
  IF v_claimed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Route refresh limited to once per 10 seconds' USING ERRCODE='P0001';
  END IF;
  RETURN v_context;
END;
$fn$;

REVOKE ALL ON FUNCTION public.anotara_get_member_destination_context(uuid,uuid),
 public.anotara_claim_member_destination_route(uuid,uuid,double precision,double precision)
 FROM PUBLIC,anon,authenticated;

GRANT EXECUTE ON FUNCTION public.anotara_get_member_destination_context(uuid,uuid),
 public.anotara_claim_member_destination_route(uuid,uuid,double precision,double precision)
 TO authenticated;

COMMIT;
