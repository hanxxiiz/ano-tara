CREATE OR REPLACE FUNCTION public.anotara_delete_itinerary_items(p_item_ids uuid[])
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_count integer;
BEGIN
  IF p_item_ids IS NULL OR cardinality(p_item_ids) = 0 OR array_position(p_item_ids, NULL) IS NOT NULL THEN
    RAISE EXCEPTION 'At least one item is required';
  END IF;
  PERFORM 1 FROM public.itinerary_items WHERE id = ANY(p_item_ids) ORDER BY id FOR UPDATE;
  SELECT count(*) INTO v_count FROM public.itinerary_items WHERE id = ANY(p_item_ids);
  IF v_count <> (SELECT count(DISTINCT id) FROM unnest(p_item_ids) AS ids(id)) THEN
    RAISE EXCEPTION 'Itinerary item not found';
  END IF;
  IF EXISTS (SELECT 1 FROM public.itinerary_items WHERE id = ANY(p_item_ids) AND NOT public.anotara_p3_manage_trip(trip_id)) THEN
    RAISE EXCEPTION 'Only an active organizer may delete itinerary items' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.itinerary_items WHERE id = ANY(p_item_ids);
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_delete_itinerary_items(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.anotara_delete_itinerary_items(uuid[]) TO authenticated;
