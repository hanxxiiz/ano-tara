-- AnoTara V2 follow-up: QR Ph payments and plan activation.
-- Requires 20261127091612_subscription_quota_enforcement.sql. Apply ONCE.
--
-- How a payment works
--   1. The app calls anotara_create_payment('plus' | 'trip_pass').
--      The DATABASE decides the price (the app never sends an amount), checks
--      the user is a group organizer, and returns a QR code to show.
--   2. The user pays by scanning the QR in GCash / Maya / their bank app.
--   3. The payment provider tells us the result (a "webhook"). That calls
--      anotara_settle_payment(reference, paid, reason) with the service key.
--        - paid    -> the plan is activated with an expiry date
--                     (Plus = 1 month, Trip Pass = 30 days).
--        - failed  -> the plan is NOT changed.
--        - too late (QR expired) -> the plan is NOT changed.
--   4. The app polls anotara_get_payment_status(id) to show the result.
--
-- No real payment provider is connected yet. Until one is, payments use the
-- 'simulated' provider: the QR is a test code, and the app shows "test
-- payment" buttons that call anotara_simulate_payment(), which runs exactly the
-- same settle step a real webhook would. Turn this off for production with:
--   UPDATE public.anotara_payment_settings SET simulation_enabled = false;
--
-- Plan expiry needs no scheduled job: anotara_entitlements_for() only counts a
-- subscription while current_period_end > now(), so the user falls back to
-- Free automatically on the expiry date.
--
-- Card data: QR Ph payments never involve card numbers, and this table has no
-- column for card numbers, CVV or bank passwords. Only the provider's
-- reference string is stored.

BEGIN;

SET LOCAL lock_timeout = '5s';

SET LOCAL statement_timeout = '60s';

DO $guard$
BEGIN
  IF to_regprocedure('public.anotara_entitlements_for(uuid)') IS NULL THEN
    RAISE EXCEPTION 'STOP: apply the subscription quota migration first';
  END IF;
  IF to_regclass('public.payments') IS NOT NULL THEN
    RAISE EXCEPTION 'STOP: payments are already installed. Refusing to reapply.';
  END IF;
END;
$guard$;

-- ============================================================================
-- 1. TABLES
-- ============================================================================

CREATE TABLE public.payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  plan_id text NOT NULL REFERENCES public.subscription_plans(id),
  amount numeric(10,2) NOT NULL CHECK (amount > 0),
  currency text NOT NULL DEFAULT 'PHP' CHECK (currency = 'PHP'),
  method text NOT NULL DEFAULT 'qrph' CHECK (method = 'qrph'),
  provider text NOT NULL,
  provider_reference text NOT NULL UNIQUE,
  qr_payload text NOT NULL,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','paid','failed','expired')),
  failure_reason text,
  expires_at timestamptz NOT NULL,
  paid_at timestamptz,
  settled_at timestamptz,
  plan_period_end timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE public.payments IS
  'QR Ph plan purchases. Written only by SECURITY DEFINER functions. Never stores card or bank credentials.';

CREATE INDEX anotara_payments_user_created_idx
  ON public.payments (user_id, created_at DESC);

CREATE INDEX anotara_payments_pending_idx
  ON public.payments (user_id) WHERE status = 'pending';

-- One-row settings table (id is always true).
CREATE TABLE public.anotara_payment_settings (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  simulation_enabled boolean NOT NULL DEFAULT true,
  qr_valid_minutes integer NOT NULL DEFAULT 15 CHECK (qr_valid_minutes BETWEEN 1 AND 1440),
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.anotara_payment_settings DEFAULT VALUES;

-- Users may READ their own payments. Nobody writes directly: only the
-- functions below can create or change a payment.
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.anotara_payment_settings ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.payments, public.anotara_payment_settings
  FROM PUBLIC, anon, authenticated;

GRANT SELECT ON public.payments TO authenticated;

CREATE POLICY payments_select_own ON public.payments
  FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));

-- ============================================================================
-- 2. INTERNAL HELPERS
-- ============================================================================

CREATE OR REPLACE FUNCTION public.anotara_payment_json(p public.payments)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT pg_catalog.jsonb_build_object(
    'payment_id', p.id,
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
    'is_test', p.provider = 'simulated'
  );
$fn$;

-- The settle step. A real provider's webhook (Edge Function payment-webhook)
-- and the test buttons both end up here. Safe to call twice: a payment that
-- is no longer pending is returned unchanged (webhooks are often repeated).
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
  IF v_payment.status <> 'pending' THEN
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

  IF v_payment.expires_at <= now() THEN
    UPDATE public.payments
    SET status = 'expired',
        failure_reason = 'The QR code expired before payment was received',
        settled_at = now(), updated_at = now()
    WHERE id = v_payment.id
    RETURNING * INTO v_payment;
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

