-- 20261204100000_anotara_groups_invites_update.sql
-- Small follow-up to 20261203120000_anotara_groups_invites.sql.
-- Run ONCE, AFTER that file and BEFORE 20261204161000_group_code_5_chars.sql.
-- Paste the whole file in the Supabase SQL Editor. Do NOT run V1 or V2 again.
--
-- Changes:
--   1. anotara_find_invitable_user: p_group_id may be null (Create Group flow,
--      where the group does not exist yet). Inviting stays organizer-only.
--   2. anotara_my_pending_invitations: also returns member_count.
-- Refuses to run twice, and refuses to run if the first migration is missing.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $guard$
begin
  if to_regprocedure('public.anotara_find_invitable_user(uuid,text)') is null
     or to_regprocedure('public.anotara_my_pending_invitations()') is null
     or to_regprocedure('public.anotara_delete_group(uuid)') is null then
    raise exception 'STOP: run 20261203120000_anotara_groups_invites.sql first.';
  end if;
  if pg_get_function_result('public.anotara_my_pending_invitations()'::regprocedure)
       like '%member_count%' then
    raise exception 'STOP: already applied (you ran the newer version of the first migration). Skip this file.';
  end if;
end;
$guard$;

-- 1. Search: group id optional. Same columns as before, so create-or-replace is allowed.
create or replace function public.anotara_find_invitable_user(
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
  -- p_group_id = null is used by the Create Group flow. Any signed-in user may
  -- search then; inviting is still organizer-only (anotara_send_group_invitation).
  if p_group_id is not null and not public.is_group_admin(p_group_id) then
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
    and (
      p_group_id is null
      or not exists (
        select 1 from public.group_members gm
        where gm.group_id = p_group_id and gm.user_id = p.id and gm.status = 'active'
      )
    )
  limit 10;
end;
$fn$;

revoke all on function public.anotara_find_invitable_user(uuid, text)
  from public, anon, authenticated;
grant execute on function public.anotara_find_invitable_user(uuid, text)
  to authenticated;

-- 2. Pending invitations: new column, so the function must be dropped and recreated.
drop function public.anotara_my_pending_invitations();

create function public.anotara_my_pending_invitations()
returns table (
  invitation_id uuid, group_id uuid, group_name text, group_avatar_url text,
  inviter_name text, inviter_username text, expires_at timestamptz, created_at timestamptz,
  member_count integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select gi.id, gi.group_id, g.name, g.avatar_url,
         nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), ''),
         p.username, gi.expires_at, gi.created_at,
         (select count(*)::integer from public.group_members gm
           where gm.group_id = g.id and gm.status = 'active')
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

do $verify$
begin
  if pg_get_function_result('public.anotara_my_pending_invitations()'::regprocedure)
       not like '%member_count%' then
    raise exception 'STOP: pending-invitations function was not updated';
  end if;
end;
$verify$;

commit;
notify pgrst, 'reload schema';