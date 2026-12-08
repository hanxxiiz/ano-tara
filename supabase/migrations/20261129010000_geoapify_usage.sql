-- Shared quota reservations and caller throttling for Geoapify requests.
CREATE TABLE IF NOT EXISTS public.itinerary_geoapify_usage (
  usage_date date NOT NULL,
  actor_id uuid NOT NULL,
  credits integer NOT NULL DEFAULT 0,
  requests integer NOT NULL DEFAULT 0,
  last_request timestamptz,
  minute_start timestamptz,
  minute_requests integer NOT NULL DEFAULT 0,
  PRIMARY KEY (usage_date, actor_id)
);
REVOKE ALL ON public.itinerary_geoapify_usage FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION public.itinerary_reserve_geoapify(p_actor uuid, p_units integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_total integer; v_count integer; v_last timestamptz; v_minute timestamptz; v_minute_count integer;
BEGIN
  IF p_actor IS NULL OR p_units < 1 OR p_units > 400 THEN RETURN false; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('itinerary_geoapify_daily_budget'));
  SELECT coalesce(sum(credits),0) INTO v_total FROM public.itinerary_geoapify_usage WHERE usage_date = (now() AT TIME ZONE 'UTC')::date;
  SELECT requests, last_request, minute_start, minute_requests INTO v_count, v_last, v_minute, v_minute_count FROM public.itinerary_geoapify_usage WHERE usage_date = (now() AT TIME ZONE 'UTC')::date AND actor_id = p_actor;
  IF v_total + p_units > 10000 OR coalesce(v_count,0) >= 1200 OR (v_minute > now() - interval '1 minute' AND v_minute_count >= 180) THEN RETURN false; END IF;
  INSERT INTO public.itinerary_geoapify_usage(usage_date,actor_id,credits,requests,last_request,minute_start,minute_requests)
  VALUES ((now() AT TIME ZONE 'UTC')::date,p_actor,p_units,1,now(),now(),1)
  ON CONFLICT (usage_date,actor_id) DO UPDATE SET credits = public.itinerary_geoapify_usage.credits + EXCLUDED.credits, requests = public.itinerary_geoapify_usage.requests + 1, last_request = EXCLUDED.last_request, minute_start = CASE WHEN public.itinerary_geoapify_usage.minute_start <= now() - interval '1 minute' THEN now() ELSE public.itinerary_geoapify_usage.minute_start END, minute_requests = CASE WHEN public.itinerary_geoapify_usage.minute_start <= now() - interval '1 minute' THEN 1 ELSE public.itinerary_geoapify_usage.minute_requests + 1 END;
  RETURN true;
END;
$fn$;
REVOKE ALL ON FUNCTION public.itinerary_reserve_geoapify(uuid,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.itinerary_reserve_geoapify(uuid,integer) TO service_role;
