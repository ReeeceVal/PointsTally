"""Tests for personal_api.py, offline (a fake server):  py tools/test_personal_api.py"""
import base64
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import personal_api as pa  # noqa: E402

NOW = 1_800_000_000
FAKE_KEY = "test-key.ABC_123+xyz"


def jwt(exp, iat=NOW, **claims):
    payload = base64.urlsafe_b64encode(json.dumps({"exp": exp, "iat": iat, **claims}).encode()).rstrip(b"=")
    return f"eyJhbGciOiJub25lIn0.{payload.decode()}.sig"


def summary(activity_id=1, start=NOW - 7200, hr=112.0, duration=2736.1):
    return {"activityId": activity_id, "beginTimestamp": start * 1000, "averageHR": hr, "duration": duration,
            "startTimeGMT": "2026-01-01 00:00:00"}


class FakeServer:
    """Answers the token call and the activity search; records every call."""

    def __init__(self, activities=(), token_status=200, lifetime=86400):
        self.activities, self.token_status, self.lifetime = list(activities), token_status, lifetime
        self.calls = []

    def __call__(self, method, path, params, headers):
        self.calls.append((method, path, dict(params or {}), dict(headers)))
        if path == pa.TOKEN_PATH:
            if self.token_status != 200:
                return self.token_status, b"nope"
            return 200, jwt(NOW + self.lifetime, scope=["CONNECT_READ"]).encode()
        if path == pa.SEARCH_PATH:
            start, limit = int(params["start"]), int(params["limit"])
            return 200, json.dumps(self.activities[start:start + limit]).encode()
        return 404, b"not found"

    def token_calls(self):
        return [c for c in self.calls if c[1] == pa.TOKEN_PATH]


class KeyTest(unittest.TestCase):
    def test_the_environment_wins_over_the_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "k")
            with open(path, "w", encoding="utf-8") as f:
                f.write("from-file")
            self.assertEqual(pa.find_key({pa.KEY_ENV: " from-env \n"}, path), "from-env")
            self.assertEqual(pa.find_key({}, path), "from-file")

    def test_a_notepad_file_with_a_bom_and_a_newline_reads_clean(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "k")
            with open(path, "w", encoding="utf-8-sig") as f:
                f.write(FAKE_KEY + "\r\n")
            self.assertEqual(pa.find_key({}, path), FAKE_KEY)

    def test_no_key_or_an_empty_file_is_none(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "k")
            self.assertIsNone(pa.find_key({}, path))
            open(path, "w").close()
            self.assertIsNone(pa.find_key({}, path))

    def test_a_key_saved_with_txt_is_spotted(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "k")
            open(path + ".txt", "w").close()
            self.assertEqual(pa.misnamed_key_file(path), path + ".txt")

    def test_missing_key_explains_and_exits_2_or_quietly_0(self):
        old = pa.find_key
        pa.find_key = lambda: None
        try:
            out = io.StringIO()
            with redirect_stdout(out):
                self.assertEqual(pa.main(["token"]), pa.EXIT_NO_KEY)
            self.assertIn("Personal API key", out.getvalue())
            out = io.StringIO()
            with redirect_stdout(out):
                self.assertEqual(pa.main(["fetch", "--if-key"]), 0)
            self.assertEqual(out.getvalue(), "")
        finally:
            pa.find_key = old

    def test_the_key_is_described_never_shown(self):
        text = pa.describe_key(FAKE_KEY)
        self.assertNotIn(FAKE_KEY, text)
        self.assertIn(f"{len(FAKE_KEY)} characters", text)


class TokenTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.cache = os.path.join(self.tmp.name, "personal_api", "token.json")

    def tearDown(self):
        self.tmp.cleanup()

    def test_the_key_goes_only_in_the_token_call(self):
        server = FakeServer([summary()])
        pa.Client(FAKE_KEY, self.cache, server).search(limit=1)
        self.assertEqual(server.calls[0][3]["Authorization"], f"ApiKey {FAKE_KEY}")
        self.assertTrue(server.calls[1][3]["Authorization"].startswith("Bearer "))
        self.assertNotIn(FAKE_KEY, json.dumps(server.calls[1]))

    def test_a_token_is_cached_and_reused_while_more_than_an_hour_is_left(self):
        server = FakeServer(lifetime=2 * 3600)
        pa.get_token(FAKE_KEY, self.cache, server, now=NOW)
        pa.get_token(FAKE_KEY, self.cache, server, now=NOW + 3000)        # 1 h 10 min left
        self.assertEqual(len(server.token_calls()), 1)
        pa.get_token(FAKE_KEY, self.cache, server, now=NOW + 3700)        # 58 min left
        self.assertEqual(len(server.token_calls()), 2)

    def test_the_cache_holds_no_key(self):
        pa.get_token(FAKE_KEY, self.cache, FakeServer(), now=NOW)
        with open(self.cache, encoding="utf-8") as f:
            self.assertNotIn(FAKE_KEY, f.read())

    def test_another_key_gets_its_own_token(self):
        server = FakeServer()
        pa.get_token(FAKE_KEY, self.cache, server, now=NOW)
        pa.get_token("another-key", self.cache, server, now=NOW)
        self.assertEqual(len(server.token_calls()), 2)

    def test_a_refused_key_says_so_without_the_key(self):
        with self.assertRaises(pa.ApiError) as caught:
            pa.get_token(FAKE_KEY, self.cache, FakeServer(token_status=401), now=NOW)
        self.assertIn("refused", str(caught.exception))
        self.assertNotIn(FAKE_KEY, str(caught.exception))


