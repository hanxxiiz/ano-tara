-- A valid current code permits former members to rejoin, including those removed.
-- Membership quota checks and existing trip membership states remain in force.
CREATE OR REPLACE FUNCTION public.anotara_redeem_group_code(p_code text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_attempts integer;
  v_group uuid;
  v_group_name text;
  v_status text;
  v_inserted integer;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Sign in to join a group' USING ERRCODE = '28000';
  END IF;

  -- Unique key serializes concurrent attempts from the same authenticated user.
  INSERT INTO public.anotara_code_redeem_attempts AS a
    (user_id, window_started, attempt_count, last_attempt_at)
  VALUES (v_actor, now(), 1, now())
  ON CONFLICT (user_id) DO UPDATE SET
    window_started = CASE
      WHEN a.window_started <= now() - interval '15 minutes' THEN now()
      ELSE a.window_started END,
    attempt_count = CASE
      WHEN a.window_started <= now() - interval '15 minutes' THEN 1
      ELSE a.attempt_count + 1 END,
    last_attempt_at = now()
  RETURNING attempt_count INTO v_attempts;

  IF v_attempts > 5 THEN
    RETURN pg_catalog.jsonb_build_object(
      'success', false, 'group_id', NULL,
      'message', 'Too many attempts. Try again after 15 minutes.');
  END IF;

  -- Lock group to serialize with organizer code rotation (which locks group).
  SELECT gc.group_id, g.name
  INTO v_group, v_group_name
  FROM public.group_invite_codes AS gc
  JOIN public.groups AS g ON g.id = gc.group_id
  WHERE gc.code = upper(btrim(coalesce(p_code, '')))
    AND gc.expires_at > now()
    AND g.archived_at IS NULL
  FOR UPDATE OF g;

  IF v_group IS NULL THEN
    RETURN pg_catalog.jsonb_build_object(
      'success', false, 'group_id', NULL,
      'message', 'Invalid or expired invitation code.');
  END IF;

  SELECT gm.status INTO v_status
  FROM public.group_members AS gm
  WHERE gm.group_id = v_group AND gm.user_id = v_actor
  FOR UPDATE;

  IF v_status = 'active' THEN
    RETURN pg_catalog.jsonb_build_object(
      'success', true, 'group_id', v_group, 'group_name', v_group_name,
      'message', 'You are already a group member.');
  ELSIF v_status IN ('left', 'removed') THEN
    UPDATE public.group_members AS gm
      SET status = 'active', role = 'member', joined_at = now()
    WHERE gm.group_id = v_group AND gm.user_id = v_actor
      AND gm.status IN ('left', 'removed');
  ELSE
    INSERT INTO public.group_members (group_id, user_id, role, status)
    VALUES (v_group, v_actor, 'member', 'active')
    ON CONFLICT (group_id, user_id) DO NOTHING;
    GET DIAGNOSTICS v_inserted = ROW_COUNT;
    -- Handles another transaction adding/removing the user concurrently.
    IF v_inserted = 0 THEN
      SELECT gm.status INTO v_status FROM public.group_members AS gm
        WHERE gm.group_id = v_group AND gm.user_id = v_actor;
      IF v_status <> 'active' THEN
        RETURN pg_catalog.jsonb_build_object(
          'success', false, 'group_id', NULL,
          'message', 'Membership needs organizer review.');
      END IF;
    END IF;
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'success', true, 'group_id', v_group, 'group_name', v_group_name,
    'message', 'Joined group successfully.');
END;
$function$;
