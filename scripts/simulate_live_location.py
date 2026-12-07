#!/usr/bin/env python3
"""Development GPS publisher using a real user's Supabase session and RPCs.

Python 3.10+, standard library only. See docs/live-location-api.md.
No keys, passwords, or tokens are written to disk or printed.
"""

import argparse
import base64
import json
import math
import os
import queue
import sys
import threading
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlparse
from urllib.request import Request, urlopen

USER_ID = "39d2263d-ddbb-48d8-8811-c3f8efa1f005"
TRIP_ID = "7102634b-d761-444f-8e0f-1e258c9204d3"
EMAIL = "testinguser@gmail.com"
TEST_ACCOUNTS = {
    EMAIL: USER_ID,
    "piinkfurr@gmail.com": "d9430789-bdf2-419d-bcc8-0a0dcec0f415",
}
BURNHAM = (16.4100, 120.5936)
REFERENCE_MEETINGS = {"burnham": BURNHAM, "cebu": (10.280389, 123.881836)}
EARTH_METERS = 6371000.0


class SimulationError(Exception):
    pass


def distance(a, b):
    lat1, lat2 = math.radians(a[0]), math.radians(b[0])
    dlat, dlon = lat2 - lat1, math.radians(b[1] - a[1])
    h = math.sin(dlat / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin(dlon / 2) ** 2
    return EARTH_METERS * 2 * math.asin(math.sqrt(min(1, max(0, h))))


def destination(origin, meters, bearing_degrees):
    lat, lon = map(math.radians, origin)
    bearing, angle = math.radians(bearing_degrees), meters / EARTH_METERS
    new_lat = math.asin(math.sin(lat) * math.cos(angle)
                        + math.cos(lat) * math.sin(angle) * math.cos(bearing))
    new_lon = lon + math.atan2(math.sin(bearing) * math.sin(angle) * math.cos(lat),
                               math.cos(angle) - math.sin(lat) * math.sin(new_lat))
    return math.degrees(new_lat), (math.degrees(new_lon) + 180) % 360 - 180


def advance(origin, target, meters):
    if meters >= distance(origin, target):
        return target
    lat1, lat2 = math.radians(origin[0]), math.radians(target[0])
    dlon = math.radians(target[1] - origin[1])
    bearing = math.degrees(math.atan2(math.sin(dlon) * math.cos(lat2),
                                     math.cos(lat1) * math.sin(lat2)
                                     - math.sin(lat1) * math.cos(lat2) * math.cos(dlon)))
    return destination(origin, meters, bearing)


def public_key_only(key):
    if key.startswith("sb_publishable_"):
        return
    # This is a local misuse guard, NOT token verification. Supabase verifies
    # sessions and permissions on every authenticated REST request.
    try:
        payload = key.split(".")[1]
        role = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))["role"]
    except (ValueError, KeyError, IndexError, TypeError):
        raise SimulationError("SUPABASE_ANON_KEY must be a public anon JWT or sb_publishable_ key") from None
    if role != "anon":
        raise SimulationError("Only an anon/publishable key is allowed; privileged keys are rejected")