class SummaryTest(unittest.TestCase):
    def test_fields_are_read_from_garmins_names(self):
        self.assertEqual(pa.api_summary(summary(7, NOW, 145.0, 3671.0)), (7, NOW, 145.0, 3671.0))

    def test_start_falls_back_to_gmt_time(self):
        s = summary()
        del s["beginTimestamp"]
        self.assertEqual(pa.api_summary(s)[1], 1767225600)       # 2026-01-01 00:00:00 UTC

    def test_a_summary_with_no_start_fails_loudly(self):
        with self.assertRaises(pa.ApiError):
            pa.api_summary({"activityId": 1, "averageHR": 100.0})

    def test_a_renamed_hr_field_fails_loudly(self):
        renamed = [{"activityId": 1, "avgHeartRate": 100.0}]
        with self.assertRaises(pa.ApiError) as caught:
            pa.check_hr_field(renamed)
        self.assertIn("avgHeartRate", str(caught.exception))

    def test_stored_summaries_load_as_start_and_average(self):
        with tempfile.TemporaryDirectory() as tmp:
            for s in (summary(1, NOW, 140.0), summary(2, NOW + 600, None)):
                with open(os.path.join(tmp, f"{s['activityId']}.json"), "w", encoding="utf-8") as f:
                    json.dump(s, f)
            self.assertEqual(pa.load_api_activities(tmp), [(NOW, 140.0), (NOW + 600, None)])
        self.assertEqual(pa.load_api_activities(os.path.join(tmp, "gone")), [])


class FetchAndWatchTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.data = self.tmp.name
        self.cache = os.path.join(self.data, "personal_api", "token.json")

    def tearDown(self):
        self.tmp.cleanup()

    def test_fetch_pages_through_the_list_and_stores_each_summary(self):
        server = FakeServer([summary(i, NOW - i * 3600) for i in range(1, 151)])
        with redirect_stdout(io.StringIO()):
            pa.cmd_fetch(pa.Client(FAKE_KEY, self.cache, server), self.data, days=28)
        stored = os.listdir(os.path.join(self.data, "personal_api", "activities"))
        self.assertEqual(len(stored), 150)
        self.assertEqual([c[2]["start"] for c in server.calls if c[1] == pa.SEARCH_PATH], [0, 100])

    def test_watch_records_the_minutes_from_the_end_to_its_arrival(self):
        server = FakeServer([summary(1, NOW - 86400)])
        clock = [NOW]

        def sleep(seconds):
            clock[0] += seconds
            if clock[0] >= NOW + 180:                 # it shows up on the third check
                server.activities.insert(0, summary(2, NOW - 3600, 120.0, 3000.0))

        with redirect_stdout(io.StringIO()):
            code = pa.cmd_watch(pa.Client(FAKE_KEY, self.cache, server), self.data,
                                clock=lambda: clock[0], sleep=sleep)
        self.assertEqual(code, 0)
        with open(os.path.join(self.data, "personal_api", "arrival.csv"), encoding="utf-8") as f:
            rows = f.read().splitlines()
        self.assertEqual(rows[0].split(","), pa.ARRIVAL_FIELDS)
        fields = dict(zip(pa.ARRIVAL_FIELDS, rows[1].split(",")))
        # Ended at NOW - 600; seen at NOW + 180.
        self.assertEqual((fields["minutes_after_end"], fields["minutes_watching"], fields["polls"]),
                         ("13.0", "3.0", "3"))

    def test_watch_gives_up_after_its_limit(self):
        server = FakeServer([summary()])
        clock = [NOW]

        def sleep(seconds):
            clock[0] += seconds

        with redirect_stdout(io.StringIO()):
            self.assertEqual(pa.cmd_watch(pa.Client(FAKE_KEY, self.cache, server), self.data, max_minutes=5,
                                          clock=lambda: clock[0], sleep=sleep), 1)


if __name__ == "__main__":
    unittest.main()
