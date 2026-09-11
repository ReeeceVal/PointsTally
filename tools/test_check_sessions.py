"""Tests for check_sessions.py:  py tools/test_check_sessions.py"""
import os
import sys
import unittest
from datetime import date, datetime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_sessions import FitActivity, LogSession, match, parse_log, week_start, week_total  # noqa: E402

T0 = int(datetime(2026, 9, 11, 14, 46, 52).timestamp())  # a Friday


def fit(start=T0, elapsed=1800.7, avg_hr=120, sport="walk"):
    return FitActivity("a.fit", start, elapsed, avg_hr, sport)


def session(start=T0, elapsed=1800, avg_hr=120, points=100):
    return LogSession(start, elapsed, elapsed, avg_hr, 650.0, 180, points, "ok", "2026")


def event(name, epoch, timer_ms=0):
    return f"EVENT,{name},{epoch},{timer_ms},{timer_ms}"


class ParseLogTest(unittest.TestCase):
    def test_skips_headers_and_duplicates(self):
        line = f"SESSION,{T0},1800,1800,-1,0,180,0,no_hr,2026"
        sessions, events = parse_log(["SESSION,start_epoch,timer_sec,elapsed_sec,avg_hr,hr_pct_x10,"
                                      "max_hr,points,reason,schema", line, line, event("start", T0), "junk"])
        self.assertEqual(len(sessions), 1)
        self.assertIsNone(sessions[0].avg_hr)
        self.assertEqual(sessions[0].hr_pct, 0)
        self.assertEqual([e.name for e in events], ["start"])


class MatchTest(unittest.TestCase):
    def test_exact_match_is_ok(self):
        rows = match([fit()], [session()], [])
        self.assertEqual([r.status for r in rows], ["OK"])

    def test_start_within_two_seconds_is_ok(self):
        rows = match([fit()], [session(start=T0 + 2)], [])
        self.assertEqual(rows[0].status, "OK")

    def test_elapsed_off_is_mismatch(self):
        rows = match([fit()], [session(elapsed=1811)], [])
        self.assertEqual(rows[0].status, "MISMATCH")
        self.assertIn("elapsed off by +10 s", rows[0].notes[0])

    def test_avg_hr_off_is_mismatch(self):
        rows = match([fit()], [session(avg_hr=119)], [])
        self.assertEqual(rows[0].status, "MISMATCH")

    def test_overlapping_session_with_wrong_start_is_mismatch_not_missing(self):
        rows = match([fit()], [session(start=T0 + 30, elapsed=1770)], [])
        self.assertEqual([r.status for r in rows], ["MISMATCH"])
        self.assertIn("start off by +30 s", rows[0].notes[0])

    def test_stop_without_reset_says_fallback_commit(self):
        _, events = parse_log([event("start", T0), event("stop", T0 + 1800, 1800000)])
        rows = match([fit()], [session(start=T0 - 86400)], events)
        missing = [r for r in rows if r.status == "MISSING"][0]
        self.assertIn("fallback commit", missing.notes[0])
        self.assertEqual(len(missing.trail), 2)

    def test_trail_ignores_neighbouring_activities_events(self):
        nxt = fit(start=T0 + 1805, elapsed=100)
        _, events = parse_log([event("start", T0 - 3600), event("reset", T0 - 5, 60000),
                               event("start", nxt.start, 600), event("reset", nxt.start + 200, 100000)])
        rows = match([fit(), nxt], [session(start=nxt.start, elapsed=100)], events)
        missing = [r for r in rows if r.status == "MISSING"][0]
        self.assertEqual(missing.trail, [])
        self.assertIn("data screens", missing.notes[0])

    def test_reset_with_zero_timer_says_race(self):
        _, events = parse_log([event("start", T0), event("stop", T0 + 1800, 1800000),
                               event("reset", T0 + 1900, 0)])
        rows = match([fit()], [session(start=T0 - 86400)], events)
        self.assertIn("race", [r for r in rows if r.status == "MISSING"][0].notes[0])

    def test_no_events_while_logging_means_field_not_on_profile(self):
        _, events = parse_log([event("start", T0 - 86400), event("start", T0 + 86400)])
        rows = match([fit()], [], events)
        self.assertIn("data screens", rows[0].notes[0])

    def test_before_the_log_starts(self):
        _, events = parse_log([event("start", T0 + 86400)])
        rows = match([fit()], [], events)
        self.assertIn("before the log starts", rows[0].notes[0])

    def test_session_without_fit_is_orphan(self):
        rows = match([fit()], [session(), session(start=T0 + 7200)], [])
        self.assertEqual([r.status for r in rows], ["OK", "ORPHAN"])
        self.assertIn("discarded", rows[1].notes[0])


class WeekTest(unittest.TestCase):
    def test_week_starts_saturday(self):
        self.assertEqual(week_start(date(2026, 9, 11)), date(2026, 9, 5))  # Friday
        self.assertEqual(week_start(date(2026, 9, 12)), date(2026, 9, 12))  # Saturday
        self.assertEqual(week_start(date(2026, 9, 6)), date(2026, 9, 5))  # Sunday

    def test_only_best_session_per_day_counts(self):
        same_day = [session(points=100), session(start=T0 + 7200, points=200)]
        next_day = [session(start=T0 + 86400, points=50)]
        self.assertEqual(week_total(same_day + next_day), 250)


if __name__ == "__main__":
    unittest.main()
