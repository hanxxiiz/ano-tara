-- Preserve paid subscription terms without introducing another billing table.
-- Current-row uniqueness, existing quotas, server pricing and checkout APIs stay.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
ALTER TABLE public.subscriptions ADD COLUMN plan_history jsonb NOT NULL DEFAULT '[]'::jsonb
  CHECK (jsonb_typeof(plan_history)='array');
COMMENT ON COLUMN public.subscriptions.plan_history IS
  'Completed/replaced paid terms; server-only append on period replacement. Effective end truncates on successful upgrade.';

-- Recover available pre-migration history from the immutable paid-payment ledger.
-- Review-only late captures did not activate a term and must not become history.
WITH terms AS (
 SELECT p.*, lead(p.paid_at) OVER (PARTITION BY p.user_id ORDER BY p.paid_at,p.id) AS next_start
 FROM public.payments p WHERE p.status='paid' AND p.paid_at IS NOT NULL
   AND p.plan_period_end IS NOT NULL
   AND coalesce(p.failure_reason,'') NOT LIKE 'Late confirmation:%'
   AND coalesce(p.failure_reason,'') NOT LIKE 'Verified capture:%'
)
UPDATE public.subscriptions s SET plan_history=coalesce((
 SELECT jsonb_agg(jsonb_build_object(
   'plan_id',t.plan_id,'period_start',t.paid_at,
   'period_end',least(t.plan_period_end,coalesce(t.next_start,t.plan_period_end),
      CASE WHEN s.current_period_start>t.paid_at THEN s.current_period_start ELSE t.plan_period_end END),
   'scheduled_period_end',t.plan_period_end,'provider_reference',t.provider_reference
 ) ORDER BY t.paid_at,t.id)
 FROM terms t WHERE t.user_id=s.user_id
   AND t.provider_reference IS DISTINCT FROM s.provider_subscription_id
), '[]'::jsonb);

CREATE FUNCTION public.anotara_preserve_subscription_term()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE v_end timestamptz;
BEGIN
 -- No caller can silently replace the archive along with a current-row update.
 NEW.plan_history := OLD.plan_history;
 IF OLD.plan_id IN ('plus','trip_pass') AND OLD.current_period_end IS NOT NULL
    AND ROW(OLD.plan_id,OLD.current_period_start,OLD.current_period_end,OLD.provider_subscription_id)
        IS DISTINCT FROM ROW(NEW.plan_id,NEW.current_period_start,NEW.current_period_end,NEW.provider_subscription_id) THEN
   v_end := least(OLD.current_period_end,coalesce(NEW.current_period_start,now()));
   NEW.plan_history := OLD.plan_history || jsonb_build_array(jsonb_build_object(
     'plan_id',OLD.plan_id,'period_start',OLD.current_period_start,'period_end',v_end,
     'scheduled_period_end',OLD.current_period_end,'provider_reference',OLD.provider_subscription_id
   ));
 END IF;
 RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_preserve_subscription_term() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER anotara_preserve_subscription_term
 BEFORE UPDATE ON public.subscriptions FOR EACH ROW
 EXECUTE FUNCTION public.anotara_preserve_subscription_term();

