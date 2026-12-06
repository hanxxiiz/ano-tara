// Runs the actual migration and existing location RPCs in isolated PostgreSQL.
// Install the repository development dependencies, then npm run test:live-location.
import { before, after, beforeEach, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
const { PGlite } = await import(process.env.PGLITE_MODULE ?? '@electric-sql/pglite');
const db = new PGlite();
const root = new URL('../', import.meta.url);
const trip = '00000000-0000-0000-0000-000000000001';
const group = '00000000-0000-0000-0000-000000000002';
const organizer = '00000000-0000-0000-0000-000000000003';
const member = '00000000-0000-0000-0000-000000000004';
const outsider = '00000000-0000-0000-0000-000000000005';
const meeting = '00000000-0000-0000-0000-000000000006';
const activity = '00000000-0000-0000-0000-000000000007';
const sql = (text, args = []) => db.query(text, args);
const call = async (name, args = [trip]) => (await sql(`SELECT public.${name}(${args.map((_, i) => `$${i + 1}`).join(',')}) AS value`, args)).rows[0].value;
const asUser = async (uid = organizer) => {
  await db.exec('RESET ROLE');
  await sql("SELECT set_config('request.jwt.claim.sub', $1, false)", [uid]);
  await db.exec('SET ROLE authenticated');
};
const admin = async (text) => { await db.exec('RESET ROLE'); await db.exec(text); await asUser(); };
const snapshot = () => call('anotara_get_trip_live_map');

before(async () => {
  const baseline = await readFile(new URL('documentation/anotara_v1_actual_pre_v2_schema.sql', root), 'utf8');
  const v2 = await readFile(new URL('migrations/20261123000000_anotara_v2_production.sql', root), 'utf8');
  await db.exec(`CREATE ROLE anon; CREATE ROLE authenticated;
    CREATE SCHEMA auth; CREATE TABLE auth.users(id uuid PRIMARY KEY);
    CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
      $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    GRANT USAGE ON SCHEMA auth TO authenticated;
    GRANT EXECUTE ON FUNCTION auth.uid() TO authenticated;`);
  // Use the relevant real baseline tables rather than a reimplementation of
  // the new snapshot logic. Unrelated billing/auth extension setup is omitted.
  for (const name of ['groups', 'group_members', 'trips', 'trip_members', 'itinerary_items', 'meeting_points', 'location_shares']) {
    const ddl = baseline.match(new RegExp(`CREATE TABLE IF NOT EXISTS "public"\\."${name}" \\([\\s\\S]*?\\n\\);`))?.[0];
    assert.ok(ddl, `Missing source table ${name}`);
    await db.exec(ddl);
    await db.exec(`ALTER TABLE public.${name} ADD PRIMARY KEY (${['group_members', 'trip_members'].includes(name) ? name === 'group_members' ? 'group_id,user_id' : 'trip_id,user_id' : 'id'})`);
  }
  await db.exec(`ALTER TABLE public.trips DROP CONSTRAINT trips_status_check;
    ALTER TABLE public.trips ADD COLUMN timezone_name text NOT NULL DEFAULT 'Asia/Manila';
    ALTER TABLE public.trip_members ADD COLUMN membership_status text NOT NULL DEFAULT 'active';
    CREATE UNIQUE INDEX one_location ON public.location_shares(trip_id,user_id);`);
  await db.exec(v2.match(/CREATE TABLE IF NOT EXISTS public\.trip_location_permissions \([\s\S]*?\n\);/)[0]);
  for (const name of ['anotara_p3_manage_trip', 'anotara_p3_active_trip_member',
    'anotara_p3_can_read_location', 'anotara_set_location_consent', 'anotara_publish_live_location']) {
    const ddl = v2.match(new RegExp(`CREATE OR REPLACE FUNCTION public\\.${name}\\([\\s\\S]*?\\$fn\\$;`))?.[0];
    assert.ok(ddl, `Missing source function ${name}`);
    await db.exec(ddl);
  }
  await db.exec('ALTER TABLE public.location_shares ENABLE ROW LEVEL SECURITY');
  await db.exec(v2.match(/CREATE POLICY anotara_p3_live_location_read ON public\.location_shares[\s\S]*?;/)[0]);
  await db.exec('GRANT SELECT ON public.location_shares TO authenticated');
  await db.exec(await readFile(new URL('migrations/20261205000000_live_trip_map_api.sql', root), 'utf8'));
  await db.exec(await readFile(new URL('migrations/20261206000000_member_meeting_routes.sql', root), 'utf8'));
  await db.exec(await readFile(new URL('migrations/20261206020000_route_to_member.sql', root), 'utf8'));
  await db.exec(await readFile(new URL('migrations/20261206030000_current_place_directions.sql', root), 'utf8'));
});

beforeEach(async () => {
  await db.exec('RESET ROLE');
  await db.exec(`TRUNCATE public.trips, public.groups, public.group_members, public.trip_members,
    public.itinerary_items, public.meeting_points, public.location_shares, public.trip_location_permissions,
    auth.users CASCADE;
    INSERT INTO auth.users VALUES ('${organizer}'), ('${member}'), ('${outsider}');
    INSERT INTO public.groups(id,name,created_by) VALUES ('${group}','Trip group','${organizer}');
    INSERT INTO public.group_members(group_id,user_id,role) VALUES
      ('${group}','${organizer}','organizer'), ('${group}','${member}','member');
    INSERT INTO public.trips(id,group_id,created_by,name,status,starts_at,ends_at,
      meeting_location_name,meeting_latitude,meeting_longitude)
    VALUES ('${trip}','${group}','${organizer}','Cebu trip','ongoing',now()-interval '30 minutes',
      now()+interval '1 day','Santa Fe Pier',11.15,123.8);
    INSERT INTO public.trip_members(trip_id,user_id,response) VALUES
      ('${trip}','${organizer}','going'), ('${trip}','${member}','going');
    INSERT INTO public.itinerary_items(id,trip_id,created_by,title,starts_at,ends_at,latitude,longitude)
    VALUES ('${meeting}','${trip}','${organizer}','Meet Up !!!',now()-interval '30 minutes',now()+interval '30 minutes',11.15,123.8),
      ('${activity}','${trip}','${organizer}','Eat at Jollibee',now()+interval '30 minutes',now()+interval '90 minutes',11.2,123.9);`);
  await asUser();
  await call('anotara_configure_trip_live_map', [trip, meeting]);
});
after(async () => { await db.close(); });

test('meetup snapshot returns the current activity, future activity and geographic pins', async () => {
  const map = await snapshot();
  assert.equal(map.phase, 'meetup');
  assert.equal(map.current_activity.title, 'Meet Up !!!');
  assert.equal(map.next_activity.title, 'Eat at Jollibee');
  assert.equal(map.meeting_point.source, 'itinerary');
  assert.equal(map.routing_enabled, true);
  assert.equal(map.traffic_enabled, true);
  assert.equal(map.activity_pins.length, 2);
  assert.equal(map.activity_pins[0].is_current, true);
  assert.equal(map.timezone_name, 'Asia/Manila');
  assert.equal(map.sharing_enabled, false);
  assert.deepEqual(map.members, []);
});

test('schedule transition replaces meetup and removes routing/traffic without a write from the client', async () => {
  await call('anotara_set_location_consent', [trip, true]);
  await call('anotara_publish_live_location', [trip, 11, 123, 10]);
  await admin(`UPDATE public.itinerary_items SET starts_at=now()-interval '1 hour', ends_at=now()-interval '1 second' WHERE id='${meeting}';
    UPDATE public.itinerary_items SET starts_at=now()-interval '1 second', ends_at=now()+interval '1 hour' WHERE id='${activity}';`);
  const map = await snapshot();
  assert.equal(map.phase, 'itinerary');
  assert.equal(map.current_activity.title, 'Eat at Jollibee');
  assert.equal(map.routing_enabled, false);
  assert.equal(map.traffic_enabled, false);
  assert.equal(map.activity_pins.length, 2);
  assert.equal(map.activity_pins[1].is_current, true);
  assert.equal(map.members.length, 1, 'consented member pins continue after meetup');
});

test('activity selection and arrival revision are independent of the database display timezone', async () => {
  const original = await snapshot();
  await db.exec("SET TIME ZONE 'America/Los_Angeles'");
  try {
    const shifted = await snapshot();
    assert.equal(shifted.current_activity.id, original.current_activity.id);
    assert.equal(shifted.meeting_point.key, original.meeting_point.key);
    assert.equal(new Date(shifted.meeting_point.ends_at).getTime(), new Date(original.meeting_point.ends_at).getTime());
  } finally { await db.exec("SET TIME ZONE 'UTC'"); }
});

test('gaps return no current activity and unscheduled entries still have place pins', async () => {
  await admin(`UPDATE public.itinerary_items SET ends_at=now()-interval '1 second', starts_at=now()-interval '1 hour' WHERE id='${meeting}';
    UPDATE public.itinerary_items SET starts_at=NULL, ends_at=NULL WHERE id='${activity}';`);
  const map = await snapshot();
  assert.equal(map.current_activity, null);
  assert.equal(map.activity_pins.length, 2);
});

test('overlapping activities choose the latest start deterministically', async () => {
  await admin(`UPDATE public.itinerary_items SET starts_at=now()-interval '1 minute' WHERE id='${activity}';`);
  assert.equal((await snapshot()).current_activity.id, activity);
});

test('upcoming, completed, cancelled and overdue ongoing trips have no live route or member positions', async () => {
  for (const status of ['upcoming', 'completed', 'cancelled']) {
    await admin(`UPDATE public.trips SET status='${status}' WHERE id='${trip}'`);
    const map = await snapshot();
    assert.equal(map.routing_enabled, false);
    assert.deepEqual(map.members, []);
    assert.equal(map.current_activity, null);
  }
  await admin(`UPDATE public.trips SET status='ongoing', ends_at=now()-interval '1 second' WHERE id='${trip}'`);
  assert.equal((await snapshot()).phase, 'ended');
});

test('arrival requires accurate proximity and remains recorded when the user moves away', async () => {
  assert.equal((await call('anotara_check_meeting_arrival', [trip, 11.15, 123.8, null])).routing_enabled, true);
  assert.equal((await call('anotara_check_meeting_arrival', [trip, 11.15, 123.8, 500])).routing_enabled, true);
  const arrived = await call('anotara_check_meeting_arrival', [trip, 11.15, 123.8, 10]);
  assert.equal(arrived.arrived_at_meeting, true);
  assert.equal(arrived.routing_enabled, false);
  assert.equal(arrived.traffic_enabled, false);
  assert.equal((await call('anotara_check_meeting_arrival', [trip, 10, 122, 10])).routing_enabled, false);
  await admin(`UPDATE public.itinerary_items SET latitude=12 WHERE id='${meeting}'`);
  assert.equal((await snapshot()).routing_enabled, true);
});

test('existing publish RPC records arrival; consent withdrawal immediately hides coordinates', async () => {
  await call('anotara_set_location_consent', [trip, true]);
  await call('anotara_publish_live_location', [trip, 11.15, 123.8, 10]);
  assert.equal((await snapshot()).arrived_at_meeting, true);
  assert.equal((await snapshot()).members.length, 1);
  await asUser(member);
  assert.equal((await snapshot()).members.length, 1);
  await asUser();
  await call('anotara_set_location_consent', [trip, false]);
  await asUser(member);
  assert.deepEqual((await snapshot()).members, []);
  assert.equal((await sql('SELECT * FROM public.location_shares')).rows.length, 0);
});

test('expiry and revoked membership remove member positions', async () => {
  await call('anotara_set_location_consent', [trip, true]);
  await call('anotara_publish_live_location', [trip, 11, 123, 10]);
  await admin(`UPDATE public.location_shares SET expires_at=now()-interval '1 second'`);
  assert.deepEqual((await snapshot()).members, []);
  await call('anotara_publish_live_location', [trip, 11, 123, 10]);
  await admin(`UPDATE public.group_members SET status='removed' WHERE user_id='${organizer}'`);
  await asUser(member);
  assert.deepEqual((await snapshot()).members, []);
});

test('outsiders, Not Going users and removed members cannot read map snapshots', async () => {
  await asUser(outsider);
  await assert.rejects(snapshot, { code: '42501' });
  await admin(`UPDATE public.trip_members SET response='not_going' WHERE user_id='${organizer}'`);
  await assert.rejects(snapshot, { code: '42501' });
  await admin(`UPDATE public.trip_members SET response='going',membership_status='removed' WHERE user_id='${organizer}'`);
  await assert.rejects(snapshot, { code: '42501' });
});

test('organizer configuration rejects member writes and invalid linked activities/deadlines', async () => {
  await asUser(member);
  await assert.rejects(() => call('anotara_configure_trip_live_map', [trip, meeting]), { code: '42501' });
  await asUser();
  await assert.rejects(() => call('anotara_configure_trip_live_map', [trip, outsider]), { code: '22023' });
  await assert.rejects(() => call('anotara_configure_trip_live_map', [trip, meeting, '2000-01-01T00:00:00Z']), { code: '22023' });
  await assert.rejects(() => call('anotara_configure_trip_live_map', [trip, meeting, '2100-01-01T00:00:00Z']), { code: '22023' });
});

test('fallback meeting location has a bounded deadline and optional override', async () => {
  await admin(`DELETE FROM public.itinerary_items WHERE id='${meeting}'`);
  assert.equal((await snapshot()).meeting_point.source, 'trip');
  assert.equal((await snapshot()).routing_enabled, true);
  await call('anotara_configure_trip_live_map', [trip, null, new Date(Date.now() + 60000).toISOString()]);
  assert.equal((await snapshot()).routing_enabled, true);
  await admin(`UPDATE public.trips SET meeting_latitude=NULL, meeting_longitude=NULL`);
  assert.equal((await snapshot()).meeting_point, null);
  assert.equal((await snapshot()).routing_enabled, false);
});

test('saved meeting points take precedence over legacy trip meeting coordinates', async () => {
  await call('anotara_configure_trip_live_map', [trip, null]);
  await admin(`INSERT INTO public.meeting_points(trip_id,created_by,name,latitude,longitude,scheduled_at)
    VALUES ('${trip}','${organizer}','New Pier',11.3,123.7,now()-interval '1 hour');`);
  assert.equal((await snapshot()).meeting_point.source, 'meeting_point');
  assert.equal((await snapshot()).meeting_point.location_name, 'New Pier');
});

test('atomic route cooldown rejects repeated calls and arrivals bypass provider budget', async () => {
  assert.equal((await call('anotara_claim_meeting_route', [trip, 11, 123, 10])).routing_enabled, true);
  await assert.rejects(() => call('anotara_claim_meeting_route', [trip, 11, 123, 10]), { code: 'P0001' });
  assert.equal((await call('anotara_claim_meeting_route', [trip, 11.15, 123.8, 10])).routing_enabled, false);
});

test('private resolver and storage cannot be accessed by authenticated or anonymous clients', async () => {
  for (const statement of ['SELECT public.anotara_live_map_meeting($1)',
    'SELECT * FROM public.trip_meetup_arrivals WHERE trip_id=$1',
    'SELECT * FROM public.trip_live_route_requests WHERE trip_id=$1',
    'SELECT * FROM public.trip_live_map_settings WHERE trip_id=$1']) {
    await assert.rejects(() => sql(statement, [trip]), { code: '42501' });
  }
  await db.exec('RESET ROLE; SET ROLE anon');
  await assert.rejects(snapshot, { code: '42501' });
});

test('other member routes exclude self and require fresh consented positions', async () => {
  await assert.rejects(() => call('anotara_claim_member_meeting_route', [trip, organizer]), { code: '22023' });
  assert.equal((await call('anotara_get_member_meeting_route_context', [trip, member])).member, null);
  await asUser(member);
  await call('anotara_set_location_consent', [trip, true]);
  await call('anotara_publish_live_location', [trip, 11, 123, 10]);
  await asUser();
  const context = await call('anotara_claim_member_meeting_route', [trip, member]);
  assert.equal(context.member.user_id, member);
  await assert.rejects(() => call('anotara_claim_member_meeting_route', [trip, member]), { code: 'P0001' });
  // Watching a member does not use the viewer's own View Directions budget.
  assert.equal((await call('anotara_claim_meeting_route', [trip, 11, 123, 10])).routing_enabled, true);
  await asUser(member);
  await call('anotara_set_location_consent', [trip, false]);
  await asUser();
  assert.equal((await call('anotara_get_member_meeting_route_context', [trip, member])).member, null);
});
test('viewer arrival permits watching others; target arrival and expiry remove only target route', async () => {
  await call('anotara_check_meeting_arrival', [trip, 11.15, 123.8, 10]);
  await asUser(member);
  await call('anotara_set_location_consent', [trip, true]);
  await call('anotara_publish_live_location', [trip, 11, 123, 10]);
  await asUser();
  let context = await call('anotara_get_member_meeting_route_context', [trip, member]);
  assert.equal(context.map.routing_enabled, false);
  assert.equal(context.member.user_id, member);
  await admin(`UPDATE public.location_shares SET expires_at=now()-interval '1 second'`);
  assert.equal((await call('anotara_get_member_meeting_route_context', [trip, member])).member, null);
  await asUser(member);
  await call('anotara_publish_live_location', [trip, 11.15, 123.8, 10]);
  await asUser();
  assert.equal((await call('anotara_get_member_meeting_route_context', [trip, member])).member, null);
});
test('nonmembers cannot request member route contexts or access budget rows', async () => {
  await assert.rejects(() => sql('SELECT * FROM public.trip_member_route_requests'), { code: '42501' });
  await asUser(outsider);
  await assert.rejects(() => call('anotara_get_member_meeting_route_context', [trip, member]), { code: '42501' });
});

test('route-to-member uses only consented locations and shares the viewer cooldown', async () => {
  await asUser(member);
  await call('anotara_set_location_consent', [trip, true]);
  await call('anotara_publish_live_location', [trip, 11.2, 123.9, 10]);
  await asUser();
  const result = await call('anotara_claim_member_destination_route', [trip, member, 11.3, 123.95]);
  assert.equal(result.member.user_id, member);
  assert.equal(result.member.latitude, 11.2);
  await assert.rejects(() => call('anotara_claim_member_destination_route', [trip, member, 11.3, 123.95]), { code: 'P0001' });
  await asUser(member);
  await call('anotara_set_location_consent', [trip, false]);
  await asUser();
  assert.equal((await call('anotara_get_member_destination_context', [trip, member])).member, null);
  await asUser(outsider);
  await assert.rejects(() => call('anotara_get_member_destination_context', [trip, member]), { code: '42501' });
});

test('member destinations reject self and invalid coordinates and disappear after expiry or trip completion', async () => {
  await assert.rejects(() => call('anotara_get_member_destination_context', [trip, organizer]), { code: '22023' });
  await assert.rejects(() => call('anotara_claim_member_destination_route', [trip, member, 91, 123]), { code: '22023' });
  await asUser(member);
  await call('anotara_set_location_consent', [trip, true]);
  await call('anotara_publish_live_location', [trip, 11.2, 123.9, 10]);
  await asUser();
  await admin(`UPDATE public.location_shares SET expires_at=now()-interval '1 second' WHERE user_id='${member}'`);
  assert.equal((await call('anotara_get_member_destination_context', [trip, member])).member, null);
  await admin(`UPDATE public.trips SET status='completed' WHERE id='${trip}'`);
  assert.equal((await call('anotara_get_member_destination_context', [trip, member])).member, null);
});

test('self directions resolve the meetup then the current scheduled place', async () => {
  assert.equal((await call('anotara_get_place_route_context')).member.id, meeting);
  await admin(`UPDATE public.itinerary_items SET ends_at=now()-interval '1 second' WHERE id='${meeting}';
    UPDATE public.itinerary_items SET starts_at=now()-interval '1 second' WHERE id='${activity}';`);
  const context = await call('anotara_claim_place_route', [trip, 11.3, 123.95, 10]);
  assert.equal(context.map.phase, 'itinerary');
  assert.equal(context.member.id, activity);
  assert.equal(context.member.latitude, 11.2);
  await assert.rejects(() => call('anotara_claim_place_route', [trip, 11.3, 123.95, 10]), { code: 'P0001' });
  await admin(`UPDATE public.trips SET status='completed' WHERE id='${trip}'`);
  assert.equal((await call('anotara_get_place_route_context')).member, null);
});
