-- Hosted Checkout migration. Retains historical QR payments and activation RPCs.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
ALTER TABLE public.payments ADD COLUMN provider_session_id text UNIQUE,
  ADD COLUMN checkout_url text, ADD COLUMN checkout_return_url text,
  ADD COLUMN captured_payment_id text UNIQUE;
ALTER TABLE public.payments DROP CONSTRAINT payments_method_check;
ALTER TABLE public.payments ADD CONSTRAINT payments_method_check CHECK(method IN ('qrph','hosted_checkout'));
ALTER TABLE public.payments DROP CONSTRAINT payments_status_check;
ALTER TABLE public.payments ADD CONSTRAINT payments_status_check CHECK(status IN ('pending','paid','failed','expired','cancelled'));
CREATE OR REPLACE FUNCTION public.anotara_create_payment(p_plan_id text)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_plan public.subscription_plans%ROWTYPE;
  v_current jsonb;
  v_amount numeric(10,2);
  v_reference text;
  v_payment public.payments%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign-in required' USING ERRCODE = '28000';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_uid::text, 99));

  -- Organizers only: same rule as the Manage Subscription screen.
  IF NOT EXISTS (
    SELECT 1 FROM public.groups g
    WHERE g.created_by = v_uid AND g.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Only group organizers can buy a plan. Create a group first.'
      USING ERRCODE = '42501', HINT = 'payment_not_allowed:not_organizer';
  END IF;

  SELECT * INTO v_plan FROM public.subscription_plans
  WHERE id = p_plan_id AND id IN ('plus','trip_pass') AND is_active = true;
  v_amount := CASE WHEN v_plan.id = 'trip_pass'
                   THEN v_plan.trip_pass_price ELSE v_plan.monthly_price END;
  IF v_plan.id IS NULL OR v_amount IS NULL OR v_amount <= 0 THEN
    RAISE EXCEPTION 'This plan cannot be bought'
      USING ERRCODE = '22023', HINT = 'payment_not_allowed:invalid_plan';
  END IF;

  -- Don't sell the plan the user already has, and don't sell Trip Pass on
  -- top of an active Plus (that would be a downgrade). Trip Pass -> Plus is
  -- allowed; Plus starts when the payment is confirmed.
  v_current := public.anotara_entitlements_for(v_uid);
  IF v_current->>'plan_id' = v_plan.id
     OR (v_current->>'plan_id' = 'plus' AND v_plan.id = 'trip_pass') THEN
    RAISE EXCEPTION 'Your % plan is active until %.',
      v_current->>'name',
      to_char((v_current->>'period_end')::timestamptz AT TIME ZONE 'Asia/Manila',
              'FMMonth FMDD, YYYY')
      USING HINT = 'payment_not_allowed:already_active';
  END IF;

  -- Retain an in-flight provider request until Xendit confirms its outcome.
  SELECT * INTO v_payment FROM public.payments
  WHERE user_id = v_uid AND provider = 'xendit_session_test' AND status = 'pending'
  ORDER BY created_at DESC LIMIT 1;
  IF v_payment.id IS NOT NULL THEN
    IF v_payment.plan_id <> p_plan_id THEN
      RAISE EXCEPTION 'Finish the pending payment first' USING ERRCODE = '22023';
    END IF;
    RETURN public.anotara_payment_json(v_payment) || '{"create_required":false}'::jsonb;
  END IF;
  v_reference := 'ANOTARA-' || gen_random_uuid()::text;
  INSERT INTO public.payments (
    user_id, plan_id, amount, method, provider, provider_reference, qr_payload, expires_at
  ) VALUES (
    v_uid, v_plan.id, v_amount, 'hosted_checkout', 'xendit_session_test', v_reference, '', now() + interval '30 minutes'
  )
  RETURNING * INTO v_payment;

  RETURN public.anotara_payment_json(v_payment) || '{"create_required":true}'::jsonb;
END;
$fn$;
CREATE OR REPLACE FUNCTION public.anotara_payment_json(p public.payments)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT pg_catalog.jsonb_build_object(
    'payment_id', p.id,
    'provider_request_id', p.provider_request_id,
    'provider_session_id', p.provider_session_id,
    'checkout_url', p.checkout_url,
    'plan_id', p.plan_id,
    'amount', p.amount,
    'currency', p.currency,
    'method', p.method,
    'provider', p.provider,
    'reference', p.provider_reference,
    'qr_payload', p.qr_payload,
    'status', p.status,
    'failure_reason', p.failure_reason,
    'expires_at', p.expires_at,
    'paid_at', p.paid_at,
    'plan_period_end', p.plan_period_end,
    'is_test', p.provider IN ('simulated','xendit_test','xendit_session_test')
  );
$fn$;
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
CREATE OR REPLACE FUNCTION public.anotara_get_payment_status(p_payment_id uuid)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_payment public.payments%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign-in required' USING ERRCODE = '28000';
  END IF;

  SELECT * INTO v_payment FROM public.payments
  WHERE id = p_payment_id AND user_id = v_uid
  FOR UPDATE;
  IF v_payment.id IS NULL THEN
    RAISE EXCEPTION 'Payment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_payment.provider NOT IN ('xendit_test','xendit_session_test') AND v_payment.status = 'pending' AND v_payment.expires_at <= now() THEN
    UPDATE public.payments
    SET status = 'expired',
        failure_reason = 'The QR code expired before payment was received',
        settled_at = now(), updated_at = now()
    WHERE id = v_payment.id
    RETURNING * INTO v_payment;
  END IF;

  RETURN public.anotara_payment_json(v_payment);
END;
$fn$;

CREATE FUNCTION public.anotara_record_checkout(p_reference text, p_session_id text,
 p_amount numeric, p_currency text, p_status text, p_url text, p_expires_at timestamptz,
 p_payment_id text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE p public.payments%ROWTYPE; u uuid;
BEGIN
 SELECT user_id INTO u FROM public.payments WHERE provider_reference=p_reference;
 IF u IS NULL THEN RAISE EXCEPTION 'Payment not found' USING ERRCODE='P0002'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,99));
 SELECT * INTO p FROM public.payments WHERE provider_reference=p_reference FOR UPDATE;
 IF p.provider <> 'xendit_session_test' OR p.amount IS DISTINCT FROM p_amount OR p_currency IS DISTINCT FROM 'PHP'
   OR p_session_id IS NULL OR p_session_id !~ '^ps-[a-zA-Z0-9-]{24,64}$'
   OR (p.provider_session_id IS NOT NULL AND p.provider_session_id<>p_session_id)
   OR p_url IS NULL OR p_url !~ '^https://(dev\.xen\.to|checkout-staging\.xendit\.co)/'
   OR p_expires_at IS NULL THEN
   RAISE EXCEPTION 'Checkout identity mismatch' USING ERRCODE='22023';
 END IF;
 IF p_status IS NULL OR p_status NOT IN ('ACTIVE','COMPLETED','CANCELED','EXPIRED') THEN
   RAISE EXCEPTION 'Unsupported session status' USING ERRCODE='22023';
 END IF;
 IF p_status='COMPLETED' AND (p_payment_id IS NULL OR p_payment_id !~ '^py-[a-zA-Z0-9-]{20,64}$') THEN
   RAISE EXCEPTION 'Verified capture required' USING ERRCODE='22023';
 END IF;
 IF p.captured_payment_id IS NOT NULL AND p_payment_id IS NOT NULL AND p.captured_payment_id<>p_payment_id THEN
   RAISE EXCEPTION 'Capture identity mismatch' USING ERRCODE='22023';
 END IF;
 UPDATE public.payments SET provider_session_id=p_session_id,checkout_url=p_url,
   expires_at=p_expires_at,updated_at=now() WHERE id=p.id;
 IF p_status='COMPLETED' THEN
   UPDATE public.payments SET captured_payment_id=p_payment_id WHERE id=p.id;
   RETURN public.anotara_settle_payment(p_reference,true);
 END IF;
 IF p_status IN ('CANCELED','EXPIRED') THEN
   UPDATE public.payments SET status=CASE WHEN p_status='CANCELED' THEN 'cancelled' ELSE 'expired' END,
     failure_reason=CASE WHEN p_status='CANCELED' THEN 'Checkout cancelled' ELSE 'Checkout expired' END,
     settled_at=now(),updated_at=now() WHERE id=p.id AND status='pending';
 END IF;
 SELECT * INTO p FROM public.payments WHERE id=p.id;
 RETURN public.anotara_payment_json(p);
END;
$fn$;
REVOKE ALL ON FUNCTION public.anotara_record_checkout(text,text,numeric,text,text,text,timestamptz,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.anotara_record_checkout(text,text,numeric,text,text,text,timestamptz,text) TO service_role;
COMMIT;