CREATE FUNCTION public.anotara_subscription_state_for(p_user_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $fn$
DECLARE v_current jsonb; v_plan text; v_end timestamptz;
BEGIN
 v_current := public.anotara_entitlements_for(p_user_id);
 SELECT h.plan_id,h.period_end INTO v_plan,v_end FROM (
   SELECT s.plan_id,s.current_period_end AS period_end,s.current_period_start AS period_start,0::bigint AS ordinal
   FROM public.subscriptions s WHERE s.user_id=p_user_id
   UNION ALL
   SELECT h.value->>'plan_id',(h.value->>'period_end')::timestamptz,
     (h.value->>'period_start')::timestamptz,h.ordinality
   FROM public.subscriptions s CROSS JOIN LATERAL jsonb_array_elements(s.plan_history) WITH ORDINALITY AS h(value,ordinality)
   WHERE s.user_id=p_user_id
 ) h WHERE h.plan_id IN ('plus','trip_pass') AND h.period_end<=now()
 ORDER BY h.period_end DESC,h.period_start DESC NULLS LAST,h.ordinal DESC,h.plan_id LIMIT 1;
 RETURN jsonb_build_object(
   'subscription_state',CASE WHEN v_current->>'plan_id' IN ('plus','trip_pass')
     THEN 'active_'||(v_current->>'plan_id') WHEN v_plan IS NOT NULL THEN 'expired_'||v_plan ELSE 'free' END,
   'last_expired_plan_id',v_plan,'last_expired_at',v_end
 );
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_subscription_state_for(uuid) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.anotara_settle_payment(
  p_reference text,
  p_paid boolean,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_payment public.payments%ROWTYPE;
  v_start timestamptz := now();
  v_end timestamptz;
  v_user uuid;
  v_current jsonb;
BEGIN
  SELECT user_id INTO v_user FROM public.payments
  WHERE provider_reference = p_reference;
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Payment not found' USING ERRCODE = 'P0002';
  END IF;

  -- Same per-user lock as anotara_create_payment (taken first, before the
  -- row lock, so the two can never wait on each other).
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_user::text, 99));

  SELECT * INTO v_payment FROM public.payments
  WHERE provider_reference = p_reference
  FOR UPDATE;

  -- Already decided: do nothing (idempotent).
  IF v_payment.status = 'paid' OR (v_payment.status <> 'pending' AND NOT (p_paid AND v_payment.provider IN ('xendit_test','xendit_session_test'))) THEN
    RETURN public.anotara_payment_json(v_payment);
  END IF;

  IF NOT p_paid THEN
    UPDATE public.payments
    SET status = 'failed',
        failure_reason = coalesce(nullif(trim(p_reason), ''), 'Payment was not completed'),
        settled_at = now(), updated_at = now()
    WHERE id = v_payment.id
    RETURNING * INTO v_payment;
    RETURN public.anotara_payment_json(v_payment);
  END IF;

  IF v_payment.expires_at <= now() AND v_payment.provider NOT IN ('xendit_test','xendit_session_test') THEN
    UPDATE public.payments
    SET status = 'expired',
        failure_reason = 'The QR code expired before payment was received',
        settled_at = now(), updated_at = now()
    WHERE id = v_payment.id
    RETURNING * INTO v_payment;
    RETURN public.anotara_payment_json(v_payment);
  END IF;

  -- A late success from an older request must not replace a newer purchase.
  SELECT s.current_period_end INTO v_end FROM public.subscriptions s
  WHERE s.user_id = v_user AND EXISTS (
    SELECT 1 FROM public.payments newer WHERE newer.user_id = v_user
      AND newer.status = 'paid' AND newer.created_at > v_payment.created_at
  );
  IF FOUND THEN
    UPDATE public.payments SET status = 'paid', paid_at = now(), settled_at = now(),
      plan_period_end = v_end, updated_at = now(),
      failure_reason = 'Late confirmation: newer purchase retained; review required'
    WHERE id = v_payment.id RETURNING * INTO v_payment;
    RETURN public.anotara_payment_json(v_payment);
  END IF;
  -- Recheck at activation as well as reservation. A legacy/late payment can
  -- arrive after another purchase: never replace an active equivalent/higher
  -- tier, even though its provider capture must still be recorded as paid.
  v_current := public.anotara_entitlements_for(v_user);
  IF v_current->>'plan_id' = v_payment.plan_id
     OR (v_current->>'plan_id' = 'plus' AND v_payment.plan_id = 'trip_pass') THEN
    UPDATE public.payments SET status='paid', paid_at=now(), settled_at=now(),
      plan_period_end=(v_current->>'period_end')::timestamptz, updated_at=now(),
      failure_reason='Verified capture: active plan retained; review required'
    WHERE id=v_payment.id RETURNING * INTO v_payment;
    RETURN public.anotara_payment_json(v_payment);
  END IF;
  -- Paid: activate the plan from now.
  v_end := CASE v_payment.plan_id
             WHEN 'trip_pass' THEN v_start + interval '30 days'
             ELSE v_start + interval '1 month'
           END;

  INSERT INTO public.subscriptions AS s (
    user_id, plan_id, status, billing_interval, provider,
    provider_subscription_id, current_period_start, current_period_end,
    cancel_at_period_end, updated_at
  ) VALUES (
    v_payment.user_id, v_payment.plan_id, 'active',
    CASE WHEN v_payment.plan_id = 'trip_pass' THEN 'trip_pass' ELSE 'month' END,
    v_payment.provider, v_payment.provider_reference, v_start, v_end,
    false, now()
  )
  ON CONFLICT (user_id) DO UPDATE SET
    plan_id = EXCLUDED.plan_id,
    status = 'active',
    billing_interval = EXCLUDED.billing_interval,
    provider = EXCLUDED.provider,
    provider_subscription_id = EXCLUDED.provider_subscription_id,
    current_period_start = EXCLUDED.current_period_start,
    current_period_end = EXCLUDED.current_period_end,
    cancel_at_period_end = false,
    updated_at = now();

  UPDATE public.payments
  SET status = 'paid', paid_at = now(), settled_at = now(),
      plan_period_end = v_end, failure_reason = NULL, updated_at = now()
  WHERE id = v_payment.id
  RETURNING * INTO v_payment;

  RETURN public.anotara_payment_json(v_payment);
