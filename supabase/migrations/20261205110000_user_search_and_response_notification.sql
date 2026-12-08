-- 20261205100000_anotara_user_search_and_response_notifications.sql
-- Run ONCE in the Supabase SQL Editor, AFTER:
--   20261203120000_anotara_groups_invites.sql
--   20261204100000_anotara_groups_invites_update.sql
-- Paste the whole file. Do NOT run V1 or V2 again.
--
-- 1. Better user search for inviting people:
--      - matches ANYWHERE in username, first name, last name, "first last",
--        and the part of the email before the @ ("ple" finds "apple")
--      - a complete email address also matches exactly
--      - only users with a verified email are returned
--      - best matches first (exact, then starts-with, then contains)
-- 2. When someone accepts or declines a group invitation, the person who
--    invited them gets an in-app notification.
--
-- Privacy trade-off: partial email matching lets a signed-in user discover
-- that accounts exist whose email contains some text. The result never shows
-- the email itself, needs 3+ characters, and returns at most 20 people.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $guard$
begin
  if to_regprocedure('public.anotara_find_invitable_user(uuid,text)') is null then
    raise exception 'STOP: run the earlier groups/invites migrations first.';
  end if;
  if exists (select 1 from pg_trigger
             where tgname = 'anotara_group_invitation_response_notification'
               and not tgisinternal) then
    raise exception 'STOP: already applied.';
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. User search (same signature and columns, so create-or-replace is allowed)
-- ---------------------------------------------------------------------------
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
  -- p_group_id = null is used by the Create Group flow (group not created yet).
  -- Inviting stays organizer-only (anotara_send_group_invitation).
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
    and u.email_confirmed_at is not null                 -- verified accounts only
    and u.deleted_at is null
    and (u.banned_until is null or u.banned_until < now())
    and (
      strpos(lower(coalesce(p.username, '')), q) > 0
      or strpos(lower(coalesce(p.first_name, '')), q) > 0
      or strpos(lower(coalesce(p.last_name, '')), q) > 0
      or strpos(lower(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, ''))), q) > 0
      or lower(u.email) = q                              -- full email address
      or (position('@' in q) = 0
          and strpos(split_part(lower(u.email), '@', 1), q) > 0)   -- part before the @
    )
    and (
      p_group_id is null
      or not exists (
        select 1 from public.group_members gm
        where gm.group_id = p_group_id and gm.user_id = p.id and gm.status = 'active'
      )
    )
  order by
    case
      when lower(coalesce(p.username, '')) = q or lower(u.email) = q then 0
      when starts_with(lower(coalesce(p.username, '')), q)
        or starts_with(lower(coalesce(p.first_name, '')), q)
        or starts_with(lower(coalesce(p.last_name, '')), q) then 1
      else 2
    end,
    p.username nulls last
  limit 20;
end;
$fn$;

revoke all on function public.anotara_find_invitable_user(uuid, text)
  from public, anon, authenticated;
grant execute on function public.anotara_find_invitable_user(uuid, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Notify the inviter when an invitation is accepted or declined
-- ---------------------------------------------------------------------------
create or replace function public.anotara_notify_invitation_response()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_name text;
  v_group text;
begin
  select coalesce(
           nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), ''),
           p.username,
           'Someone')
    into v_name
  from public.profiles p
  where p.id = new.invitee_user_id;

  select g.name into v_group from public.groups g where g.id = new.group_id;

  insert into public.notifications (user_id, group_id, type, title, body, data)
  values (
    new.inviter_id,
    new.group_id,
    'group_invitation_response',
    case new.status when 'accepted' then 'Invitation accepted' else 'Invitation declined' end,
    coalesce(v_name, 'Someone') || ' '
      || case new.status when 'accepted' then 'accepted' else 'declined' end
      || ' your invitation to join ' || coalesce(v_group, 'your group') || '.',
    jsonb_build_object(
      'invitation_id', new.id,
      'status', new.status,
      'invitee_user_id', new.invitee_user_id
    )
  );
  return new;
end;
$fn$;

revoke all on function public.anotara_notify_invitation_response()
  from public, anon, authenticated;

drop trigger if exists anotara_group_invitation_response_notification
  on public.group_invitations;
create trigger anotara_group_invitation_response_notification
  after update of status on public.group_invitations
  for each row
  when (old.status = 'pending' and new.status in ('accepted', 'declined'))
  execute function public.anotara_notify_invitation_response();

do $verify$
begin
  if not exists (select 1 from pg_trigger
                 where tgname = 'anotara_group_invitation_response_notification'
                   and not tgisinternal) then
    raise exception 'STOP: trigger was not created';
  end if;
end;
$verify$;

commit;
notify pgrst, 'reload schema';