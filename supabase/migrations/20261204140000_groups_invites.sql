-- 20261204140000_groups_invites.sql
-- Groups, Invite Codes, and Invitations feature support.
--
-- RUN ONCE in the Supabase SQL Editor, on the project that already has V2 and
-- the later migrations (20261123160000 .. 20261123190000). Paste the WHOLE file
-- at once. Do NOT run V1 or V2 again.
--
-- This file does NOT touch the group avatar column, bucket, or storage policies.
-- Those come from 20261123190000_group_avatars.sql, which you already applied.
--
-- What this adds:
--   1. anotara_find_invitable_user    (organizer searches by username/email)
--   2. anotara_my_pending_invitations (invitee can see group name/avatar/inviter)
--   3. anotara_delete_group           (organizer-only; refuses groups with expenses)
-- It does not delete, rewrite, or move any existing data.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Safety guards.
do $guard$
begin
  if to_regprocedure('public.anotara_redeem_group_code(text)') is null
     or to_regprocedure('public.anotara_remove_group_member(uuid,uuid)') is null then
    raise exception 'STOP: V2 objects not found. Wrong project?';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'groups' and column_name = 'avatar_url'
  ) then
    raise exception 'STOP: groups.avatar_url not found. The group_avatars migration has not been applied to this project.';
  end if;
  if to_regprocedure('public.anotara_my_pending_invitations()') is not null
     or to_regprocedure('public.anotara_delete_group(uuid)') is not null then
    raise exception 'STOP: one of this migration''s functions already exists. It was probably already applied.';
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. Organizer searches for a registered user by username prefix or exact email.
--    profiles has first_name, last_name, username, avatar_url.
-- ---------------------------------------------------------------------------
-- A version of this function already exists in your database (found Dec 4).
-- Check where it came from BEFORE running this file (see the guide, Step 1b).
-- This replaces it so it uses the real profiles columns.
drop function if exists public.anotara_find_invitable_user(uuid, text);

create function public.anotara_find_invitable_user(
  p_group_id uuid,
  p_query text
)
returns table (user_id uuid, username text, first_name text, last_name text, avatar_url text)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  q text := lower(btrim(coalesce(p_query, '')));
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not public.is_group_admin(p_group_id) then
    raise exception 'organizer_only' using errcode = '42501';
  end if;
  if length(q) < 3 then
    return;
  end if;

  return query
  select p.id, p.username, p.first_name, p.last_name, p.avatar_url
  from public.profiles p
  join auth.users u on u.id = p.id
  where p.id <> (select auth.uid())
    and (
      lower(u.email) = q                                           -- exact email only
      or (p.username is not null and starts_with(lower(p.username), q))
    )
    and not exists (
      select 1 from public.group_members gm
      where gm.group_id = p_group_id and gm.user_id = p.id and gm.status = 'active'
    )
  limit 10;
end;
$fn$;

revoke all on function public.anotara_find_invitable_user(uuid, text)
  from public, anon, authenticated;
grant execute on function public.anotara_find_invitable_user(uuid, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Pending invitations for the signed-in user.
--    Needed because an invitee is not yet a member, so RLS on groups hides the
--    group name from them.
-- ---------------------------------------------------------------------------
create function public.anotara_my_pending_invitations()
returns table (
  invitation_id uuid, group_id uuid, group_name text, group_avatar_url text,
  inviter_name text, inviter_username text, expires_at timestamptz, created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select gi.id, gi.group_id, g.name, g.avatar_url,
         nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), ''),
         p.username, gi.expires_at, gi.created_at
  from public.group_invitations gi
  join public.groups g on g.id = gi.group_id and g.archived_at is null
  left join public.profiles p on p.id = gi.inviter_id
  where gi.invitee_user_id = (select auth.uid())
    and gi.status = 'pending'
    and gi.expires_at > now()
  order by gi.created_at desc;
$fn$;

revoke all on function public.anotara_my_pending_invitations()
  from public, anon, authenticated;
grant execute on function public.anotara_my_pending_invitations()
  to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Delete a group (organizer only).
--    - Refuses if any trip in the group has expenses (financial history is kept).
--    - Clears the V2 tables whose foreign keys do NOT cascade
--      (trip_location_permissions, member_availability, group_messages,
--       group_invite_codes). The remaining child rows cascade from groups.
--    - The whole call is one transaction: any failure undoes everything.
--    If a later migration added another table that points at groups or trips
--    WITHOUT on delete cascade, the delete will fail safely; see Step 1,
--    query 6 in the guide.
-- ---------------------------------------------------------------------------
create function public.anotara_delete_group(p_group_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  -- Lock the group (same pattern V2 uses) so no expense is added mid-delete.
  perform 1 from public.groups g where g.id = p_group_id for update;
  if not found or not public.is_group_admin(p_group_id) then
    raise exception 'organizer_only' using errcode = '42501';
  end if;

  if exists (
    select 1
    from public.trips t
    join public.expenses e on e.trip_id = t.id
    where t.group_id = p_group_id
  ) then
    raise exception 'group_has_expenses' using errcode = '42501';
  end if;

  delete from public.trip_location_permissions
   where trip_id in (select t.id from public.trips t where t.group_id = p_group_id);
  delete from public.member_availability where group_id = p_group_id;
  delete from public.group_messages      where group_id = p_group_id;
  delete from public.group_invite_codes  where group_id = p_group_id;

  -- Cascades: group_members, group_invitations, notifications, trips and
  -- everything under trips (members, itinerary, meeting points, locations).
  delete from public.groups where id = p_group_id;
end;
$fn$;

revoke all on function public.anotara_delete_group(uuid)
  from public, anon, authenticated;
grant execute on function public.anotara_delete_group(uuid)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Postconditions: fail (and roll back) if anything is missing.
-- ---------------------------------------------------------------------------
do $verify$
begin
  if to_regprocedure('public.anotara_find_invitable_user(uuid,text)') is null
     or to_regprocedure('public.anotara_my_pending_invitations()') is null
     or to_regprocedure('public.anotara_delete_group(uuid)') is null then
    raise exception 'STOP: expected objects missing';
  end if;
end;
$verify$;

commit;
notify pgrst, 'reload schema';