-- ============================================================================
-- 3. APP-CALLABLE FUNCTIONS
-- ============================================================================

-- Starts a payment and returns the QR to show.
CREATE OR REPLACE FUNCTION public.anotara_create_payment(p_plan_id text)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_plan public.subscription_plans%ROWTYPE;
  v_settings public.anotara_payment_settings%ROWTYPE;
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
  WHERE id = p_plan_id AND is_active = true;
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

  SELECT * INTO v_settings FROM public.anotara_payment_settings WHERE id;
  IF NOT coalesce(v_settings.simulation_enabled, false) THEN
    -- When a real provider is connected, its Edge Function creates the
    -- payment (it needs the secret API key) instead of this function.
    RAISE EXCEPTION 'Online payment is not available yet'
      USING HINT = 'payment_not_allowed:provider_unavailable';
  END IF;

  -- Only one open QR at a time: older pending ones can no longer be paid.
  UPDATE public.payments
  SET status = 'expired', failure_reason = 'Replaced by a newer payment',
      settled_at = now(), updated_at = now()
  WHERE user_id = v_uid AND status = 'pending';

  v_reference := 'SIM-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16));

  INSERT INTO public.payments (
    user_id, plan_id, amount, provider, provider_reference, qr_payload, expires_at
  ) VALUES (
    v_uid, v_plan.id, v_amount, 'simulated', v_reference,
    'ANOTARA-QRPH-TEST|' || v_reference || '|PHP|' || v_amount::text,
    now() + make_interval(mins => v_settings.qr_valid_minutes)
  )
  RETURNING * INTO v_payment;

  RETURN public.anotara_payment_json(v_payment);
END;
$fn$;

-- Returns the latest state of one of the caller's payments. A pending
-- payment whose QR has run out is marked expired here.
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

  IF v_payment.status = 'pending' AND v_payment.expires_at <= now() THEN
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

-- TEST MODE ONLY: pretends to be the bank app. Runs the same settle step as a
-- real webhook. Refused once simulation_enabled is turned off.
CREATE OR REPLACE FUNCTION public.anotara_simulate_payment(
  p_payment_id uuid,
  p_outcome text
)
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
  IF NOT coalesce(
    (SELECT simulation_enabled FROM public.anotara_payment_settings WHERE id), false
  ) THEN
    RAISE EXCEPTION 'Test payments are turned off' USING ERRCODE = '42501';
  END IF;
  IF p_outcome NOT IN ('paid','failed') THEN
    RAISE EXCEPTION 'Outcome must be paid or failed' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_payment FROM public.payments
  WHERE id = p_payment_id AND user_id = v_uid;
  IF v_payment.id IS NULL OR v_payment.provider <> 'simulated' THEN
    RAISE EXCEPTION 'Payment not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN public.anotara_settle_payment(
    v_payment.provider_reference,
    p_outcome = 'paid',
    CASE WHEN p_outcome = 'failed' THEN 'Payment was declined (test)' END
  );
END;
$fn$;

-- ============================================================================
-- 4. PERMISSIONS
-- ============================================================================

REVOKE ALL ON FUNCTION public.anotara_payment_json(public.payments),
  public.anotara_settle_payment(text,boolean,text),
  public.anotara_create_payment(text),
  public.anotara_get_payment_status(uuid),
  public.anotara_simulate_payment(uuid,text)
  FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.anotara_create_payment(text),
  public.anotara_get_payment_status(uuid),
  public.anotara_simulate_payment(uuid,text)
  TO authenticated;

-- Only the server (webhook Edge Function with the service key) may settle.
GRANT EXECUTE ON FUNCTION public.anotara_settle_payment(text,boolean,text)
  TO service_role;

-- ============================================================================
-- 5. POSTCONDITIONS
-- ============================================================================

DO $check$
BEGIN
  IF has_function_privilege('authenticated',
       'public.anotara_settle_payment(text,boolean,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'STOP: users must not be able to settle payments';
  END IF;
  IF has_table_privilege('authenticated', 'public.payments', 'INSERT')
     OR has_table_privilege('authenticated', 'public.payments', 'UPDATE') THEN
    RAISE EXCEPTION 'STOP: users must not write payments directly';
  END IF;
  IF has_table_privilege('authenticated', 'public.anotara_payment_settings', 'SELECT') THEN
    RAISE EXCEPTION 'STOP: payment settings must stay private';
  END IF;
END;
$check$;

COMMIT;
