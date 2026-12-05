CREATE OR REPLACE FUNCTION public.anotara_reorder_itinerary_items(p_trip_id uuid, p_item_ids uuid[])
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_count integer;
BEGIN
  IF NOT public.anotara_p3_manage_trip(p_trip_id) THEN
    RAISE EXCEPTION 'Only an active organizer may reorder itinerary items' USING ERRCODE = '42501';
  END IF;
  IF p_item_ids IS NULL OR cardinality(p_item_ids) = 0 OR array_position(p_item_ids, NULL) IS NOT NULL OR cardinality(p_item_ids) <> (SELECT count(DISTINCT id) FROM unnest(p_item_ids) AS ids(id)) THEN
    RAISE EXCEPTION 'Invalid item list';
  END IF;
  PERFORM 1 FROM public.itinerary_items WHERE id = ANY(p_item_ids) ORDER BY id FOR UPDATE;
  SELECT count(*) INTO v_count FROM public.itinerary_items WHERE trip_id = p_trip_id AND id = ANY(p_item_ids);
  IF v_count <> cardinality(p_item_ids) THEN RAISE EXCEPTION 'Item not found in trip'; END IF;
  UPDATE public.itinerary_items AS item SET sort_order = ordered.position::integer, updated_at = now()
    FROM unnest(p_item_ids) WITH ORDINALITY AS ordered(id, position)
    WHERE item.id = ordered.id AND item.trip_id = p_trip_id;
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_reorder_itinerary_items(uuid,uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.anotara_reorder_itinerary_items(uuid,uuid[]) TO authenticated;
