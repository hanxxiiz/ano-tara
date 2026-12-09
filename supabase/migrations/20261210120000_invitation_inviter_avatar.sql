-- Include the inviter's profile photo in the existing invitee-only result.
drop function public.anotara_my_pending_invitations();

create function public.anotara_my_pending_invitations()
returns table (
  invitation_id uuid, group_id uuid, group_name text, group_avatar_url text,
  inviter_name text, inviter_username text, expires_at timestamptz,
  created_at timestamptz, member_count integer, inviter_avatar_url text
)
language sql stable security definer set search_path = ''
as $fn$
  select gi.id, gi.group_id, g.name, g.avatar_url,
         nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), ''),
         p.username, gi.expires_at, gi.created_at,
         (select count(*)::integer from public.group_members gm
          where gm.group_id = g.id and gm.status = 'active'),
         p.avatar_url
  from public.group_invitations gi
  join public.groups g on g.id = gi.group_id and g.archived_at is null
  left join public.profiles p on p.id = gi.inviter_id
  where gi.invitee_user_id = (select auth.uid())
    and gi.status = 'pending'
    and gi.expires_at > now()
  order by gi.created_at desc;
$fn$;

revoke all on function public.anotara_my_pending_invitations() from public, anon, authenticated;
grant execute on function public.anotara_my_pending_invitations() to authenticated;
