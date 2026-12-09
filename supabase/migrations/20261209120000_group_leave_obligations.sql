-- Show only the signed-in member's own unsettled obligations, using the same
-- criteria as anotara_has_unsettled_group_obligations.
CREATE OR REPLACE FUNCTION public.anotara_group_leave_obligations(p_group_id uuid)
RETURNS TABLE (trip_id uuid, trip_name text, currency text, direction text,
               expense_count bigint, amount numeric)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE v_actor uuid := auth.uid();
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Sign in' USING ERRCODE = '28000';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.group_members gm JOIN public.groups g ON g.id = gm.group_id
    WHERE gm.group_id = p_group_id AND gm.user_id = v_actor
      AND gm.status = 'active' AND gm.role = 'member' AND g.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active group member required' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
    SELECT t.id, t.name::text, e.currency::text,
      CASE WHEN s.user_id = v_actor THEN 'owed' ELSE 'receivable' END,
      count(DISTINCT e.id), sum(s.share_amount)
    FROM public.trips t
    JOIN public.expenses e ON e.trip_id = t.id
    JOIN public.expense_shares s ON s.expense_id = e.id
    WHERE t.group_id = p_group_id AND NOT s.is_settled AND s.share_amount > 0
      AND s.user_id <> e.paid_by
      AND (s.user_id = v_actor OR e.paid_by = v_actor)
    GROUP BY t.id, t.name, e.currency,
      CASE WHEN s.user_id = v_actor THEN 'owed' ELSE 'receivable' END
    ORDER BY t.name, e.currency, 4;
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_group_leave_obligations(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.anotara_group_leave_obligations(uuid) TO authenticated;
