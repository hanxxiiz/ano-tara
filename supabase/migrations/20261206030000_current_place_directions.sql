BEGIN;

CREATE FUNCTION public.anotara_get_place_route_context(p_trip_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_map jsonb; v_place jsonb;
BEGIN
  v_map := public.anotara_get_trip_route_map(p_trip_id);
  IF v_map->>'phase'='meetup' AND (v_map->>'routing_enabled')::boolean THEN
    v_place := v_map->'meeting_point';
  ELSIF v_map->>'phase'='itinerary' THEN
    v_place := v_map->'current_activity';
  END IF;
  IF v_place->>'latitude' IS NULL OR v_place->>'longitude' IS NULL THEN v_place := NULL; END IF;
  IF v_place IS NOT NULL THEN
    v_place := v_place || jsonb_build_object('expires_at',v_place->>'ends_at',
      'captured_at',md5(concat_ws('|',v_place->>'id',v_place->>'latitude',v_place->>'longitude',v_place->>'starts_at',v_place->>'ends_at')));
  END IF;
  RETURN jsonb_build_object('map',v_map,'member',v_place);
END;
$fn$;

CREATE FUNCTION public.anotara_claim_place_route(p_trip_id uuid,p_latitude double precision,p_longitude double precision,p_accuracy_meters numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_context jsonb; v_claimed boolean;
BEGIN
  IF p_latitude IS NULL OR p_longitude IS NULL OR NOT (p_latitude BETWEEN -90 AND 90 AND p_longitude BETWEEN -180 AND 180) THEN
    RAISE EXCEPTION 'Invalid location' USING ERRCODE='22023';
  END IF;
  v_context := public.anotara_get_place_route_context(p_trip_id);
  IF v_context->'map'->>'phase'='meetup' THEN
    PERFORM public.anotara_claim_meeting_route(p_trip_id,p_latitude,p_longitude,p_accuracy_meters);
    RETURN public.anotara_get_place_route_context(p_trip_id);
  END IF;
  IF v_context->'member'='null'::jsonb THEN RETURN v_context; END IF;
  INSERT INTO public.trip_live_route_requests(trip_id,user_id,requested_at)
  VALUES(p_trip_id,auth.uid(),clock_timestamp())
  ON CONFLICT(trip_id,user_id) DO UPDATE SET requested_at=EXCLUDED.requested_at
  WHERE public.trip_live_route_requests.requested_at <= clock_timestamp()-interval '10 seconds'
  RETURNING true INTO v_claimed;
  IF v_claimed IS DISTINCT FROM true THEN RAISE EXCEPTION 'Route refresh limited to once per 10 seconds' USING ERRCODE='P0001'; END IF;
  RETURN v_context;
END;
$fn$;

REVOKE ALL ON FUNCTION public.anotara_get_place_route_context(uuid),public.anotara_claim_place_route(uuid,double precision,double precision,numeric) FROM PUBLIC,anon,authenticated;

GRANT EXECUTE ON FUNCTION public.anotara_get_place_route_context(uuid),public.anotara_claim_place_route(uuid,double precision,double precision,numeric) TO authenticated;

COMMIT;
