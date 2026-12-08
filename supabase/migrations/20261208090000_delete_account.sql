-- AnoTara V2 follow-up: Delete Account (Settings -> Account and Security).
-- Apply ONCE, after the earlier V2 migrations.
--
-- The user must type their password. The database checks it, then:
--   1. Groups the user CREATED:
--        - no expense history  -> deleted with everything in them
--        - has expense history -> archived (hidden), so friends keep the
--          record of who paid what. The team's rule
--          anotara_prevent_financial_history_delete forbids deleting those.
--   2. Groups the user JOINED: the user leaves them (like anotara_leave_group),
--      and their availability, live location and invitations are removed.
--   3. Personal data is removed: preferences, notifications, subscription,
--      name, username and photo. The profile becomes "Deleted user".
--   4. The login is closed for good: email replaced, password scrambled,
--      Google/other sign-in links removed, all sessions ended, user banned.
--
-- Why not remove the auth.users row itself? Expenses, settlements, trips and
-- messages in friends' groups point at it with ON DELETE RESTRICT. Keeping an
-- empty, locked row keeps those shared records valid while nothing personal
-- remains.
--
-- The app removes the user's profile photo file from Storage afterwards
-- (Storage files must be deleted through the Storage API).

BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DO $guard$
BEGIN
  IF to_regprocedure('public.anotara_leave_group(uuid)') IS NULL
     OR to_regclass('public.member_availability') IS NULL THEN
    RAISE EXCEPTION 'STOP: this migration requires the AnoTara V2 schema';
  END IF;
  IF to_regprocedure('extensions.crypt(text,text)') IS NULL THEN
    RAISE EXCEPTION 'STOP: pgcrypto (extensions.crypt) is required';
  END IF;
  IF to_regprocedure('public.anotara_delete_my_account(text)') IS NOT NULL THEN
    RAISE EXCEPTION 'STOP: delete account is already installed. Refusing to reapply.';
  END IF;
END;
$guard$;

CREATE OR REPLACE FUNCTION public.anotara_delete_my_account(p_password text)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_hash text;
  v_group uuid;
  v_deleted integer := 0;
  v_archived integer := 0;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign-in required' USING ERRCODE = '28000';
  END IF;

  -- 0. Check the password.
  SELECT u.encrypted_password INTO v_hash
  FROM auth.users u WHERE u.id = v_uid
  FOR UPDATE;
  IF coalesce(v_hash, '') = '' THEN
    RAISE EXCEPTION 'This account has no password. Set a password first, then try again.'
      USING ERRCODE = '28P01', HINT = 'account:no_password';
  END IF;
  IF coalesce(p_password, '') = ''
     OR extensions.crypt(p_password, v_hash) IS DISTINCT FROM v_hash THEN
    RAISE EXCEPTION 'Incorrect password.'
      USING ERRCODE = '28P01', HINT = 'account:wrong_password';
  END IF;

  -- 1. Groups this user created.
  FOR v_group IN
    SELECT g.id FROM public.groups g WHERE g.created_by = v_uid FOR UPDATE
  LOOP
    IF EXISTS (
      SELECT 1 FROM public.trips t JOIN public.expenses e ON e.trip_id = t.id
      WHERE t.group_id = v_group
    ) THEN
      UPDATE public.groups
      SET archived_at = coalesce(archived_at, now()), updated_at = now()
      WHERE id = v_group;
      v_archived := v_archived + 1;
    ELSE
      -- These tables point at the group/trip members without ON DELETE
      -- CASCADE, so clear them first. Everything else cascades.
      DELETE FROM public.trip_location_permissions lp
        USING public.trips t
        WHERE lp.trip_id = t.id AND t.group_id = v_group;
      DELETE FROM public.member_availability WHERE group_id = v_group;
      DELETE FROM public.group_invite_codes WHERE group_id = v_group;
      DELETE FROM public.group_messages WHERE group_id = v_group;
      DELETE FROM public.groups WHERE id = v_group;
      v_deleted := v_deleted + 1;
    END IF;
  END LOOP;

  -- 2. Leave every other group and trip (records stay for the friends).
  UPDATE public.trip_location_permissions SET enabled = false
    WHERE user_id = v_uid;
  UPDATE public.location_shares SET is_active = false
    WHERE user_id = v_uid;
  UPDATE public.trip_members SET membership_status = 'left', left_at = now()
    WHERE user_id = v_uid AND membership_status = 'active';
  UPDATE public.group_members SET status = 'left'
    WHERE user_id = v_uid AND status = 'active';
  DELETE FROM public.member_availability WHERE user_id = v_uid;
  DELETE FROM public.group_invitations WHERE invitee_user_id = v_uid;

  -- 3. Personal data.
  DELETE FROM public.member_preferences WHERE user_id = v_uid;
  DELETE FROM public.notifications WHERE user_id = v_uid;
  DELETE FROM public.subscriptions WHERE user_id = v_uid;
  UPDATE public.profiles
  SET first_name = 'Deleted', last_name = 'user', username = NULL,
      avatar_url = NULL, updated_at = now()
  WHERE id = v_uid;

  -- 4. Close the login for good.
  UPDATE auth.users
  SET email = 'deleted-' || v_uid::text || '@deleted.anotara.invalid',
      phone = NULL,
      encrypted_password = extensions.crypt(
        gen_random_uuid()::text, extensions.gen_salt('bf')),
      raw_user_meta_data = '{"deleted": true}'::jsonb,
      banned_until = now() + interval '100 years',
      updated_at = now()
  WHERE id = v_uid;
  DELETE FROM auth.identities WHERE user_id = v_uid;
  DELETE FROM auth.sessions WHERE user_id = v_uid;
  DELETE FROM auth.refresh_tokens WHERE user_id = v_uid::text;

  RETURN pg_catalog.jsonb_build_object(
    'deleted_groups', v_deleted,
    'archived_groups', v_archived
  );
END;
$fn$;

REVOKE ALL ON FUNCTION public.anotara_delete_my_account(text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.anotara_delete_my_account(text) TO authenticated;

COMMIT;
