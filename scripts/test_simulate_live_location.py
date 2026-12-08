"""Offline checks for GPS movement, credential guards and RPC lifecycle."""
import base64
import json
import unittest
from unittest.mock import patch

import simulate_live_location as gps


def snapshot():
    return {"phase": "meetup", "server_time": "2026-12-06T00:00:00Z",
            "meeting_point": {"key": "revision-1", "latitude": 16.4100, "longitude": 120.5936,
                              "source": "trip", "location_name": "Burnham Park"},
            "members": [], "routing_enabled": True, "sharing_enabled": True,
            "arrived_at_meeting": False}


class FakeApi:
    def __init__(self):
        self.calls = []
        self.map = snapshot()

    def snapshot(self):
        return self.map

    def rpc(self, name, **params):
        self.calls.append((name, params))
        return params["p_enabled"] if "p_enabled" in params else "sample-id"


class SimulatorTests(unittest.TestCase):
    def simulation(self):
        api = FakeApi()
        sim = gps.Simulator(api, gps.arguments([]))
        sim.target = gps.BURNHAM
        sim.meeting_key = "revision-1"
        sim.position = gps.destination(gps.BURNHAM, 1000, 0)
        return api, sim

    def test_movement_is_gradual_and_does_not_overshoot(self):
        for bearing in (0, 90, 180, 270):
            start = gps.destination(gps.BURNHAM, 1000, bearing)
            next_point = gps.advance(start, gps.BURNHAM, 7)
            self.assertAlmostEqual(gps.distance(start, gps.BURNHAM), 1000, places=4)
            self.assertAlmostEqual(gps.distance(next_point, gps.BURNHAM), 993, places=4)
            self.assertEqual(gps.advance(start, gps.BURNHAM, 2000), gps.BURNHAM)
        self.assertEqual(gps.advance(gps.BURNHAM, gps.BURNHAM, 0), gps.BURNHAM)

    def test_only_public_keys_allowed(self):
        for role in ("anon", "service_role", "authenticated"):
            payload = base64.urlsafe_b64encode(json.dumps({"role": role}).encode()).decode().rstrip("=")
            if role == "anon":
                gps.public_key_only("header." + payload + ".sig")
            else:
                with self.assertRaises(gps.SimulationError):
                    gps.public_key_only("header." + payload + ".sig")
        for key in ("sb_secret_abc", "invalid"):
            with self.assertRaises(gps.SimulationError):
                gps.public_key_only(key)
        gps.public_key_only("sb_publishable_abc")

    def test_session_guard_rejects_wrong_account(self):
        api = gps.Supabase("https://example.supabase.co", "sb_publishable_abc", gps.EMAIL, "not-a-real-password")
        with self.assertRaises(gps.SimulationError):
            api.save_session({"access_token": "t", "refresh_token": "r", "user": {"id": "other"}})
        self.assertIsNone(api.token)

    def test_piink_session_requires_piink_user_id_including_refresh(self):
        email = 'piinkfurr@gmail.com'
        api = gps.Supabase('https://example.supabase.co', 'sb_publishable_abc', email, 'fake')
        with self.assertRaises(gps.SimulationError):
            api.save_session({'access_token': 't', 'refresh_token': 'r', 'user': {'id': gps.USER_ID}})
        api.save_session({'access_token': 't', 'refresh_token': 'r', 'user': {'id': gps.TEST_ACCOUNTS[email]}})
        self.assertEqual(api.user_id, 'd9430789-bdf2-419d-bcc8-0a0dcec0f415')
        with self.assertRaises(gps.SimulationError):
            gps.Supabase('https://example.supabase.co', 'sb_publishable_abc', 'unrelated@example.com', 'fake')

    def test_piink_status_tracks_piink_and_publishes_through_the_same_rpcs(self):
        api = FakeApi()
        args = gps.arguments(['--account', 'piinkfurr@gmail.com', '--meeting', 'cebu'])
        sim = gps.Simulator(api, args)
        sim.target = gps.REFERENCE_MEETINGS['cebu']
        sim.position = gps.destination(sim.target, 1500, 0)
        sim.meeting_key = 'revision-1'
        api.map['members'] = [{'user_id': gps.USER_ID, 'captured_at': 'test', 'expires_at': 'test-expiry'},
                              {'user_id': sim.user_id, 'captured_at': 'piink', 'expires_at': 'piink-expiry'}]
        with patch('builtins.print'):
            sim.start()
            sim.publish()
            sim.stop()
        self.assertEqual(sim.last_sample['captured_at'], 'piink')
        self.assertEqual([name for name, _ in api.calls],
                         ['anotara_set_location_consent', 'anotara_publish_live_location', 'anotara_set_location_consent'])
        self.assertTrue(all('p_user_id' not in params for _, params in api.calls))

    def test_refresh_stays_in_user_session(self):
        api = gps.Supabase("https://example.supabase.co", "sb_publishable_abc", gps.EMAIL, "fake")
        api.token, api.refresh_token, api.expires_at = "old", "refresh", 0
        with patch.object(api, "request", return_value={"access_token": "new", "refresh_token": "next", "user": {"id": gps.USER_ID}}) as request:
            api.ensure_session()
        self.assertEqual(api.token, "new")
        self.assertEqual(request.call_args.args[1], "/auth/v1/token?grant_type=refresh_token")
        self.assertFalse(request.call_args.args[3])

    def test_pause_retains_consent_stop_revokes_and_resume_does_not_jump(self):
        api, sim = self.simulation()
        with patch("builtins.print"), patch.object(gps.time, "monotonic", side_effect=[0, 5, 1000]):
            sim.start()
            sim.publish()
            sim.publish()
            before_pause = sim.position
            count = len(api.calls)
            sim.pause()
            self.assertEqual(len(api.calls), count)
            sim.start()
            sim.publish()
            self.assertEqual(sim.position, before_pause)
            sim.stop()
        self.assertEqual(api.calls[-1], ("anotara_set_location_consent", {"p_trip_id": gps.TRIP_ID, "p_enabled": False}))
        samples = [params for name, params in api.calls if name == "anotara_publish_live_location"]
        self.assertEqual(len(samples), 3)
        self.assertEqual(set(samples[0]), {"p_trip_id", "p_latitude", "p_longitude", "p_accuracy_meters"})
        self.assertFalse(sim.cleanup_needed)

    def test_changed_meeting_cannot_publish_to_old_destination(self):
        api, sim = self.simulation()
        api.map["meeting_point"]["key"] = "changed"
        with self.assertRaises(gps.SimulationError):
            sim.publish()
        self.assertEqual(api.calls, [])

    def test_stale_pin_status_is_read_only(self):
        api, sim = self.simulation()
        sample = {"user_id": gps.USER_ID, "captured_at": "capture", "expires_at": "expiry"}
        api.map["members"] = [sample]
        with patch("builtins.print"):
            sim.show_status()
            api.map["members"] = []
            sim.show_status()
        self.assertEqual(sim.last_sample, sample)
        self.assertEqual(api.calls, [])

    def test_invalid_cli_numbers_rejected(self):
        for params in (["--interval", "0"], ["--speed", "nan"], ["--start-lat", "16"], ["--accuracy", "-1"]):
            with patch("sys.stderr"), self.assertRaises(SystemExit):
                gps.arguments(params)

    def test_main_exit_cleanup_and_leave_to_expire(self):
        for leave in (False, True):
            api = FakeApi()
            api.login = lambda: None
            def inspect(sim):
                sim.target = gps.BURNHAM
                sim.meeting_key = "revision-1"
                sim.position = gps.BURNHAM
            def interrupt(sim, args):
                sim.start()
                raise KeyboardInterrupt()
            with patch.dict(gps.os.environ, {"SUPABASE_URL": "https://example.supabase.co", "SUPABASE_ANON_KEY": "sb_publishable_fake", "ANOTARA_SIM_PASSWORD": "fake", "ANOTARA_SIM_EMAIL": gps.EMAIL}), \
                    patch.object(gps, "Supabase", return_value=api), \
                    patch.object(gps.Simulator, "inspect", inspect), \
                    patch.object(gps, "run_loop", interrupt), patch("builtins.print"):
                self.assertEqual(gps.main(["--leave-to-expire"] if leave else []), 0)
            self.assertEqual([p["p_enabled"] for _, p in api.calls], [True] if leave else [True, False])

    def test_inspect_mode_never_enables_consent(self):
        api = FakeApi()
        api.login = lambda: None
        with patch.dict(gps.os.environ, {"SUPABASE_URL": "https://example.supabase.co", "SUPABASE_ANON_KEY": "sb_publishable_fake", "ANOTARA_SIM_PASSWORD": "fake", "ANOTARA_SIM_EMAIL": gps.EMAIL}), \
                patch.object(gps, "Supabase", return_value=api), \
                patch.object(gps.Simulator, "inspect"), patch("builtins.print"):
            self.assertEqual(gps.main(["--inspect"]), 0)
        self.assertEqual(api.calls, [])


if __name__ == "__main__":
    unittest.main()
