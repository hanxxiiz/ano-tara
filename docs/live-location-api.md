# Live trip map API

The Trip Map uses the shared TomTom tiles/style through MapLibre and the
authenticated APIs below. It polls snapshots every five seconds, removes expired
pins locally, and refreshes at itinerary boundaries. Opening the map does not
publish device GPS. Sharing requires explicit opt-in and device permission;
fresh positions are published every 15 seconds while the map is in the foreground.
Closing/backgrounding stops publishing; existing samples expire under the
server TTL. The switch can revoke consent immediately. No background tracking
is configured. The backend migration and Edge Function require deployment.

The map has member/itinerary/both filters, a current activity card in the trip
timezone, place pins, meetup directions and traffic markers. Directions use the
device origin independently of sharing consent. Arrival, meetup end, errors or
access loss clear the route overlays. Android/iOS permissions are configured;
a full rebuild is required after adding the geolocator plugin. Tiles use the
existing client TomTom configuration; routing uses the separate server secret.

## Other members' meetup routes

Apply `20261206000000_member_meeting_routes.sql` after the first live-map
migration, then redeploy `meeting-route` before updating the app. The app reads
`anotara_get_trip_route_map`, which wraps the original snapshot authorization
and adds each visible member's arrival/routing eligibility and the trip end.
Existing snapshot and publishing APIs remain compatible.

During the meetup, the app automatically draws a coloured estimated road route
for each **other** member with a fresh, consented position who has not arrived.
Colours match member pins/chips. This does not request the viewer's GPS or
require the viewer to share their location. The viewer's own line is only drawn
after pressing View Directions, and Hide Directions affects only that line.
A viewer who has arrived can still watch others approaching. The Itinerary-only
filter hides member lines; Members and Both include them.

The new POST body for another member is:

```json
{"trip_id":"<trip UUID>","member_id":"<other member UUID>"}
```

The server rejects self requests in this mode and rejects supplied origin/time
overrides. `anotara_claim_member_meeting_route` resolves the target's origin
from the authorized snapshot, with a separate ten-second cooldown per
viewer/trip/member. It does not use the viewer's View Directions cooldown.
The private budget table stores no geometry or location history, and no
service-role client is used. No routes are calculated for hidden, nonconsenting,
expired, arrived, removed or nonmember targets, or outside the meetup phase.

The function rechecks visibility, arrival, meeting revision and captured sample
after TomTom responds. If anything relevant changed, it discards the result.
Member responses contain `member_id`, `meeting_key`, `origin_captured_at`,
`origin_expires_at`, and `valid_until`, in addition to route geometry and map.
They do not add traffic markers to the viewer's map; those belong to the
viewer's explicitly requested directions.

The client recalculates as shared positions change, at most every ten seconds
per member (with at most three provider requests in flight). Stationary routes
are renewed before their short validity expires. Lines expire within 30 seconds
or sooner at sample expiry/meetup end, and disappear on the next snapshot for
consent withdrawal or arrival. This is an estimated route from the latest
shared position, not a record of the route the member has actually travelled.

## Deployment

The November 29 migrations in this repository were recovered from production
history. They are historical prerequisites, not new live-location changes.
Existing November 23 migrations retain their original Git contents. Check
`supabase migration list --remote` and `supabase db push --dry-run --remote`;
versions already recorded in the remote ledger are skipped rather than rerun.

Apply `supabase/migrations/20261205000000_live_trip_map_api.sql` after the existing
V2 migrations. Set a server-side `TOMTOM_API_KEY` Supabase secret, then run:

```powershell
supabase functions deploy meeting-route
```

