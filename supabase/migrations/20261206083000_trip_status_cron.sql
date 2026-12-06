-- =============================================================================
-- ANO TARA: schedule the automatic trip status sync
-- File: supabase/migrations/20261206083000_trip_status_cron.sql
-- Step 1: Supabase Dashboard > Database > Extensions > enable "pg_cron".
-- Step 2: run this file ONCE (after 20261206080000_trips_invitations.sql).
-- To check it ran:  select * from cron.job_run_details order by start_time desc limit 5;
-- To stop it:       select cron.unschedule('anotara-sync-trip-statuses');
-- =============================================================================
begin;

do $guard$
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    raise exception 'STOP: enable the pg_cron extension first (Database > Extensions)';
  end if;
  if to_regprocedure('public.anotara_sync_trip_statuses(uuid)') is null then
    raise exception 'STOP: run the trips migration first';
  end if;
end;
$guard$;

-- Scheduling a job with an existing name replaces it, so this is safe to repeat.
select cron.schedule(
  'anotara-sync-trip-statuses',
  '*/5 * * * *',
  $job$select public.anotara_sync_trip_statuses();$job$
);

commit;