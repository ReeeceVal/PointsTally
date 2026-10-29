"""Tests for check_sessions.py:  py tools/test_check_sessions.py"""
import os
import sys
import unittest
from datetime import date, datetime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_sessions import FitActivity, LogSession, log_versions, match, parse_log, report, week_start, week_total  # noqa: E402

T0 = int(datetime(2026, 9, 11, 14, 46, 52).timestamp())  # a Friday


def fit(start=T0, elapsed=1800.7, avg_hr=120, sport="walk", sport_code=None, distance=None):
    return FitActivity("a.fit", start, elapsed, avg_hr, sport, 1, sport_code, distance)


def session(start=T0, elapsed=1800, avg_hr=120, points=100, commit=None, sport=None, distance=None):
    return LogSession(start, elapsed, elapsed, avg_hr, 650.0, 180, points, "ok", "2026", commit,
                      sport, None, distance, None)


def speed_line(sport=1, sub_sport=0, distance=5695, speed=10585):
    return (f"SESSION,{T0},1937,1939,114,581,196,100,ok_speed,2026-18-64,reset,"
            f"{sport},{sub_sport},{distance},{speed}")


def session_line(start=T0, elapsed=1800, points=100, commit=None):
    line = f"SESSION,{start},{elapsed},{elapsed},120,650,180,{points},ok,2026"
    return line + f",{commit}" if commit else line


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

    def test_line_without_commit_column_still_parses(self):
        sessions, _ = parse_log([session_line()])
        self.assertIsNone(sessions[0].commit)

    def test_stop_and_reset_lines_collapse_to_the_reset(self):
        sessions, _ = parse_log([session_line(elapsed=1700, points=50, commit="stop"),
                                 session_line(elapsed=1800, points=100, commit="reset")])
        self.assertEqual(len(sessions), 1)
        self.assertEqual(sessions[0].elapsed, 1800)
        self.assertEqual(sessions[0].points, 100)
        self.assertEqual(sessions[0].commit, "reset")

    def test_repeated_stop_lines_keep_the_last(self):
        sessions, _ = parse_log([session_line(elapsed=600, commit="stop"),
                                 session_line(elapsed=1800, commit="stop")])
        self.assertEqual([s.elapsed for s in sessions], [1800])

    def test_speed_columns_parse(self):
        s = parse_log([speed_line()])[0][0]
        self.assertEqual((s.commit, s.sport, s.sub_sport, s.distance, s.speed_mph), ("reset", 1, 0, 5695, 10585))

    def test_unknown_speed_columns_are_none(self):
        s = parse_log([speed_line(sport=-1, sub_sport=-1, distance=-1, speed=-1)])[0][0]
        self.assertEqual((s.sport, s.sub_sport, s.distance, s.speed_mph), (None, None, None, None))

    def test_line_without_speed_columns_still_parses(self):
        s = parse_log([session_line(commit="reset")])[0][0]
        self.assertEqual((s.commit, s.sport, s.distance), ("reset", None, None))

    def test_different_sessions_are_not_collapsed(self):
        sessions, _ = parse_log([session_line(commit="reset"),
                                 session_line(start=T0 + 7200, commit="reset")])
        self.assertEqual(len(sessions), 2)

    def test_version_lines_are_listed_once_and_skipped_as_sessions(self):
        lines = ["VERSION,1.0.0-b1", session_line(commit="stop"), "VERSION,1.0.0-b1",
                 session_line(commit="reset"), "VERSION,1.0.0-b2", session_line(start=T0 + 7200)]
        self.assertEqual(log_versions(lines), ["1.0.0-b1", "1.0.0-b2"])
        self.assertEqual(len(parse_log(lines)[0]), 2)
        self.assertEqual(log_versions([session_line()]), [])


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

    def test_matching_sport_and_distance_is_ok(self):
        rows = match([fit(sport_code=1, distance=5695.3)], [session(sport=1, distance=5695)], [])
        self.assertEqual(rows[0].status, "OK")

    def test_sport_off_is_mismatch(self):
        rows = match([fit(sport_code=1)], [session(sport=11)], [])
        self.assertEqual(rows[0].status, "MISMATCH")
        self.assertIn("sport log walk vs FIT run", rows[0].notes[0])

    def test_distance_within_one_percent_is_ok(self):
        rows = match([fit(distance=5000.0)], [session(distance=5040)], [])
        self.assertEqual(rows[0].status, "OK")

    def test_distance_off_is_mismatch(self):
        rows = match([fit(distance=5000.0)], [session(distance=5100)], [])
        self.assertEqual(rows[0].status, "MISMATCH")
        self.assertIn("distance off by +100 m", rows[0].notes[0])

    def test_short_distance_gets_ten_metres(self):
        rows = match([fit(distance=500.0)], [session(distance=509)], [])
        self.assertEqual(rows[0].status, "OK")

    def test_log_without_sport_or_distance_is_not_compared(self):
        rows = match([fit(sport_code=1, distance=5000.0)], [session()], [])
        self.assertEqual(rows[0].status, "OK")

    def test_overlapping_session_with_wrong_start_is_mismatch_not_missing(self):
        rows = match([fit()], [session(start=T0 + 30, elapsed=1770)], [])
        self.assertEqual([r.status for r in rows], ["MISMATCH"])
        self.assertIn("start off by +30 s", rows[0].notes[0])

    def test_stop_without_reset_and_no_session_blames_the_stop_fallback(self):
        _, events = parse_log([event("start", T0), event("stop", T0 + 1800, 1800000)])
        rows = match([fit()], [session(start=T0 - 86400)], events)
        missing = [r for r in rows if r.status == "MISSING"][0]
        self.assertIn("stop fallback didn't commit", missing.notes[0])
        self.assertEqual(len(missing.trail), 2)

    def test_session_saved_by_the_stop_fallback_is_ok_but_flagged(self):
        rows = match([fit()], [session(commit="stop")], [])
        self.assertEqual(rows[0].status, "OK")
        self.assertIn("reset callback never fired", rows[0].notes[0])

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


class ReportTest(unittest.TestCase):
    def test_speed_workout_is_reported_as_such_not_as_zero(self):
        sessions, _ = parse_log([speed_line()])
        rows = match([fit(elapsed=1939.5, avg_hr=114, sport="run", sport_code=1, distance=5695.3)], sessions, [])
        text = "\n".join(report(rows, [], 0, None, []))
        self.assertIn("speed workout: 10.6 km/h", text)
        self.assertNotIn("0 points", text)
        self.assertEqual(rows[0].status, "OK")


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