Supabase supplies `SUPABASE_URL` and `SUPABASE_ANON_KEY`. The function validates
the bearer token and calls RPCs as that user, without a service-role key. Client
TomTom configuration does not configure this server secret. Driving directions
and traffic sections use [TomTom Calculate Route](https://docs.tomtom.com/routing-api/documentation/tomtom-maps/v1/calculate-route).

## Select the meetup

An active group organizer calls `anotara_configure_trip_live_map`:

```json
{
  "p_trip_id": "<trip UUID>",
  "p_meeting_itinerary_item_id": "<Meet Up itinerary item UUID>",
  "p_meetup_ends_at": null
}
```

The linked item must belong to this trip and have coordinates and a positive
start/end interval. Its title, place and times become the meeting card and
destination. Link the actual meetup entry explicitly; activity titles are not
machine-readable flags. An optional deadline override must follow the meetup
start and fall within the trip.

Without a link, the earliest saved `meeting_points` row is used, falling back
to the trip's meeting location. Its deadline is the first activity starting at
or after the meeting time, or one hour after the meeting if no such activity
exists. All deadlines are capped at the trip end. For a separate meeting point
with a simultaneous itinerary meetup entry, link that entry or supply the
deadline explicitly. Missing meeting coordinates/time disables routing. Passing
both optional parameters as null resets configuration to these fallbacks.

## Live map snapshot

Call `anotara_get_trip_live_map` with `{"p_trip_id":"<trip UUID>"}` using the
authenticated Supabase client. Only active Going members of the trip and group
may read a snapshot.

| Response field | Meaning |
| --- | --- |
| `server_time`, `timezone_name` | Server instant and trip display timezone |
| `phase` | `upcoming`, `meetup`, `itinerary`, or `ended` |
| `current_activity` | Entry whose `starts_at <= server_time < ends_at`, or null in a gap |
| `next_activity` | Next future scheduled entry, separate from the current card |
| `meeting_point` | Meetup destination, source, time window and revision `key`, or null |
| `activity_pins` | All itinerary places with coordinates, including `is_current` |
| `members` | Authorized, consented coordinates with capture and expiry timestamps |
| `sharing_enabled` | Caller's saved opt-in, independently of OS GPS permission |
| `arrived_at_meeting` | Whether this caller arrived at the current meetup revision |
| `routing_enabled`, `traffic_enabled` | False after the deadline or caller's arrival |
| `next_change_at` | Earliest future itinerary/meetup/trip time boundary |
| `refresh_after_seconds` | Poll interval: 15 seconds |

Times are compared as server instants; display them in the supplied timezone.
An entry stops being current exactly at its end. Overlaps choose the latest
start, then `sort_order`, then ID. Entries without complete times are not current
but retain their place pins. During meetup, the meeting card is current if no
timed activity is active. Upcoming/ended trips return no member coordinates or
current activity.

Poll while the map is open and refresh at `next_change_at` if sooner. Changes
need no scheduled database job. Locally discard expired pins using `expires_at`.
Clear routes/traffic when flags become false, a request fails, or `valid_until`
is reached. Snapshots do not push timer changes, expiry or revocation to an
already displayed map. Polling remains necessary if Realtime is added later.

## Publish or stop sharing

Existing RPCs remain compatible:

```text
anotara_set_location_consent(p_trip_id, p_enabled)
anotara_publish_live_location(p_trip_id, p_latitude, p_longitude, p_accuracy_meters)
```

Enable consent first. Publishing requires an ongoing trip, active Going
membership and explicit opt-in. Each sample replaces the caller's previous
sample and expires after two minutes. Publish fresh GPS samples approximately
every 15 seconds while sharing; do not replay cached GPS readings as fresh data.
Disabling consent immediately hides coordinates on subsequent reads. Existing
completion/cancellation and membership RPCs revoke sharing under V2 rules.

Navigation works without enabling sharing. Arrival requires proximity within
100 meters and reported accuracy of 100 meters or better. Unknown/poor accuracy
does not mark arrival. Publishing checks arrival automatically. Directions also
check arrival using the transient origin; only an arrival timestamp and meetup
revision are saved. Moving away does not re-enable directions. A change to the
meeting location/time invalidates that arrival. No background tracking or new
location history is implemented.

## Directions and traffic

POST `/functions/v1/meeting-route` with the session Authorization bearer token
and Supabase API key header:

```json
{
  "trip_id": "<trip UUID>",
  "latitude": 11.15,
  "longitude": 123.8,
  "accuracy_meters": 10
}
```

The origin is current GPS. Destination, time and phase come from the database;
client overrides are rejected. Returns `map`, `route`, and `traffic_points`.
GeoJSON uses **[longitude, latitude]**. Distance, duration, delay and traffic
sections come from TomTom; markers only describe traffic along this route.

After arrival/deadline and on upcoming/ended trips, HTTP 200 returns `route: null`
and `traffic_points: []` without calling TomTom. Success includes a `valid_until`
deadline. A second snapshot discards in-flight routes after a phase/destination
change, arrival or revoked access. The provider timeout is eight seconds and
an atomic per-user/per-trip cooldown limits provider requests to once per ten
seconds. Responses use `Cache-Control: no-store`. Origins are not persisted by
this endpoint and provider URLs/API keys are not logged.

Errors: 400 invalid input, 401 invalid session, 403 membership denied, 413 oversized
body, 429 cooldown (`retry_after_seconds: 10`), 502 provider failure, 503 missing
configuration/database unavailable. Clear previous overlays on every non-200.

For arrival checking without sharing or directions, call
`anotara_check_meeting_arrival(p_trip_id, p_latitude, p_longitude, p_accuracy_meters)`.
It returns an updated snapshot.

## Verification

To watch a simulated piinkfurr member from the test user's phone, open the
shared Cebu test trip's map and run this from the repo root:

```powershell
.\scripts\start_piink_simulation.ps1
```

Enter piinkfurr's password in the local prompt. The launcher reads only public
Supabase configuration from `lib/main.dart`, authenticates as that user, and
publishes through the normal consent/location RPCs. It moves a synthetic point
1.5km north of SM Seaside toward the meetup every five seconds for 15 minutes.
Use `pause`, `resume`, `stop`, or `quit` in the console; normal exit revokes its
sharing consent. A member already marked arrived needs a new meetup revision
for a fresh arrival test. `-Speed 0` holds a stationary point; `-InspectOnly`
performs no consent/location writes. No service-role key is used.

With Node 22+ and development dependencies installed:

```powershell
npm run test:live-location
```

HTTP tests stub TomTom/Supabase. SQL tests execute the migration, relevant
baseline tables and existing location RPCs in isolated PGlite PostgreSQL. They
cover activity transitions, gaps/overlaps, arrival, consent, expiry, membership,
private grants and throttling. No deployed database or paid TomTom request is
used in these checks.
