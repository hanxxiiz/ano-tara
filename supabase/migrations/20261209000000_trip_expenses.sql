BEGIN;

ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS day_number integer
  CHECK (day_number > 0);

CREATE OR REPLACE FUNCTION public.anotara_validate_expense_day(
  p_trip_id uuid, p_day_number integer)
RETURNS void
LANGUAGE plpgsql SET search_path = ''
AS $fn$
BEGIN
  -- Lock the schedule while validating the assignment.
  PERFORM 1 FROM public.trips t
  WHERE t.id = p_trip_id AND (
    p_day_number IS NULL OR
    p_day_number BETWEEN 1 AND 1 +
      (coalesce(t.ends_at, t.starts_at) AT TIME ZONE t.timezone_name)::date -
      (t.starts_at AT TIME ZONE t.timezone_name)::date
  ) FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Choose a day within this trip' USING ERRCODE = '22023';
  END IF;
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_validate_expense_day(uuid, integer)
  FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.anotara_expense_members(p_trip_id uuid)
RETURNS TABLE(user_id uuid, name text, username text, eligible boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  IF NOT public.is_trip_member(p_trip_id) THEN
    RAISE EXCEPTION 'Trip membership is required' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
    WITH people AS (
      SELECT tm.user_id FROM public.trip_members tm WHERE tm.trip_id = p_trip_id
      UNION
      SELECT e.paid_by FROM public.expenses e WHERE e.trip_id = p_trip_id
      UNION
      SELECT s.user_id FROM public.expenses e
      JOIN public.expense_shares s ON s.expense_id = e.id WHERE e.trip_id = p_trip_id
    )
    SELECT m.user_id,
      coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''),
        nullif(p.username, ''), 'Trip member'),
      p.username,
      coalesce(tm.membership_status = 'active' AND gm.status = 'active', false)
    FROM people m
    JOIN public.trips t ON t.id = p_trip_id
    LEFT JOIN public.trip_members tm ON tm.trip_id = t.id AND tm.user_id = m.user_id
    LEFT JOIN public.group_members gm ON gm.group_id = t.group_id AND gm.user_id = m.user_id
    LEFT JOIN public.profiles p ON p.id = m.user_id
    ORDER BY 2, 1;
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_expense_members(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.anotara_expense_members(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.anotara_create_trip_expense(
  p_trip_id uuid, p_description text, p_amount numeric,
  p_paid_by uuid, p_split_method text, p_members jsonb,
  p_category text, p_day_number integer, p_expense_id uuid)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_group uuid;
  v_expense uuid;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Sign in to add an expense' USING ERRCODE='28000';
  END IF;
  SELECT t.group_id INTO v_group FROM public.trips t WHERE t.id=p_trip_id;
  IF v_group IS NULL THEN
    RAISE EXCEPTION 'Trip not found' USING ERRCODE='22023';
  END IF;
  PERFORM 1 FROM public.groups g
    WHERE g.id=v_group AND g.archived_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Group is unavailable' USING ERRCODE='42501';
  END IF;
  PERFORM 1 FROM public.trips t WHERE t.id=p_trip_id FOR SHARE;
  IF NOT EXISTS (
    SELECT 1 FROM public.trips t
    JOIN public.trip_members tm ON tm.trip_id=t.id
    JOIN public.group_members gm ON gm.group_id=t.group_id AND gm.user_id=tm.user_id
    WHERE t.id=p_trip_id AND t.status IN ('upcoming','ongoing')
      AND tm.user_id=v_actor AND tm.membership_status='active'
      AND gm.status='active'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.trip_members tm
    JOIN public.trips t ON t.id=tm.trip_id
    JOIN public.group_members gm ON gm.group_id=t.group_id AND gm.user_id=tm.user_id
    WHERE tm.trip_id=p_trip_id AND tm.user_id=p_paid_by
      AND tm.membership_status='active' AND gm.status='active'
  ) THEN
    RAISE EXCEPTION 'An active member and active expense payer are required on an open trip'
      USING ERRCODE='42501';
  END IF;
  IF p_description IS NULL OR length(btrim(p_description)) NOT BETWEEN 1 AND 160
    OR p_amount IS NULL OR p_amount NOT BETWEEN 0.01 AND 9999999999.99 OR p_amount<>round(p_amount,2)
    OR coalesce(length(btrim(p_category)),0) NOT BETWEEN 1 AND 80 THEN
    RAISE EXCEPTION 'Invalid description, amount or category'
      USING ERRCODE='22023';
  END IF;
  PERFORM public.anotara_validate_expense_day(p_trip_id,p_day_number);
  -- Retrying the same form after a lost response returns the original record.
  IF EXISTS (
    SELECT 1 FROM public.expenses e
    WHERE e.id=p_expense_id AND e.trip_id=p_trip_id AND e.created_by=v_actor
  ) THEN
    RETURN p_expense_id;
  END IF;
  INSERT INTO public.expenses
    (id,trip_id,paid_by,created_by,description,amount,currency,category,split_method,day_number)
  VALUES (p_expense_id,p_trip_id,p_paid_by,v_actor,btrim(p_description),p_amount,'PHP',
    nullif(btrim(p_category),''),p_split_method,p_day_number)
  RETURNING id INTO v_expense;
  PERFORM public.anotara_replace_expense_shares(
    v_expense,p_trip_id,p_paid_by,p_amount,p_split_method,p_members);
  RETURN v_expense;
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_create_trip_expense(uuid,text,numeric,uuid,text,jsonb,text,integer,uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.anotara_create_trip_expense(uuid,text,numeric,uuid,text,jsonb,text,integer,uuid)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.anotara_edit_trip_expense(
  p_expense_id uuid, p_description text, p_amount numeric,
  p_split_method text, p_members jsonb,
  p_category text, p_day_number integer, p_paid_by uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_trip uuid;
  v_group uuid;
  v_exp public.expenses%ROWTYPE;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Sign in to edit expenses' USING ERRCODE='28000';
  END IF;
  SELECT e.trip_id,t.group_id INTO v_trip,v_group
    FROM public.expenses e JOIN public.trips t ON t.id=e.trip_id
    WHERE e.id=p_expense_id;
  IF v_trip IS NULL THEN RAISE EXCEPTION 'Expense not found' USING ERRCODE='22023'; END IF;
  PERFORM 1 FROM public.groups g WHERE g.id=v_group AND g.archived_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Group unavailable' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM public.trips t WHERE t.id=v_trip FOR SHARE;
  SELECT e.* INTO v_exp FROM public.expenses e WHERE e.id=p_expense_id FOR UPDATE;
  IF NOT FOUND OR v_exp.created_by <> v_actor
     OR NOT EXISTS (
       SELECT 1 FROM public.trips t
       JOIN public.trip_members tm ON tm.trip_id=t.id AND tm.user_id=v_actor
       JOIN public.group_members gm ON gm.group_id=t.group_id AND gm.user_id=v_actor
       WHERE t.id=v_trip AND t.status IN ('upcoming','ongoing')
         AND tm.membership_status='active' AND gm.status='active'
     ) THEN
    RAISE EXCEPTION 'Only the expense creator may edit an open trip expense'
      USING ERRCODE='42501';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.expense_shares s
    WHERE s.expense_id=p_expense_id AND s.user_id<>v_exp.paid_by AND s.is_settled
      AND s.share_amount>0
  ) OR EXISTS (SELECT 1 FROM public.settlements st WHERE st.expense_id=p_expense_id) THEN
    RAISE EXCEPTION 'Expense cannot be edited after a repayment has been recorded'
      USING ERRCODE='42501';
  END IF;
  IF p_description IS NULL OR length(btrim(p_description)) NOT BETWEEN 1 AND 160
     OR p_amount IS NULL OR p_amount NOT BETWEEN 0.01 AND 9999999999.99 OR p_amount<>round(p_amount,2)
     OR coalesce(length(btrim(p_category)),0) NOT BETWEEN 1 AND 80 THEN
    RAISE EXCEPTION 'Invalid description, amount or category' USING ERRCODE='22023';
  END IF;
  PERFORM public.anotara_validate_expense_day(v_trip,p_day_number);
  IF NOT EXISTS (
    SELECT 1 FROM public.trip_members tm
    JOIN public.group_members gm ON gm.group_id=v_group AND gm.user_id=tm.user_id
    WHERE tm.trip_id=v_trip AND tm.user_id=p_paid_by
      AND tm.membership_status='active' AND gm.status='active'
  ) THEN
    RAISE EXCEPTION 'Choose an active trip member as payer' USING ERRCODE='22023';
  END IF;
  UPDATE public.expenses e
    SET description=btrim(p_description),amount=p_amount,
        split_method=p_split_method,category=nullif(btrim(p_category),''),day_number=p_day_number,paid_by=p_paid_by
    WHERE e.id=p_expense_id;
  PERFORM public.anotara_replace_expense_shares(
    p_expense_id,v_trip,p_paid_by,p_amount,p_split_method,p_members);
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_edit_trip_expense(uuid,text,numeric,text,jsonb,text,integer,uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.anotara_edit_trip_expense(uuid,text,numeric,text,jsonb,text,integer,uuid)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.anotara_confirm_repayment(
  p_expense_id uuid, p_debtor_id uuid)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_group uuid;
  v_exp public.expenses%ROWTYPE;
  v_share numeric;
  v_settlement uuid;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'Sign in' USING ERRCODE='28000'; END IF;
  SELECT t.group_id INTO v_group FROM public.expenses e
    JOIN public.trips t ON t.id=e.trip_id WHERE e.id=p_expense_id;
  IF v_group IS NULL THEN RAISE EXCEPTION 'Expense not found' USING ERRCODE='22023'; END IF;
  PERFORM 1 FROM public.groups g WHERE g.id=v_group FOR UPDATE;
  SELECT * INTO v_exp FROM public.expenses WHERE id=p_expense_id FOR UPDATE;
  IF NOT FOUND OR v_exp.paid_by<>v_actor OR p_debtor_id=v_actor
     OR NOT public.is_trip_member(v_exp.trip_id) THEN
    RAISE EXCEPTION 'Only the original expense payer can verify another member''s repayment'
      USING ERRCODE='42501';
  END IF;
  SELECT s.share_amount INTO v_share
    FROM public.expense_shares s
    WHERE s.expense_id=p_expense_id AND s.user_id=p_debtor_id
      AND NOT s.is_settled AND s.share_amount>0
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No outstanding share for that member'
      USING ERRCODE='22023';
  END IF;
  UPDATE public.expense_shares
    SET is_settled=true, settled_at=now()
    WHERE expense_id=p_expense_id AND user_id=p_debtor_id;
  INSERT INTO public.settlements
    (expense_id,trip_id,payer_id,payee_id,amount,currency,status,paid_at)
  VALUES
    (p_expense_id,v_exp.trip_id,p_debtor_id,v_actor,v_share,v_exp.currency,'paid',now())
  RETURNING id INTO v_settlement;
  RETURN v_settlement;
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_confirm_repayment(uuid,uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.anotara_confirm_repayment(uuid,uuid)
  TO authenticated;

COMMIT;
