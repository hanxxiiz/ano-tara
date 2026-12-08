-- 20261204161000_group_code_5_chars.sql
-- Makes group invite codes 5 characters (matches the app's 5-box code UI).
--
-- Run ONCE, AFTER 20261203120000_anotara_groups_invites.sql, in the Supabase
-- SQL Editor. Paste the whole file. Do NOT run V1 or V2 again.
--
-- New format : 5 characters from ABCDEFGHJKLMNPQRSTUVWXYZ23456789
--              (no 0/O/1/I so codes are easy to read aloud). 32^5 = ~33.5 million.
-- Old codes  : existing 12-character codes stay valid in the database until the
--              organizer taps "Generate New Code" (the app UI can only type 5).
-- Unchanged  : 7-day expiry, one code per group, 5 attempts per 15 minutes,
--              anotara_redeem_group_code (it already accepts any code text).
--
-- Trade-off: 5 characters is far easier to guess than 12. The per-account
-- attempt limit and the 7-day expiry are the only protection. Fine for a small
-- app; add IP/device rate limiting before a wide public launch.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $guard$
declare
  v_def text;
begin
  if to_regprocedure('public.anotara_rotate_group_invite_code(uuid)') is null then
    raise exception 'STOP: anotara_rotate_group_invite_code not found. Wrong project?';
  end if;
  select pg_get_functiondef('public.anotara_rotate_group_invite_code(uuid)'::regprocedure)
    into v_def;
  if v_def like '%gen_random_bytes%' then
    raise exception 'STOP: already applied (the function already uses 5-character codes).';
  end if;
  if v_def not like '%gen_random_uuid%' or v_def not like '%12)%' then
    raise exception 'STOP: the rotate function was changed after V2. Send its definition before running this.';
  end if;
  if not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'extensions' and p.proname = 'gen_random_bytes') then
    raise exception 'STOP: pgcrypto (extensions.gen_random_bytes) not found.';
  end if;
end;
$guard$;

-- Replace the "exactly 12 hex characters" rule with "new 5-char format OR old 12-hex".
do $constraint$
declare
  c record;
begin
  for c in
    select conname from pg_constraint
    where conrelid = 'public.group_invite_codes'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) like '%{12}%'
  loop
    execute format('alter table public.group_invite_codes drop constraint %I', c.conname);
  end loop;
end;
$constraint$;

alter table public.group_invite_codes
  add constraint group_invite_codes_code_format_check
  check (code ~ '^[A-HJ-NP-Z2-9]{5}$' or code ~ '^[A-F0-9]{12}$');

-- Same function as V2, except the code generation.
create or replace function public.anotara_rotate_group_invite_code(p_group_id uuid)
returns table(invite_code text, expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := (select auth.uid());
  v_new_code text;
  v_old_code text;
  v_expires timestamptz := now() + interval '7 days';
  v_attempt integer;
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_bytes bytea;
  v_i integer;
begin
  if v_actor is null then
    raise exception 'You must sign in to issue an invitation code'
      using errcode = '28000';
  end if;

  -- Lock the owning group to serialize code rotation for that group.
  perform 1
  from public.groups as g
  join public.group_members as gm on gm.group_id = g.id
  where g.id = p_group_id
    and g.archived_at is null
    and gm.user_id = v_actor
    and gm.role = 'organizer'
    and gm.status = 'active'
  for update of g;

  if not found then
    raise exception 'Only an active group organizer can generate an invitation code'
      using errcode = '42501';
  end if;

  select gc.code into v_old_code
  from public.group_invite_codes as gc
  where gc.group_id = p_group_id;

  -- 5 characters from a 32-letter alphabet. 256 is divisible by 32, so
  -- "byte % 32" has no bias. A collision with another group's code retries.
  for v_attempt in 1..20 loop
    v_bytes := extensions.gen_random_bytes(5);
    v_new_code := '';
    for v_i in 0..4 loop
      v_new_code := v_new_code || substr(v_alphabet, (get_byte(v_bytes, v_i) % 32) + 1, 1);
    end loop;
    if v_new_code = v_old_code then
      continue;
    end if;

    begin
      insert into public.group_invite_codes
        (group_id, code, created_by, created_at, expires_at)
      values
        (p_group_id, v_new_code, v_actor, now(), v_expires)
      on conflict (group_id) do update set
        code = excluded.code,
        created_by = excluded.created_by,
        created_at = excluded.created_at,
        expires_at = excluded.expires_at;

      invite_code := v_new_code;
      expires_at := v_expires;
      return next;
      return;
    exception when unique_violation then
      null;
    end;
  end loop;

  raise exception 'Could not generate a unique invitation code; retry';
end;
$function$;

revoke all on function public.anotara_rotate_group_invite_code(uuid)
  from public, anon, authenticated;
grant execute on function public.anotara_rotate_group_invite_code(uuid)
  to authenticated;

do $verify$
begin
  if pg_get_functiondef('public.anotara_rotate_group_invite_code(uuid)'::regprocedure)
       not like '%gen_random_bytes%' then
    raise exception 'STOP: rotate function was not updated';
  end if;
end;
$verify$;

commit;
notify pgrst, 'reload schema';