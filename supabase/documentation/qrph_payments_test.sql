-- Manual test for 20261207120000_qrph_payments.sql
-- -----------------------------------------------------------------------------
-- HOW TO USE: run the migration first, then paste this WHOLE file into the
-- Supabase SQL Editor and press Run.
--   * Every check prints "PASS: ..." as a NOTICE.
--   * Any failure stops the script with "TEST FAILED: ...".
--   * The last line is ROLLBACK, so the fake users, groups and payments
--     created here are thrown away. Nothing is saved.
--
-- Fake users: c1 = organizer (buys Plus), c2 = member who created no group,
--             c3 = organizer (buys Trip Pass).
-- -----------------------------------------------------------------------------
BEGIN;

INSERT INTO auth.users (id, email, raw_user_meta_data, aud, role)
SELECT format('00000000-0000-0000-0000-%s', lpad(to_hex(n), 12, '0'))::uuid,
       format('payment-test-%s@example.invalid', n), '{}'::jsonb,
       'authenticated', 'authenticated'
FROM generate_series(193, 195) AS n;   -- 193 = 0xc1

CREATE FUNCTION pg_temp.act_as(p_n integer) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims',
    pg_catalog.json_build_object(
      'sub', format('00000000-0000-0000-0000-%s', lpad(to_hex(p_n), 12, '0')),
      'role', 'authenticated')::text, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.act_as(integer) TO authenticated;

