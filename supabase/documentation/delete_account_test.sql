-- Manual test for 20261208090000_delete_account.sql
-- -----------------------------------------------------------------------------
-- HOW TO USE: run the migration first, then paste this WHOLE file into the
-- Supabase SQL Editor and press Run.
--   * If every check passes you see "Success" (PASS notices may be hidden).
--   * Any failure stops the script with "TEST FAILED: ...".
--   * The last line is ROLLBACK: the fake users, groups and expense are
--     thrown away. Nothing is saved.
--
-- Fake users: e1 = deletes their account (password "Test-pass-123")
--             e2 = their friend
-- Groups:  A = created by e1, no expenses  -> must be DELETED
--          B = created by e1, has expense  -> must be ARCHIVED (expense kept)
--          C = created by e2, e1 is member -> e1 must LEAVE, group stays
-- -----------------------------------------------------------------------------
BEGIN;

INSERT INTO auth.users (id, email, encrypted_password, raw_user_meta_data, aud, role)
VALUES
  ('00000000-0000-0000-0000-0000000000e1', 'delete-test-e1@example.invalid',
   extensions.crypt('Test-pass-123', extensions.gen_salt('bf')),
   '{"first_name":"Erin","last_name":"Test","username":"erin_delete_test"}',
   'authenticated', 'authenticated'),
  ('00000000-0000-0000-0000-0000000000e2', 'delete-test-e2@example.invalid',
   extensions.crypt('Other-pass-123', extensions.gen_salt('bf')),
   '{"first_name":"Eli","last_name":"Friend","username":"eli_delete_test"}',
   'authenticated', 'authenticated');

-- e1 needs Plus to own two groups (Free allows one).
INSERT INTO public.subscriptions (user_id, plan_id, status, current_period_start, current_period_end)
VALUES ('00000000-0000-0000-0000-0000000000e1', 'plus', 'active', now(), now() + interval '1 month');

-- Groups (created as the database owner, like the app's RPCs would).
INSERT INTO public.groups (id, name, created_by) VALUES
  ('00000000-0000-0000-0000-00000000a00a', 'Delete test A', '00000000-0000-0000-0000-0000000000e1'),
  ('00000000-0000-0000-0000-00000000a00b', 'Delete test B', '00000000-0000-0000-0000-0000000000e1'),
  ('00000000-0000-0000-0000-00000000a00c', 'Delete test C', '00000000-0000-0000-0000-0000000000e2');

INSERT INTO public.group_members (group_id, user_id, role, status) VALUES
  ('00000000-0000-0000-0000-00000000a00a', '00000000-0000-0000-0000-0000000000e2', 'member', 'active'),
  ('00000000-0000-0000-0000-00000000a00b', '00000000-0000-0000-0000-0000000000e2', 'member', 'active'),
  ('00000000-0000-0000-0000-00000000a00c', '00000000-0000-0000-0000-0000000000e1', 'member', 'active')
ON CONFLICT (group_id, user_id) DO NOTHING;

INSERT INTO public.group_messages (group_id, sender_id, message_text) VALUES
  ('00000000-0000-0000-0000-00000000a00a', '00000000-0000-0000-0000-0000000000e2', 'see you!');

INSERT INTO public.trips (id, group_id, created_by, name, status) VALUES
  ('00000000-0000-0000-0000-00000000b00b', '00000000-0000-0000-0000-00000000a00b',
   '00000000-0000-0000-0000-0000000000e1', 'Trip with expense', 'upcoming');

-- The expense is inserted directly, skipping the app's expense checks
-- (they are not what this test is about).
SET LOCAL session_replication_role = replica;
INSERT INTO public.expenses (id, trip_id, paid_by, created_by, description, amount)
VALUES ('00000000-0000-0000-0000-00000000c00b', '00000000-0000-0000-0000-00000000b00b',
        '00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000e1',
        'Gas', 500);
SET LOCAL session_replication_role = origin;

-- Act as e1, exactly like the app.
SELECT set_config('request.jwt.claims',
  '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

-- 1. A wrong password changes nothing.
DO $t$
DECLARE v_hint text;
BEGIN
  BEGIN
    PERFORM public.anotara_delete_my_account('wrong-password');
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_hint = PG_EXCEPTION_HINT;
  END;
  IF v_hint IS DISTINCT FROM 'account:wrong_password' THEN
    RAISE EXCEPTION 'TEST FAILED: wrong password was not refused (hint %)', v_hint;
  END IF;
  RAISE NOTICE 'PASS: wrong password refused';
END $t$;

-- 2. The right password deletes / archives / leaves.
DO $t$
DECLARE r jsonb := public.anotara_delete_my_account('Test-pass-123');
BEGIN
  IF (r->>'deleted_groups')::int <> 1 OR (r->>'archived_groups')::int <> 1 THEN
    RAISE EXCEPTION 'TEST FAILED: unexpected result %', r;
  END IF;
  RAISE NOTICE 'PASS: account deleted: %', r;
END $t$;

-- 3. Check the results as the database owner.
RESET ROLE;
DO $t$
BEGIN
  IF EXISTS (SELECT 1 FROM public.groups WHERE id = '00000000-0000-0000-0000-00000000a00a') THEN
    RAISE EXCEPTION 'TEST FAILED: group A (no expenses) was not deleted';
  END IF;
  IF (SELECT archived_at FROM public.groups WHERE id = '00000000-0000-0000-0000-00000000a00b') IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.expenses WHERE id = '00000000-0000-0000-0000-00000000c00b') THEN
    RAISE EXCEPTION 'TEST FAILED: group B should be archived with its expense kept';
  END IF;
  IF (SELECT status FROM public.group_members
      WHERE group_id = '00000000-0000-0000-0000-00000000a00c'
        AND user_id = '00000000-0000-0000-0000-0000000000e1') <> 'left'
     OR (SELECT archived_at FROM public.groups WHERE id = '00000000-0000-0000-0000-00000000a00c') IS NOT NULL THEN
    RAISE EXCEPTION 'TEST FAILED: e1 should have left friend''s group C, which stays active';
  END IF;
  IF EXISTS (SELECT 1 FROM public.profiles
             WHERE id = '00000000-0000-0000-0000-0000000000e1'
               AND (username IS NOT NULL OR first_name <> 'Deleted')) THEN
    RAISE EXCEPTION 'TEST FAILED: profile still has personal data';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users
             WHERE id = '00000000-0000-0000-0000-0000000000e1'
               AND (email NOT LIKE 'deleted-%' OR banned_until IS NULL
                    OR banned_until < now() + interval '1 year'
                    OR extensions.crypt('Test-pass-123', encrypted_password) = encrypted_password)) THEN
    RAISE EXCEPTION 'TEST FAILED: login was not closed';
  END IF;
  IF (SELECT email FROM auth.users WHERE id = '00000000-0000-0000-0000-0000000000e2')
       <> 'delete-test-e2@example.invalid' THEN
    RAISE EXCEPTION 'TEST FAILED: the friend''s account was touched';
  END IF;
  RAISE NOTICE 'PASS: groups deleted/archived/left correctly, personal data removed, login closed';
END $t$;

ROLLBACK;
