begin;

create or replace function public.anotara_profile_stats()
returns table (trips bigint, groups bigint, active_trips bigint)
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'Sign-in required' using errcode = '28000';
  end if;

  return query
  select
    (select count(distinct tm.trip_id)
       from public.trip_members tm
      where tm.user_id = v_uid
        and tm.membership_status = 'active'),
    (select count(distinct gm.group_id)
       from public.group_members gm
      where gm.user_id = v_uid
        and gm.status = 'active'),
    (select count(distinct tm.trip_id)
       from public.trip_members tm
       join public.trips t on t.id = tm.trip_id
      where tm.user_id = v_uid
        and tm.membership_status = 'active'
        and t.status = 'ongoing');
end;
$function$;

revoke all on function public.anotara_profile_stats()
  from public, anon, authenticated;
grant execute on function public.anotara_profile_stats() to authenticated;

commit;
notify pgrst, 'reload schema';