class Supabase:
    def __init__(self, url, key, email, password, timeout=15):
        parsed = urlparse(url)
        if (parsed.scheme != "https" and not (parsed.scheme == "http" and parsed.hostname in ("localhost", "127.0.0.1"))) or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment:
            raise SimulationError("SUPABASE_URL must be an HTTPS project URL (HTTP allowed only for localhost)")
        public_key_only(key)
        if email.casefold() not in TEST_ACCOUNTS:
            raise SimulationError("Choose one of the explicitly allowed simulation accounts")
        self.url, self.key, self.email, self.password = url.rstrip("/"), key, email, password
        self.user_id = TEST_ACCOUNTS[email.casefold()]
        self.token, self.refresh_token, self.expires_at = None, None, 0
        self.timeout = timeout

    def request(self, method, path, data=None, authenticated=True):
        if authenticated:
            self.ensure_session()
        headers = {"apikey": self.key, "Content-Type": "application/json"}
        if authenticated:
            headers["Authorization"] = "Bearer " + self.token
        body = None if data is None else json.dumps(data).encode("utf-8")
        req = Request(self.url + path, data=body, headers=headers, method=method)
        try:
            with urlopen(req, timeout=self.timeout) as response:
                content = response.read()
                return json.loads(content) if content else None
        except HTTPError as error:
            # Do not echo remote bodies: they can contain credentials or PII.
            code = "unknown"
            try:
                details = json.loads(error.read())
                candidate = str(details.get("code", details.get("error_code", "unknown")))
                if candidate.replace("_", "").isalnum() and len(candidate) <= 40:
                    code = candidate
            except (ValueError, AttributeError):
                pass
            raise SimulationError(f"{method} {path.split('?')[0]} failed: HTTP {error.code}, code {code}") from None
        except (URLError, TimeoutError, OSError):
            raise SimulationError("Supabase connection failed/timed out; a submitted write may have succeeded. Use status before retrying.") from None
        except ValueError:
            raise SimulationError("Supabase returned invalid JSON") from None

    def save_session(self, result):
        if not isinstance(result, dict) or not result.get("access_token") or not result.get("refresh_token"):
            raise SimulationError("No authenticated session returned")
        if result.get("user", {}).get("id") != self.user_id:
            raise SimulationError("Authenticated user ID does not match the designated test user; no locations published")
        self.token, self.refresh_token = result["access_token"], result["refresh_token"]
        self.expires_at = time.time() + float(result.get("expires_in", 3600))

    def login(self):
        self.save_session(self.request("POST", "/auth/v1/token?grant_type=password",
                                       {"email": self.email, "password": self.password}, False))
        self.password = None

    def ensure_session(self):
        if not self.token:
            raise SimulationError("Sign in before calling authenticated endpoints")
        if time.time() >= self.expires_at - 60:
            self.save_session(self.request("POST", "/auth/v1/token?grant_type=refresh_token",
                                           {"refresh_token": self.refresh_token}, False))

    def rpc(self, name, **params):
        return self.request("POST", "/rest/v1/rpc/" + name, params)

    def snapshot(self):
        result = self.rpc("anotara_get_trip_live_map", p_trip_id=TRIP_ID)
        if not isinstance(result, dict):
            raise SimulationError("Invalid live-map snapshot; ensure the live-map migration is deployed")
        return result