-- Returns the HINT of the error a statement raises (NULL if it succeeds).
CREATE FUNCTION pg_temp.hint_of(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_hint text;
BEGIN
  EXECUTE p_sql;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS v_hint = PG_EXCEPTION_HINT;
  RETURN coalesce(nullif(v_hint, ''), SQLERRM);
END $$;
GRANT EXECUTE ON FUNCTION pg_temp.hint_of(text) TO authenticated;

SET LOCAL ROLE authenticated;

-- 1. A member who created no group cannot start a payment.
SELECT pg_temp.act_as(194);
DO $t$
BEGIN
  IF pg_temp.hint_of($$SELECT public.anotara_create_payment('plus')$$)
     IS DISTINCT FROM 'payment_not_allowed:not_organizer' THEN
    RAISE EXCEPTION 'TEST FAILED: a non-organizer could start a payment';
  END IF;
  RAISE NOTICE 'PASS: members cannot buy plans';
END $t$;

-- 2. The organizer gets a pending QR payment, priced by the database.
SELECT pg_temp.act_as(193);
INSERT INTO public.groups(name, created_by) VALUES ('Payment test group', auth.uid());
DO $t$
DECLARE p jsonb := public.anotara_create_payment('plus');
BEGIN
  IF p->>'status' <> 'pending' OR (p->>'amount')::numeric <> 199
     OR p->>'qr_payload' IS NULL OR (p->>'is_test')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'TEST FAILED: unexpected new payment %', p;
  END IF;
  IF public.anotara_current_entitlements()->>'plan_id' <> 'free' THEN
    RAISE EXCEPTION 'TEST FAILED: plan changed before payment';
  END IF;
  RAISE NOTICE 'PASS: pending QR payment created: %', p;
END $t$;

-- 3. Users cannot write payments or settle them themselves.
DO $t$
BEGIN
  IF pg_temp.hint_of($$UPDATE public.payments SET status = 'paid'$$) IS NULL
     OR pg_temp.hint_of($$SELECT public.anotara_settle_payment('x', true)$$) IS NULL THEN
    RAISE EXCEPTION 'TEST FAILED: a user could mark a payment as paid';
  END IF;
  RAISE NOTICE 'PASS: only the server can confirm payments';
END $t$;

-- 4. A FAILED payment does not change the plan.
DO $t$
DECLARE
  v_id uuid := (SELECT id FROM public.payments WHERE status = 'pending' AND user_id = auth.uid());
  p jsonb := public.anotara_simulate_payment(v_id, 'failed');
BEGIN
  IF p->>'status' <> 'failed'
     OR public.anotara_current_entitlements()->>'plan_id' <> 'free' THEN
    RAISE EXCEPTION 'TEST FAILED: failed payment result %', p;
  END IF;
  RAISE NOTICE 'PASS: failed payment kept the Free plan';
END $t$;

-- 5. A PAID payment activates Plus for 1 month and raises the limits.
DO $t$
DECLARE
  v_new jsonb := public.anotara_create_payment('plus');
  p jsonb := public.anotara_simulate_payment((v_new->>'payment_id')::uuid, 'paid');
  e jsonb := public.anotara_current_entitlements();
BEGIN
  IF p->>'status' <> 'paid' OR e->>'plan_id' <> 'plus' THEN
    RAISE EXCEPTION 'TEST FAILED: paid payment did not activate Plus: % / %', p, e;
  END IF;
  IF (e->>'period_end')::timestamptz <> now() + interval '1 month' THEN
    RAISE EXCEPTION 'TEST FAILED: Plus should end in 1 month, got %', e->>'period_end';
  END IF;
  IF (public.anotara_get_subscription_usage()->'groups'->>'limit')::int <> 10 THEN
    RAISE EXCEPTION 'TEST FAILED: Plus group limit not applied';
  END IF;
  RAISE NOTICE 'PASS: Plus active until %', e->>'period_end';
END $t$;

-- 6. Can't buy Plus again or downgrade to Trip Pass while Plus is active.
DO $t$
BEGIN
  IF pg_temp.hint_of($$SELECT public.anotara_create_payment('plus')$$)
       IS DISTINCT FROM 'payment_not_allowed:already_active'
     OR pg_temp.hint_of($$SELECT public.anotara_create_payment('trip_pass')$$)
       IS DISTINCT FROM 'payment_not_allowed:already_active' THEN
    RAISE EXCEPTION 'TEST FAILED: double purchase / downgrade allowed';
  END IF;
  RAISE NOTICE 'PASS: no double purchase or downgrade';
END $t$;

-- 7. Trip Pass: an EXPIRED QR does not activate anything; a paid one gives 30 days.
SELECT pg_temp.act_as(195);
INSERT INTO public.groups(name, created_by) VALUES ('Trip pass group', auth.uid());
SELECT set_config('test.pass_payment',
  public.anotara_create_payment('trip_pass')->>'payment_id', true);

RESET ROLE;   -- as database owner: pretend 20 minutes have passed
UPDATE public.payments SET expires_at = now() - interval '1 minute'
WHERE id = current_setting('test.pass_payment')::uuid;
SET LOCAL ROLE authenticated;

DO $t$
DECLARE
  p jsonb := public.anotara_simulate_payment(current_setting('test.pass_payment')::uuid, 'paid');
  e jsonb;
BEGIN
  IF p->>'status' <> 'expired'
     OR public.anotara_current_entitlements()->>'plan_id' <> 'free' THEN
    RAISE EXCEPTION 'TEST FAILED: expired QR changed the plan: %', p;
  END IF;
  p := public.anotara_create_payment('trip_pass');
  p := public.anotara_simulate_payment((p->>'payment_id')::uuid, 'paid');
  e := public.anotara_current_entitlements();
  IF e->>'plan_id' <> 'trip_pass'
     OR (e->>'period_end')::timestamptz <> now() + interval '30 days' THEN
    RAISE EXCEPTION 'TEST FAILED: Trip Pass not active for 30 days: %', e;
  END IF;
  RAISE NOTICE 'PASS: expired QR ignored; Trip Pass active until %', e->>'period_end';
END $t$;

-- 8. A repeated webhook changes nothing; an expired plan falls back to Free.
RESET ROLE;
DO $t$
DECLARE
  v_ref text := (SELECT provider_reference FROM public.payments
                 WHERE status = 'paid' AND plan_id = 'plus' LIMIT 1);
  p jsonb := public.anotara_settle_payment(v_ref, false, 'late duplicate');
BEGIN
  IF p->>'status' <> 'paid' THEN
    RAISE EXCEPTION 'TEST FAILED: duplicate webhook changed a paid payment';
  END IF;
  RAISE NOTICE 'PASS: duplicate webhook ignored';
END $t$;

UPDATE public.subscriptions SET current_period_end = now() - interval '1 second'
WHERE user_id = '00000000-0000-0000-0000-0000000000c1';
SET LOCAL ROLE authenticated;
SELECT pg_temp.act_as(193);
DO $t$
BEGIN
  IF public.anotara_current_entitlements()->>'plan_id' <> 'free'
     OR NOT EXISTS (SELECT 1 FROM public.groups WHERE created_by = auth.uid()) THEN
    RAISE EXCEPTION 'TEST FAILED: expired Plus did not fall back to Free (data kept)';
  END IF;
  RAISE NOTICE 'PASS: Plus expired on its date, back on Free, groups kept';
END $t$;

ROLLBACK;
