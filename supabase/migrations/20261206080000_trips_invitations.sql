    -- 20261206080000_anotara_trips_invitations.sql
    -- Trips + Trip Invitations backend. Run ONCE in the Supabase SQL Editor, then commit.
    -- Never rerun V1/V2. Fix mistakes with a NEW migration.
    --
    --  * A trip invitation IS the trip_members row with response = 'pending'.
    --    Accept = 'going', decline = 'not_going' (still an active member).
    --  * "Organizer" = active organizer of the trip's group.
    --  * All writes go through SECURITY DEFINER RPCs; no new direct table grants.
    --  * Status upcoming -> ongoing -> completed follows the trip's own calendar days
    --    (in trips.timezone_name). Applied by pg_cron (if available) AND on demand.
    
    begin;
    set local lock_timeout = '5s';
    set local statement_timeout = '60s';
    
    -- ---------------------------------------------------------------------------
    -- 0. Guard: stop if prerequisites are missing or this was already applied.
    -- ---------------------------------------------------------------------------
    do $guard$
    declare
    v_missing text;
    v_def text;
    begin
    if to_regprocedure('public.anotara_add_trip_participant(uuid,uuid)') is null
        or to_regprocedure('public.anotara_set_trip_rsvp(uuid,text)') is null
        or to_regprocedure('public.anotara_change_trip_status(uuid,text,text)') is null
        or to_regprocedure('public.anotara_remove_trip_participant(uuid,uuid)') is null
        or to_regprocedure('public.anotara_p3_manage_trip(uuid)') is null
        or to_regprocedure('public.anotara_p3_active_trip_member(uuid)') is null then
        raise exception 'STOP: V2 trip functions are missing. Apply the V2 migration first.';
    end if;
    
    if to_regprocedure('public.anotara_my_trips(uuid,uuid,text[],text,text,text,integer,integer)') is not null then
        raise exception 'STOP: this migration was already applied.';
    end if;
    
    select string_agg(c.t || '.' || c.col, ', ') into v_missing
    from (values
        ('trips','id'),('trips','group_id'),('trips','created_by'),('trips','name'),
        ('trips','description'),('trips','status'),('trips','starts_at'),('trips','ends_at'),
        ('trips','timezone_name'),('trips','destination_name'),('trips','destination_latitude'),
        ('trips','destination_longitude'),('trips','meeting_location_name'),
        ('trips','meeting_location_address'),('trips','meeting_latitude'),
        ('trips','meeting_longitude'),('trips','budget_per_person'),('trips','cancelled_at'),
        ('trips','cancellation_reason'),('trips','completed_at'),('trips','created_at'),
        ('trips','updated_at'),
        ('trip_members','trip_id'),('trip_members','user_id'),('trip_members','response'),
        ('trip_members','added_by'),('trip_members','membership_status'),
        ('trip_members','responded_at'),('trip_members','updated_at'),
        ('notifications','user_id'),('notifications','group_id'),('notifications','trip_id'),
        ('notifications','type'),('notifications','title'),('notifications','body'),
        ('notifications','data'),
        ('groups','id'),('groups','name'),('groups','avatar_url'),('groups','archived_at'),
        ('profiles','id'),('profiles','username'),('profiles','first_name'),
        ('profiles','last_name'),('profiles','avatar_url'),
        ('location_shares','trip_id'),('location_shares','user_id'),
        ('location_shares','is_active'),('location_shares','expires_at'),
        ('location_shares','updated_at'),
        ('trip_location_permissions','trip_id'),('trip_location_permissions','user_id'),
        ('trip_location_permissions','enabled'),('trip_location_permissions','updated_at')
    ) as c(t, col)
    where not exists (
        select 1 from information_schema.columns ic
        where ic.table_schema = 'public' and ic.table_name = c.t and ic.column_name = c.col
    );
    if v_missing is not null then
        raise exception 'STOP: expected columns are missing: %', v_missing;
    end if;
    
    -- The response trigger writes notifications.type = 'trip_invitation_response'.
    -- If a CHECK constraint restricts that column, it must allow the new value.
    select pg_get_constraintdef(c.oid) into v_def
    from pg_constraint c
    where c.conrelid = 'public.notifications'::regclass
        and c.contype = 'c'
        and pg_get_constraintdef(c.oid) ilike '%type%'
    limit 1;
    if v_def is not null and v_def not like '%trip_invitation_response%' then
        raise exception 'STOP: notifications.type has a CHECK constraint that does not allow trip_invitation_response: %. Extend it in a separate migration first.', v_def;
    end if;
    end;
    $guard$;
    
    -- ---------------------------------------------------------------------------
    -- 1. Helpers
    -- ---------------------------------------------------------------------------
    
    -- Active organizer of the trip's group, for ANY trip status (delete needs this).
    create or replace function public.anotara_trip_is_organizer(p_trip_id uuid)
    returns boolean
    language sql stable security definer set search_path = ''
    as $fn$
    select (select auth.uid()) is not null and exists (
        select 1
        from public.trips t
        join public.groups g on g.id = t.group_id
        join public.group_members gm on gm.group_id = t.group_id
        where t.id = p_trip_id
        and g.archived_at is null
        and gm.user_id = (select auth.uid())
        and gm.status = 'active'
        and gm.role = 'organizer'
    );
    $fn$;
    
    -- Shared field validation for create/update. Raises a user-readable error.
    create or replace function public.anotara_check_trip_fields(
    p_name text, p_description text,
    p_starts_at timestamptz, p_ends_at timestamptz,
    p_dest_lat double precision, p_dest_lng double precision,
    p_meet_lat double precision, p_meet_lng double precision,
    p_budget numeric, p_timezone text)
    returns void
    language plpgsql set search_path = ''
    as $fn$
    begin
    if p_name is null or length(btrim(p_name)) not between 1 and 120 then
        raise exception 'Trip name must be 1 to 120 characters' using errcode = '22023';
    end if;
    if p_description is not null and length(p_description) > 2000 then
        raise exception 'Trip description is too long (2000 characters max)' using errcode = '22023';
    end if;
    if p_starts_at is null or p_ends_at is null then
        raise exception 'Start and end dates are required' using errcode = '22023';
    end if;
    if p_ends_at < p_starts_at then
        raise exception 'The end date cannot be before the start date' using errcode = '22023';
    end if;
    if (p_dest_lat is not null and p_dest_lat not between -90 and 90)
        or (p_meet_lat is not null and p_meet_lat not between -90 and 90)
        or (p_dest_lng is not null and p_dest_lng not between -180 and 180)
        or (p_meet_lng is not null and p_meet_lng not between -180 and 180) then
        raise exception 'Invalid map coordinates' using errcode = '22023';
    end if;
    if p_budget is not null and p_budget < 0 then
        raise exception 'Budget cannot be negative' using errcode = '22023';
    end if;
    if p_timezone is null
        or not exists (select 1 from pg_catalog.pg_timezone_names n where n.name = p_timezone) then
        raise exception 'Unknown time zone' using errcode = '22023';
    end if;
    end;
    $fn$;
    
    -- ---------------------------------------------------------------------------
    -- 2. Create / edit / delete trips (organizer only)
    -- ---------------------------------------------------------------------------
    
    create or replace function public.anotara_create_trip(
    p_group_id uuid, p_name text,
    p_description text default null,
    p_starts_at timestamptz default null,
    p_ends_at timestamptz default null,
    p_destination_name text default null,
    p_destination_latitude double precision default null,
    p_destination_longitude double precision default null,
    p_meeting_location_name text default null,
    p_meeting_location_address text default null,
    p_meeting_latitude double precision default null,
    p_meeting_longitude double precision default null,
    p_budget_per_person numeric default null,
    p_timezone_name text default 'Asia/Manila')
    returns uuid
    language plpgsql security definer set search_path = ''
    as $fn$
    declare
    v_uid uuid := (select auth.uid());
    v_id uuid;
    begin
    if v_uid is null then
        raise exception 'Sign in to create a trip' using errcode = '28000';
    end if;
    
    perform 1
    from public.groups g
    join public.group_members gm on gm.group_id = g.id
    where g.id = p_group_id and g.archived_at is null
        and gm.user_id = v_uid and gm.status = 'active' and gm.role = 'organizer'
    for update of g;
    if not found then
        raise exception 'Only an active group organizer can create a trip' using errcode = '42501';
    end if;
    
    perform public.anotara_check_trip_fields(
        p_name, p_description, p_starts_at, p_ends_at,
        p_destination_latitude, p_destination_longitude,
        p_meeting_latitude, p_meeting_longitude,
        p_budget_per_person, p_timezone_name);
    
    -- The existing trigger adds the creator as an active, 'going' participant
    -- and the quota trigger may refuse the insert on a Free plan.
    insert into public.trips
        (group_id, created_by, name, description, starts_at, ends_at,
        destination_name, destination_latitude, destination_longitude,
        meeting_location_name, meeting_location_address,
        meeting_latitude, meeting_longitude, budget_per_person, timezone_name)
    values
        (p_group_id, v_uid, btrim(p_name), nullif(btrim(coalesce(p_description, '')), ''),
        p_starts_at, p_ends_at,
        nullif(btrim(coalesce(p_destination_name, '')), ''),
        p_destination_latitude, p_destination_longitude,
        nullif(btrim(coalesce(p_meeting_location_name, '')), ''),
        nullif(btrim(coalesce(p_meeting_location_address, '')), ''),
        p_meeting_latitude, p_meeting_longitude, p_budget_per_person, p_timezone_name)
    returning id into v_id;
    
    return v_id;
    end;
    $fn$;
    
    -- Full replace of the editable fields (the app sends every field it shows).
    -- Time zone is kept unless p_timezone_name is given.
    create or replace function public.anotara_update_trip(
    p_trip_id uuid, p_name text,
    p_description text default null,
    p_starts_at timestamptz default null,
    p_ends_at timestamptz default null,
    p_destination_name text default null,
    p_destination_latitude double precision default null,
    p_destination_longitude double precision default null,
    p_meeting_location_name text default null,
    p_meeting_location_address text default null,
    p_meeting_latitude double precision default null,
    p_meeting_longitude double precision default null,
    p_budget_per_person numeric default null,
    p_timezone_name text default null)
    returns boolean
    language plpgsql security definer set search_path = ''
    as $fn$
    declare
    v_tz text;
    begin
    select t.timezone_name into v_tz from public.trips t where t.id = p_trip_id for update;
    if not found then
        raise exception 'Trip not found' using errcode = '22023';
    end if;
    if not public.anotara_p3_manage_trip(p_trip_id) then
        raise exception 'Only an active organizer can edit an upcoming or ongoing trip'
        using errcode = '42501';
    end if;
    
    v_tz := coalesce(p_timezone_name, v_tz);
    perform public.anotara_check_trip_fields(
        p_name, p_description, p_starts_at, p_ends_at,
        p_destination_latitude, p_destination_longitude,
        p_meeting_latitude, p_meeting_longitude,
        p_budget_per_person, v_tz);
    
    update public.trips set
        name = btrim(p_name),
        description = nullif(btrim(coalesce(p_description, '')), ''),
        starts_at = p_starts_at,
        ends_at = p_ends_at,
        destination_name = nullif(btrim(coalesce(p_destination_name, '')), ''),
        destination_latitude = p_destination_latitude,
        destination_longitude = p_destination_longitude,
        meeting_location_name = nullif(btrim(coalesce(p_meeting_location_name, '')), ''),
        meeting_location_address = nullif(btrim(coalesce(p_meeting_location_address, '')), ''),
        meeting_latitude = p_meeting_latitude,
        meeting_longitude = p_meeting_longitude,
        budget_per_person = p_budget_per_person,
        timezone_name = v_tz,
        updated_at = now()
    where id = p_trip_id;
    return true;
    end;
    $fn$;
    
    -- Delete: upcoming or cancelled trips with NO expenses. Cancel (not delete) is
    -- how a trip is closed while keeping its history.
    create or replace function public.anotara_delete_trip(p_trip_id uuid)
    returns boolean
    language plpgsql security definer set search_path = ''
    as $fn$
    declare
    v_status text;
    begin
    if (select auth.uid()) is null then
        raise exception 'Sign in to delete a trip' using errcode = '28000';
    end if;
    if not public.anotara_trip_is_organizer(p_trip_id) then
        raise exception 'Only an active organizer can delete a trip' using errcode = '42501';
    end if;
    
    select t.status into v_status from public.trips t where t.id = p_trip_id for update;
    if not found then
        raise exception 'Trip not found' using errcode = '22023';
    end if;
    if v_status in ('ongoing', 'completed') then
        raise exception 'Only upcoming or cancelled trips can be deleted. Cancel an ongoing trip instead; completed trips keep their history.'
        using errcode = '42501';
    end if;
    if exists (select 1 from public.expenses e where e.trip_id = p_trip_id) then
        raise exception 'This trip has expenses and cannot be deleted. Cancel it instead to keep its history.'
        using errcode = '42501';
    end if;
    
    -- Only non-cascading FK pointing at trips/trip_members (from your check output).
    delete from public.trip_location_permissions where trip_id = p_trip_id;
    delete from public.trips where id = p_trip_id;
    return true;
    end;
    $fn$;
    
    -- ---------------------------------------------------------------------------
    -- 3. Reading trips (filter + sort happen here)
    -- ---------------------------------------------------------------------------
    
    -- p_sort: start_asc | start_desc | created_desc | name_asc | status
    -- p_role: null | organizer | participant
    -- Returns one jsonb object per trip. Pass p_trip_id to load a single trip.
    create or replace function public.anotara_my_trips(
    p_group_id uuid default null, p_trip_id uuid default null,
    p_statuses text[] default null, p_search text default null,
    p_role text default null, p_sort text default 'start_asc',
    p_limit integer default 100, p_offset integer default 0)
    returns setof jsonb
    language plpgsql stable security definer set search_path = ''
    as $fn$
    declare
    v_uid uuid := (select auth.uid());
    v_search text := nullif(btrim(coalesce(p_search, '')), '');
    begin
    if v_uid is null then
        raise exception 'Sign in to view trips' using errcode = '28000';
    end if;
    if p_sort is null or p_sort not in ('start_asc','start_desc','created_desc','name_asc','status') then
        raise exception 'Unknown sort option' using errcode = '22023';
    end if;
    if p_role is not null and p_role not in ('organizer', 'participant') then
        raise exception 'Unknown role filter' using errcode = '22023';
    end if;
    if v_search is not null then
        v_search := '%' || replace(replace(replace(v_search, '\', '\\'), '%', '\%'), '_', '\_') || '%';
    end if;
    
    return query
    with visible as (
        select t.id, t.group_id, g.name as group_name, g.avatar_url as group_avatar_url,
            t.name, t.description, t.status, t.starts_at, t.ends_at, t.timezone_name,
            t.destination_name, t.destination_latitude, t.destination_longitude,
            t.meeting_location_name, t.meeting_location_address,
            t.meeting_latitude, t.meeting_longitude, t.budget_per_person,
            t.cancelled_at, t.cancellation_reason, t.completed_at,
            t.created_by, t.created_at,
            (gm.role = 'organizer') as is_organizer,
            me.response as my_response,
            c.going, c.pending, c.not_going, c.total
        from public.trips t
        join public.groups g on g.id = t.group_id and g.archived_at is null
        join public.group_members gm
        on gm.group_id = t.group_id and gm.user_id = v_uid and gm.status = 'active'
        left join public.trip_members me
        on me.trip_id = t.id and me.user_id = v_uid and me.membership_status = 'active'
        left join lateral (
        select count(*) filter (where tm.response = 'going') as going,
                count(*) filter (where tm.response = 'pending') as pending,
                count(*) filter (where tm.response = 'not_going') as not_going,
                count(*) as total
        from public.trip_members tm
        join public.group_members tg
            on tg.group_id = t.group_id and tg.user_id = tm.user_id and tg.status = 'active'
        where tm.trip_id = t.id and tm.membership_status = 'active'
        ) c on true
        where (me.user_id is not null or gm.role = 'organizer')
        and (p_group_id is null or t.group_id = p_group_id)
        and (p_trip_id is null or t.id = p_trip_id)
        and (p_statuses is null or t.status = any(p_statuses))
        and (v_search is null
            or t.name ilike v_search escape '\'
            or coalesce(t.destination_name, '') ilike v_search escape '\')
        and (p_role is null or (p_role = 'organizer') = (gm.role = 'organizer'))
    )
    select jsonb_build_object(
        'id', v.id, 'group_id', v.group_id, 'group_name', v.group_name,
        'group_avatar_url', v.group_avatar_url,
        'name', v.name, 'description', v.description, 'status', v.status,
        'starts_at', v.starts_at, 'ends_at', v.ends_at, 'timezone_name', v.timezone_name,
        'destination_name', v.destination_name,
        'destination_latitude', v.destination_latitude,
        'destination_longitude', v.destination_longitude,
        'meeting_location_name', v.meeting_location_name,
        'meeting_location_address', v.meeting_location_address,
        'meeting_latitude', v.meeting_latitude, 'meeting_longitude', v.meeting_longitude,
        'budget_per_person', v.budget_per_person,
        'cancelled_at', v.cancelled_at, 'cancellation_reason', v.cancellation_reason,
        'completed_at', v.completed_at,
        'created_by', v.created_by, 'created_at', v.created_at,
        'is_organizer', v.is_organizer, 'my_response', v.my_response,
        'going_count', coalesce(v.going, 0), 'pending_count', coalesce(v.pending, 0),
        'not_going_count', coalesce(v.not_going, 0), 'participant_count', coalesce(v.total, 0))
    from visible v
    order by
        case when p_sort = 'status' then
        case v.status when 'ongoing' then 0 when 'upcoming' then 1 when 'completed' then 2 else 3 end
        end asc,
        case when p_sort in ('start_asc', 'status') then v.starts_at end asc nulls last,
        case when p_sort = 'start_desc' then v.starts_at end desc nulls last,
        case when p_sort = 'created_desc' then v.created_at end desc,
        case when p_sort = 'name_asc' then lower(v.name) end asc,
        v.created_at desc, v.id
    limit greatest(least(coalesce(p_limit, 100), 500), 1)
    offset greatest(coalesce(p_offset, 0), 0);
    end;
    $fn$;
    
    -- Active participants of a trip (visible to active participants and organizers).
    create or replace function public.anotara_get_trip_participants(p_trip_id uuid)
    returns setof jsonb
    language plpgsql stable security definer set search_path = ''
    as $fn$
    begin
    if (select auth.uid()) is null then
        raise exception 'Sign in to view participants' using errcode = '28000';
    end if;
    if not (public.anotara_p3_active_trip_member(p_trip_id)
            or public.anotara_trip_is_organizer(p_trip_id)) then
        raise exception 'Trip not found' using errcode = '42501';
    end if;
    
    return query
    select jsonb_build_object(
        'user_id', tm.user_id, 'username', p.username,
        'first_name', p.first_name, 'last_name', p.last_name, 'avatar_url', p.avatar_url,
        'response', tm.response, 'responded_at', tm.responded_at, 'added_by', tm.added_by,
        'is_trip_creator', (tm.user_id = t.created_by),
        'is_organizer', (gm.role = 'organizer'))
    from public.trip_members tm
    join public.trips t on t.id = tm.trip_id
    join public.group_members gm
        on gm.group_id = t.group_id and gm.user_id = tm.user_id and gm.status = 'active'
    left join public.profiles p on p.id = tm.user_id
    where tm.trip_id = p_trip_id and tm.membership_status = 'active'
    order by (gm.role = 'organizer') desc,
            case tm.response when 'going' then 0 when 'pending' then 1 else 2 end,
            lower(coalesce(p.first_name, p.username, '')), tm.user_id;
    end;
    $fn$;
    
    -- ---------------------------------------------------------------------------
    -- 4. Invite participants (organizer) + candidate list
    -- ---------------------------------------------------------------------------
    
    -- Active group members with NO trip_members row yet. People who left or were
    -- removed from the trip are not listed (V2 requires a separate review workflow).
    create or replace function public.anotara_trip_invitable_members(p_trip_id uuid)
    returns setof jsonb
    language plpgsql stable security definer set search_path = ''
    as $fn$
    begin
    if not public.anotara_p3_manage_trip(p_trip_id) then
        raise exception 'Only an active organizer can invite people to an upcoming or ongoing trip'
        using errcode = '42501';
    end if;
    
    return query
    select jsonb_build_object(
        'user_id', gm.user_id, 'username', p.username,
        'first_name', p.first_name, 'last_name', p.last_name, 'avatar_url', p.avatar_url)
    from public.trips t
    join public.group_members gm on gm.group_id = t.group_id and gm.status = 'active'
    left join public.profiles p on p.id = gm.user_id
    where t.id = p_trip_id
        and gm.user_id <> (select auth.uid())
        and not exists (
        select 1 from public.trip_members tm
        where tm.trip_id = t.id and tm.user_id = gm.user_id)
    order by lower(coalesce(p.first_name, p.username, '')), gm.user_id;
    end;
    $fn$;
    
    -- Invites up to 50 people. One failure does not block the others.
    -- result: added | already_member | membership_review_required | error
    create or replace function public.anotara_invite_trip_participants(
    p_trip_id uuid, p_user_ids uuid[])
    returns jsonb
    language plpgsql security definer set search_path = ''
    as $fn$
    declare
    v_ids uuid[];
    v_user uuid;
    v_res text;
    v_msg text;
    v_out jsonb := '[]'::jsonb;
    begin
    if not public.anotara_p3_manage_trip(p_trip_id) then
        raise exception 'Only an active organizer can invite people to an upcoming or ongoing trip'
        using errcode = '42501';
    end if;
    if p_user_ids is null or cardinality(p_user_ids) not between 1 and 50 then
        raise exception 'Choose between 1 and 50 people to invite' using errcode = '22023';
    end if;
    
    select array_agg(distinct x) into v_ids from unnest(p_user_ids) as x where x is not null;
    
    foreach v_user in array v_ids loop
        v_msg := null;
        begin
        v_res := public.anotara_add_trip_participant(p_trip_id, v_user);
        exception when others then
        v_res := 'error';
        v_msg := sqlerrm;
        end;
        v_out := v_out || jsonb_build_array(jsonb_build_object(
        'user_id', v_user, 'result', v_res, 'message', v_msg));
    end loop;
    return v_out;
    end;
    $fn$;
    
    -- ---------------------------------------------------------------------------
    -- 5. Trip invitations (invitee side)
    -- ---------------------------------------------------------------------------
    
    create or replace function public.anotara_my_trip_invitations()
    returns setof jsonb
    language plpgsql stable security definer set search_path = ''
    as $fn$
    declare
    v_uid uuid := (select auth.uid());
    begin
    if v_uid is null then
        raise exception 'Sign in to view invitations' using errcode = '28000';
    end if;
    
    return query
    select jsonb_build_object(
        'invitation_id', t.id, 'trip_id', t.id, 'group_id', t.group_id,
        'group_name', g.name, 'trip_name', t.name, 'trip_status', t.status,
        'my_response', tm.response,
        'starts_at', t.starts_at, 'ends_at', t.ends_at,
        'destination_name', t.destination_name, 'budget_per_person', t.budget_per_person,
        'invited_at', tm.updated_at, 'responded_at', tm.responded_at,
        'inviter_user_id', tm.added_by, 'inviter_username', ip.username,
        'inviter_first_name', ip.first_name, 'inviter_last_name', ip.last_name,
        'inviter_avatar_url', ip.avatar_url,
        'organizer_user_id', t.created_by, 'organizer_username', op.username,
        'organizer_first_name', op.first_name, 'organizer_last_name', op.last_name,
        'going_count', (select count(*) from public.trip_members x
                        where x.trip_id = t.id and x.membership_status = 'active'
                        and x.response = 'going'))
    from public.trip_members tm
    join public.trips t on t.id = tm.trip_id
    join public.groups g on g.id = t.group_id and g.archived_at is null
    join public.group_members gm
        on gm.group_id = t.group_id and gm.user_id = tm.user_id and gm.status = 'active'
    left join public.profiles ip on ip.id = tm.added_by
    left join public.profiles op on op.id = t.created_by
    where tm.user_id = v_uid
        and tm.membership_status = 'active'
        and tm.user_id <> t.created_by
        and not (tm.response = 'pending' and t.status in ('completed', 'cancelled'))
    order by tm.updated_at desc
    limit 100;
    end;
    $fn$;
    
    -- Accept -> going, decline -> not_going. Returns accepted | declined | expired | cancelled.
    -- If the invitation was already answered, returns the existing answer (no error).
    create or replace function public.anotara_respond_trip_invitation(
    p_trip_id uuid, p_accept boolean)
    returns text
    language plpgsql security definer set search_path = ''
    as $fn$
    declare
    v_uid uuid := (select auth.uid());
    v_resp text;
    v_status text;
    begin
    if v_uid is null or p_accept is null then
        raise exception 'Sign in and choose Accept or Decline' using errcode = '22023';
    end if;
    
    select tm.response, t.status into v_resp, v_status
    from public.trip_members tm
    join public.trips t on t.id = tm.trip_id
    join public.group_members gm
        on gm.group_id = t.group_id and gm.user_id = tm.user_id and gm.status = 'active'
    where tm.trip_id = p_trip_id and tm.user_id = v_uid
        and tm.membership_status = 'active' and tm.user_id <> t.created_by
    for update of tm;
    if not found then
        raise exception 'Invitation not found' using errcode = '42501';
    end if;
    
    if v_status = 'cancelled' then return 'cancelled'; end if;
    if v_resp <> 'pending' then
        return case v_resp when 'going' then 'accepted' else 'declined' end;
    end if;
    if v_status = 'completed' then return 'expired'; end if;
    
    perform public.anotara_set_trip_rsvp(
        p_trip_id, case when p_accept then 'going' else 'not_going' end);
    return case when p_accept then 'accepted' else 'declined' end;
    end;
    $fn$;
    
    -- Tell the inviter when a pending invitation is answered.
    create or replace function public.anotara_notify_trip_invitation_response()
    returns trigger
    language plpgsql security definer set search_path = ''
    as $fn$
    declare
    v_trip public.trips%rowtype;
    v_recipient uuid;
    v_name text;
    v_accepted boolean;
    begin
    if old.response is distinct from 'pending' or new.response not in ('going', 'not_going') then
        return new;
    end if;
    select * into v_trip from public.trips where id = new.trip_id;
    v_recipient := coalesce(new.added_by, v_trip.created_by);
    if v_recipient is null or v_recipient = new.user_id then
        return new;
    end if;
    
    select coalesce(
            nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), ''),
            p.username)
        into v_name
    from public.profiles p where p.id = new.user_id;
    v_name := coalesce(v_name, 'A member');
    v_accepted := (new.response = 'going');
    
    insert into public.notifications (user_id, group_id, trip_id, type, title, body, data)
    values (
        v_recipient, v_trip.group_id, v_trip.id, 'trip_invitation_response',
        case when v_accepted then 'Trip invitation accepted' else 'Trip invitation declined' end,
        v_name || case when v_accepted then ' accepted' else ' declined' end
        || ' your invitation to ' || v_trip.name || '.',
        pg_catalog.jsonb_build_object(
        'trip_id', v_trip.id,
        'status', case when v_accepted then 'accepted' else 'declined' end,
        'invitee_user_id', new.user_id));
    return new;
    end;
    $fn$;
    
    drop trigger if exists anotara_trip_invitation_response_notification on public.trip_members;
    create trigger anotara_trip_invitation_response_notification
    after update of response on public.trip_members
    for each row
    when (old.response is distinct from new.response)
    execute function public.anotara_notify_trip_invitation_response();
    
    -- ---------------------------------------------------------------------------
    -- 6. Automatic status by date
    --    Whole calendar days in trips.timezone_name:
    --      upcoming -> ongoing   at 00:00 of the start day
    --      ongoing/upcoming -> completed at 00:00 of the day AFTER the end day
    --    Cancelled and already-completed trips are never touched.
    -- ---------------------------------------------------------------------------
    
    create or replace function public.anotara_apply_trip_status_rules(
    p_group_ids uuid[] default null)
    returns integer
    language plpgsql security definer set search_path = ''
    as $fn$
    declare
    v_done uuid[];
    v_started integer := 0;
    begin
    with due as (
        select t.id
        from public.trips t
        where t.status in ('upcoming', 'ongoing')
        and (p_group_ids is null or t.group_id = any(p_group_ids))
        and coalesce(t.ends_at, t.starts_at) is not null
        and now() >= ((date_trunc('day',
                coalesce(t.ends_at, t.starts_at) at time zone t.timezone_name)
                + interval '1 day') at time zone t.timezone_name)
        for update of t skip locked
    ), upd as (
        update public.trips t
        set status = 'completed', completed_at = now(), updated_at = now()
        from due where t.id = due.id
        returning t.id
    )
    select coalesce(array_agg(upd.id), '{}'::uuid[]) into v_done from upd;
    
    if cardinality(v_done) > 0 then
        update public.trip_location_permissions
        set enabled = false, updated_at = now()
        where trip_id = any(v_done);
        update public.location_shares
        set is_active = false, expires_at = now(), updated_at = now()
        where trip_id = any(v_done);
    end if;
    
    update public.trips t
        set status = 'ongoing', updated_at = now()
    where t.status = 'upcoming'
        and (p_group_ids is null or t.group_id = any(p_group_ids))
        and t.starts_at is not null
        and now() >= (date_trunc('day', t.starts_at at time zone t.timezone_name)
                    at time zone t.timezone_name);
    get diagnostics v_started = row_count;
    
    return cardinality(v_done) + v_started;
    end;
    $fn$;
    
    -- On-demand version for the app: only the caller's groups.
    create or replace function public.anotara_refresh_trip_statuses()
    returns integer
    language plpgsql security definer set search_path = ''
    as $fn$
    declare
    v_uid uuid := (select auth.uid());
    v_groups uuid[];
    begin
    if v_uid is null then
        return 0;
    end if;
    select coalesce(array_agg(gm.group_id), '{}'::uuid[]) into v_groups
    from public.group_members gm
    where gm.user_id = v_uid and gm.status = 'active';
    return public.anotara_apply_trip_status_rules(v_groups);
    end;
    $fn$;
    
    -- Scheduler: every 5 minutes if pg_cron can be enabled. If not, the app's
    -- on-demand refresh still keeps statuses correct whenever someone opens the app.
    do $cron$
    begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule(
        'anotara-trip-status-sync', '*/5 * * * *',
        'select public.anotara_apply_trip_status_rules()');
    else
        raise notice 'pg_cron is not available; enable it in Database > Extensions and schedule anotara_apply_trip_status_rules().';
    end if;
    exception when others then
    raise notice 'pg_cron job was not scheduled: %', sqlerrm;
    end;
    $cron$;
    
    -- ---------------------------------------------------------------------------
    -- 7. Permissions: signed-in users only, never anon
    -- ---------------------------------------------------------------------------
    revoke all on function public.anotara_trip_is_organizer(uuid) from public, anon, authenticated;
    grant execute on function public.anotara_trip_is_organizer(uuid) to authenticated;
    
    revoke all on function public.anotara_create_trip(uuid,text,text,timestamptz,timestamptz,text,double precision,double precision,text,text,double precision,double precision,numeric,text)
    from public, anon, authenticated;
    grant execute on function public.anotara_create_trip(uuid,text,text,timestamptz,timestamptz,text,double precision,double precision,text,text,double precision,double precision,numeric,text)
    to authenticated;
    
    revoke all on function public.anotara_update_trip(uuid,text,text,timestamptz,timestamptz,text,double precision,double precision,text,text,double precision,double precision,numeric,text)
    from public, anon, authenticated;
    grant execute on function public.anotara_update_trip(uuid,text,text,timestamptz,timestamptz,text,double precision,double precision,text,text,double precision,double precision,numeric,text)
    to authenticated;
    
    revoke all on function public.anotara_delete_trip(uuid) from public, anon, authenticated;
    grant execute on function public.anotara_delete_trip(uuid) to authenticated;
    
    revoke all on function public.anotara_my_trips(uuid,uuid,text[],text,text,text,integer,integer)
    from public, anon, authenticated;
    grant execute on function public.anotara_my_trips(uuid,uuid,text[],text,text,text,integer,integer)
    to authenticated;
    
    revoke all on function public.anotara_get_trip_participants(uuid) from public, anon, authenticated;
    grant execute on function public.anotara_get_trip_participants(uuid) to authenticated;
    
    revoke all on function public.anotara_trip_invitable_members(uuid) from public, anon, authenticated;
    grant execute on function public.anotara_trip_invitable_members(uuid) to authenticated;
    
    revoke all on function public.anotara_invite_trip_participants(uuid,uuid[]) from public, anon, authenticated;
    grant execute on function public.anotara_invite_trip_participants(uuid,uuid[]) to authenticated;
    
    revoke all on function public.anotara_my_trip_invitations() from public, anon, authenticated;
    grant execute on function public.anotara_my_trip_invitations() to authenticated;
    
    revoke all on function public.anotara_respond_trip_invitation(uuid,boolean) from public, anon, authenticated;
    grant execute on function public.anotara_respond_trip_invitation(uuid,boolean) to authenticated;
    
    revoke all on function public.anotara_refresh_trip_statuses() from public, anon, authenticated;
    grant execute on function public.anotara_refresh_trip_statuses() to authenticated;
    
    -- Internal only (no grant): validator, scheduler body, trigger function.
    revoke all on function public.anotara_check_trip_fields(text,text,timestamptz,timestamptz,double precision,double precision,double precision,double precision,numeric,text)
    from public, anon, authenticated;
    revoke all on function public.anotara_apply_trip_status_rules(uuid[]) from public, anon, authenticated;
    revoke all on function public.anotara_notify_trip_invitation_response() from public, anon, authenticated;
    
    -- ---------------------------------------------------------------------------
    -- 8. Postconditions
    -- ---------------------------------------------------------------------------
    do $verify$
    begin
    if to_regprocedure('public.anotara_create_trip(uuid,text,text,timestamptz,timestamptz,text,double precision,double precision,text,text,double precision,double precision,numeric,text)') is null
        or to_regprocedure('public.anotara_update_trip(uuid,text,text,timestamptz,timestamptz,text,double precision,double precision,text,text,double precision,double precision,numeric,text)') is null
        or to_regprocedure('public.anotara_delete_trip(uuid)') is null
        or to_regprocedure('public.anotara_my_trips(uuid,uuid,text[],text,text,text,integer,integer)') is null
        or to_regprocedure('public.anotara_get_trip_participants(uuid)') is null
        or to_regprocedure('public.anotara_trip_invitable_members(uuid)') is null
        or to_regprocedure('public.anotara_invite_trip_participants(uuid,uuid[])') is null
        or to_regprocedure('public.anotara_my_trip_invitations()') is null
        or to_regprocedure('public.anotara_respond_trip_invitation(uuid,boolean)') is null
        or to_regprocedure('public.anotara_apply_trip_status_rules(uuid[])') is null
        or to_regprocedure('public.anotara_refresh_trip_statuses()') is null
        or not exists (select 1 from pg_trigger
                        where tgname = 'anotara_trip_invitation_response_notification'
                        and not tgisinternal) then
        raise exception 'STOP: trips migration incomplete';
    end if;
    end;
    $verify$;
    
    commit;
    notify pgrst, 'reload schema';
    