END;
$fn$;
CREATE OR REPLACE FUNCTION public.anotara_get_subscription_usage()
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_entitlements jsonb;
  v_window_start timestamptz;
  v_window_end timestamptz;
  v_groups_used integer;
  v_trips_used integer;
  v_ai_used integer;
  v_member_groups jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign-in required' USING ERRCODE = '28000';
  END IF;

  v_entitlements := public.anotara_entitlements_for(v_uid);
  SELECT w.window_start, w.window_end INTO v_window_start, v_window_end
  FROM public.anotara_ai_usage_window(v_entitlements) w;

  SELECT count(*) INTO v_groups_used
  FROM public.groups g
  WHERE g.created_by = v_uid AND g.archived_at IS NULL;

  SELECT count(*) INTO v_trips_used
  FROM public.trips t
  WHERE t.created_by = v_uid AND t.status IN ('upcoming','ongoing');

  SELECT count(*) INTO v_ai_used
  FROM public.usage_events ue
  WHERE ue.user_id = v_uid
    AND ue.event_type = 'ai_itinerary_generation'
    AND ue.created_at >= v_window_start;

  SELECT coalesce(
           pg_catalog.jsonb_agg(
             pg_catalog.jsonb_build_object(
               'group_id', g.id,
               'group_name', g.name,
               'used', (SELECT count(*) FROM public.group_members gm
                        WHERE gm.group_id = g.id AND gm.status = 'active'))
             ORDER BY g.created_at),
           '[]'::jsonb)
    INTO v_member_groups
  FROM public.groups g
  WHERE g.created_by = v_uid AND g.archived_at IS NULL;

  RETURN pg_catalog.jsonb_build_object(
    'plan_id', v_entitlements->>'plan_id',
    'plan_name', v_entitlements->>'name',
    'period_start', v_entitlements->'period_start',
    'period_end', v_entitlements->'period_end',
    'groups', pg_catalog.jsonb_build_object(
      'used', v_groups_used,
      'limit', v_entitlements->'max_groups'),
    'active_trips', pg_catalog.jsonb_build_object(
      'used', v_trips_used,
      'limit', v_entitlements->'max_active_trips'),
    'ai_generations', pg_catalog.jsonb_build_object(
      'used', v_ai_used,
      'limit', v_entitlements->'ai_generations_limit',
      'period_start', v_window_start,
      'resets_at', v_window_end),
    'members_per_group', pg_catalog.jsonb_build_object(
      'limit', v_entitlements->'max_members_per_group',
      'groups', v_member_groups)
  ) || public.anotara_subscription_state_for(v_uid);
END;
$fn$;
-- Existing ACLs survive CREATE OR REPLACE. Explicitly retain service-only settlement.
REVOKE ALL ON FUNCTION public.anotara_settle_payment(text,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.anotara_settle_payment(text,boolean,text) TO service_role;
REVOKE ALL ON FUNCTION public.anotara_get_subscription_usage() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.anotara_get_subscription_usage() TO authenticated;
COMMIT;