class Simulator:
    def __init__(self, api, args):
        self.api, self.args = api, args
        self.user_id = TEST_ACCOUNTS[args.account]
        self.state = "stopped"
        self.position = None
        self.meeting_key = None
        self.target = None
        self.cleanup_needed = False
        self.last_sample = None
        self.last_status = None
        self.last_publish = None

    def inspect(self):
        query = urlencode({"id": "eq." + TRIP_ID,
                           "select": "id,name,status,starts_at,ends_at,meeting_location_name,meeting_latitude,meeting_longitude"})
        rows = self.api.request("GET", "/rest/v1/trips?" + query)
        if not rows:
            raise SimulationError("Test trip is missing or not readable by this user")
        trip = rows[0]
        print(f"Trip: {trip['name']} ({trip['id']}); status={trip['status']}")
        print(f"trips meeting: {trip.get('meeting_location_name')} at {trip.get('meeting_latitude')}, {trip.get('meeting_longitude')}")
        snapshot = self.api.snapshot()
        meeting = snapshot.get("meeting_point")
        if not meeting:
            raise SimulationError("No resolved live meeting; an organizer must configure a scheduled meeting with coordinates")
        self.target = (float(meeting["latitude"]), float(meeting["longitude"]))
        if not all(math.isfinite(v) for v in self.target) or not (-90 <= self.target[0] <= 90 and -180 <= self.target[1] <= 180):
            raise SimulationError("Server returned invalid meeting coordinates")
        self.meeting_key = meeting["key"]
        print(f"Resolved meeting: {meeting.get('location_name')} at {self.target[0]:.6f}, {self.target[1]:.6f}; source={meeting['source']}")
        print("source=itinerary means a linked itinerary entry in trip_live_map_settings; source=meeting_point means meeting_points; source=trip means trips.")
        if distance(self.target, REFERENCE_MEETINGS[self.args.meeting]) > 100 and not self.args.allow_different_meeting:
            raise SimulationError(f"Resolved meeting is over 100m from the {self.args.meeting} reference coordinates. Check configuration, or explicitly use --allow-different-meeting")
        self.show_status(snapshot)
        if not self.args.inspect and (trip["status"] != "ongoing" or snapshot["phase"] not in ("meetup", "itinerary")):
            raise SimulationError("Publishing needs an ongoing, non-ended trip and active Going trip/group membership. The simulator will not change trip status, RSVP or schedules")
        if snapshot["phase"] != "meetup" or snapshot.get("arrived_at_meeting"):
            print("Arrival test unavailable for this revision: meetup must still be open and this user must not already have arrived. Sharing/expiry tests can still run on an ongoing trip.")
        if self.args.start_lat is not None:
            self.position = (self.args.start_lat, self.args.start_lon)
        else:
            self.position = destination(self.target, self.args.start_distance, self.args.bearing)

    def show_status(self, snapshot=None):
        snapshot = self.api.snapshot() if snapshot is None else snapshot
        sample = next((m for m in snapshot.get("members", []) if m["user_id"] == self.user_id), None)
        if sample:
            self.last_sample = sample
        state = (snapshot.get("phase"), snapshot.get("arrived_at_meeting"),
                 snapshot.get("routing_enabled"), bool(sample))
        print(f"server={snapshot.get('server_time')} phase={state[0]} arrived={state[1]} routing={state[2]} own_pin_visible={state[3]} sharing={snapshot.get('sharing_enabled')}")
        if sample:
            print(f"captured_at={sample['captured_at']} expires_at={sample['expires_at']}")
        elif self.last_sample:
            print(f"Last observed expiry: {self.last_sample['expires_at']}. Hidden pins may mean expiry, consent/membership change, or trip end.")
        self.last_status = state
        return snapshot

    def consent(self, enabled):
        result = self.api.rpc("anotara_set_location_consent", p_trip_id=TRIP_ID, p_enabled=enabled)
        if result is not enabled:
            raise SimulationError("Consent RPC did not confirm the requested state")

    def start(self):
        # Reconfirm opt-in on resume as well: an earlier timeout or another
        # client may have changed consent. Mark cleanup before a possible write.
        self.cleanup_needed = True
        self.consent(True)
        self.state = "running"
        self.last_publish = None  # no movement jump after pause/resume
        print("Running. Commands: pause, resume/start, stop, status, quit. Ctrl+C exits.")

    def pause(self):
        if self.state == "running":
            self.state = "paused"
            print("Paused: no writes; consent stays enabled so the last pin can expire naturally in two minutes. Use resume to continue.")

    def stop(self):
        self.state = "stopped"
        self.consent(False)
        self.cleanup_needed = False
        print("Stopped: consent disabled and the pin hidden immediately. Use start to continue.")

    def publish(self):
        snapshot = self.api.snapshot()
        meeting = snapshot.get("meeting_point") or {}
        if meeting.get("key") != self.meeting_key or snapshot.get("phase") not in ("meetup", "itinerary"):
            raise SimulationError("Meeting revision or trip phase changed; paused. Restart the utility to revalidate the destination")
        now = time.monotonic()
        # Cap movement at one interval after slow network responses. Never jump
        # across a pause or outage, and never extrapolate beyond the destination.
        elapsed = 0 if self.last_publish is None else min(now - self.last_publish, self.args.interval)
        next_position = advance(self.position, self.target, self.args.speed * elapsed)
        result = self.api.rpc("anotara_publish_live_location", p_trip_id=TRIP_ID,
                              p_latitude=next_position[0], p_longitude=next_position[1],
                              p_accuracy_meters=self.args.accuracy)
        if not isinstance(result, str) or not result:
            raise SimulationError("Publish RPC did not return a location ID")
        self.position, self.last_publish = next_position, now
        print(f"Published {self.position[0]:.6f}, {self.position[1]:.6f}; distance to meeting={distance(self.position, self.target):.1f}m")
        self.show_status()


def read_commands(commands):
    while True:
        try:
            commands.put(input().strip().lower())
        except EOFError:
            return


def run_loop(sim, args):
    commands = queue.Queue()
    if sys.stdin.isatty():
        threading.Thread(target=read_commands, args=(commands,), daemon=True).start()
    started = time.monotonic()
    due = started
    auto_paused = False
    if args.paused:
        print("Stopped initially; type start to enable consent and publish.")
    else:
        sim.start()
    while True:
        now = time.monotonic()
        if args.duration is not None and now - started >= args.duration:
            return
        if args.pause_after is not None and not auto_paused and now - started >= args.pause_after:
            sim.pause()
            auto_paused = True
        try:
            command = commands.get(timeout=max(0.01, min(0.2, due - now)))
        except queue.Empty:
            command = ""
        try:
            if command in ("quit", "exit", "q"):
                return
            if command in ("start", "resume"):
                sim.start()
                due = time.monotonic()
            elif command == "pause":
                sim.pause()
            elif command == "stop":
                sim.stop()
            elif command == "status":
                sim.show_status()
            elif command:
                print("Commands: start, pause, resume, stop, status, quit")
            if time.monotonic() >= due:
                if sim.state == "running":
                    sim.publish()
                elif sim.state == "paused":
                    sim.show_status()  # read-only visibility/expiry observation
                due = time.monotonic() + args.interval
        except SimulationError as error:
            sim.state = "paused"
            sim.last_publish = None
            due = time.monotonic() + args.interval
            print(f"Paused after error: {error}. Fix the cause, then resume or stop.", file=sys.stderr)


def arguments(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--account", choices=TEST_ACCOUNTS, default=os.environ.get("ANOTARA_SIM_EMAIL", EMAIL).casefold(),
                        help="Account to authenticate; password comes from ANOTARA_SIM_PASSWORD")
    parser.add_argument("--meeting", choices=REFERENCE_MEETINGS, default="cebu",
                        help="Expected meeting reference (default cebu / SM Seaside)")
    parser.add_argument("--interval", type=float, default=5, help="Seconds between updates (default 5)")
    parser.add_argument("--speed", type=float, default=1.4, help="Movement in meters/second (default walking speed 1.4; 0 holds position)")
    parser.add_argument("--accuracy", type=float, default=10, help="Reported GPS accuracy in meters; >100 tests poor-accuracy arrival rejection")
    parser.add_argument("--start-distance", type=float, default=1000, help="Initial distance from resolved meeting, meters")
    parser.add_argument("--bearing", type=float, default=0, help="Initial bearing from meeting, degrees clockwise from north")
    parser.add_argument("--start-lat", type=float)
    parser.add_argument("--start-lon", type=float)
    parser.add_argument("--duration", type=float, help="Exit after this many seconds")
    parser.add_argument("--pause-after", type=float, help="Pause publishing after this many seconds, retaining consent for expiry testing")
    parser.add_argument("--paused", action="store_true", help="Wait for start before enabling consent/publishing")
    parser.add_argument("--inspect", action="store_true", help="Authenticate and inspect trip/meeting without writing")
    parser.add_argument("--leave-to-expire", action="store_true", help="On exit retain consent and let the last sample expire; stop still revokes consent")
    parser.add_argument("--allow-different-meeting", action="store_true", help="Explicitly accept a destination over 100m from the selected meeting reference")
    args = parser.parse_args(argv)
    if args.account not in TEST_ACCOUNTS:
        parser.error("ANOTARA_SIM_EMAIL must be one of the allowed simulation accounts")
    for name, lower, upper in (("interval", 0.1, 86400), ("speed", 0, 1000), ("accuracy", 0, 100000),
                               ("start_distance", 0, 1000000), ("bearing", 0, 360),
                               ("duration", 0.1, float("inf")), ("pause_after", 0.1, float("inf")),
                               ("start_lat", -90, 90), ("start_lon", -180, 180)):
        value = getattr(args, name)
        if value is not None and (not math.isfinite(value) or not lower <= value <= upper):
            parser.error(f"--{name.replace('_', '-')} must be finite and between {lower} and {upper}")
    if (args.start_lat is None) != (args.start_lon is None):
        parser.error("--start-lat and --start-lon must be supplied together")
    return args


def main(argv=None):
    args = arguments(argv)
    sim = None
    code = 0
    try:
        required = ("SUPABASE_URL", "SUPABASE_ANON_KEY", "ANOTARA_SIM_PASSWORD")
        missing = [name for name in required if not os.environ.get(name)]
        if missing:
            raise SimulationError("Set environment variables: " + ", ".join(missing))
        email = args.account
        api = Supabase(os.environ["SUPABASE_URL"], os.environ["SUPABASE_ANON_KEY"], email,
                       os.environ["ANOTARA_SIM_PASSWORD"])
        api.login()
        print(f"Authenticated simulation account {email} ({TEST_ACCOUNTS[email]}). Other devices using this account/trip may overwrite this simulator's position.")
        sim = Simulator(api, args)
        sim.inspect()
        if not args.inspect:
            run_loop(sim, args)
    except KeyboardInterrupt:
        print("\nExiting.")
    except SimulationError as error:
        print(f"Error: {error}", file=sys.stderr)
        code = 1
    finally:
        if sim and sim.cleanup_needed:
            if args.leave_to_expire:
                print("Consent left enabled by request; the last sample will expire at its server deadline.")
            else:
                try:
                    sim.stop()
                except (SimulationError, KeyboardInterrupt) as error:
                    print(f"Cleanup could not confirm consent withdrawal: {error}. Re-run, type stop, or disable sharing in a connected client. The last sample still has its server expiry.", file=sys.stderr)
                    code = 1
    return code


if __name__ == "__main__":
    raise SystemExit(main())
