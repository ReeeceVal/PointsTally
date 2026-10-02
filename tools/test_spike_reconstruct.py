"""Tests for spike_reconstruct.py and gen_shared.py:  py tools/test_spike_reconstruct.py"""
import io
import os
import struct
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from datetime import datetime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import spike_reconstruct as sr  # noqa: E402
import gen_shared as ss  # noqa: E402
from check_sessions import FitActivity, LogSession  # noqa: E402
from fit_session import FIT_EPOCH, RECORD, parse  # noqa: E402

T0 = int(datetime(2026, 9, 19, 7, 30, 0).timestamp())  # a Saturday, so it starts a programme week
DAY = 86400


# ---------------------------------------------------------------- builders

def recon_line(start=T0, estimator="SH-T", samples=16, avg_hr_x10=1160, duration=5474, distance=-1,
               sport=-1, max_hr=196, points=300, reason="ok", lower=1140, upper=1380):
    return (f"RECON,{start},{estimator},{samples},{avg_hr_x10},{duration},{distance},{sport},"
            f"{max_hr},{points},{reason},{lower},{upper}")


def fit(start=T0, elapsed=5474.0, avg_hr=116, sport="walk", sport_code=11, distance=None, path="a.fit"):
    return FitActivity(path, start, elapsed, avg_hr, sport, 1, sport_code, distance)


def session(start=T0, elapsed=5474, avg_hr=116, points=300, timer=5474):
    return LogSession(start, timer, elapsed, avg_hr, 592.0, 196, points, "ok", "2026-18-64", "reset",
                      None, None, None, None)


def rows_for(specs, spike_lines=None):
    """specs: [(fit kwargs, session points, recon kwargs)] -> matched rows, without FIT records."""
    activities, sessions, lines = [], [], list(spike_lines or [])
    for fit_kwargs, points, recon_kwargs in specs:
        activity = fit(**fit_kwargs)
        activities.append(activity)
        sessions.append(session(start=activity.start, elapsed=int(activity.elapsed), points=points))
        lines.append(recon_line(start=activity.start, **recon_kwargs))
    spike = sr.parse_spike_log(lines)
    return sr.match(activities, spike, sessions, want_records=False), spike


def build_fit(records, start=T0):
    """A minimal FIT file holding only record messages, to test the record decoder."""
    body = bytearray()
    # Definition message for global 20 (record) with timestamp (253, uint32) and heart_rate (3, uint8).
    body += bytes([0x40, 0x00, 0x00])            # definition header, reserved, little endian
    body += struct.pack("<H", RECORD) + bytes([2])
    body += bytes([253, 4, 0x86])                # timestamp: 4 bytes, uint32
    body += bytes([3, 1, 0x02])                  # heart_rate: 1 byte, uint8
    for offset, bpm in records:
        body += bytes([0x00])                    # data message, local type 0
        body += struct.pack("<I", start + offset - FIT_EPOCH) + bytes([bpm])
    header = bytes([12, 0x10]) + struct.pack("<H", 2178) + struct.pack("<I", len(body)) + b".FIT"
    return bytes(header) + bytes(body) + struct.pack("<H", 0)


# ---------------------------------------------------------------- log parsing

class ParseSpikeLogTest(unittest.TestCase):
    def test_recon_line_parses(self):
        log = sr.parse_spike_log([recon_line()])
        r = log.recon[0]
        self.assertEqual((r.start, r.estimator, r.samples, r.points, r.reason), (T0, "SH-T", 16, 300, "ok"))
        self.assertAlmostEqual(r.avg_hr, 116.0)
        self.assertAlmostEqual(r.lower_bpm, 114.0)
        self.assertAlmostEqual(r.upper_bpm, 138.0)

    def test_unknowns_stay_unknown(self):
        log = sr.parse_spike_log([recon_line(avg_hr_x10=-1, distance=-1, sport=-1, lower=-1, upper=-1,
                                             points=0, reason="no_hr")])
        r = log.recon[0]
        # No samples in the window is unknown, never zero (VISION principle 5).
        self.assertIsNone(r.avg_hr)
        self.assertIsNone(r.distance)
        self.assertIsNone(r.sport)
        self.assertIsNone(r.lower_bpm)
        self.assertIsNone(r.upper_bpm)

    def test_every_line_type_parses(self):
        log = sr.parse_spike_log([
            f"COMPLETED,{T0 + 5500},11,0",
            f"CATCHUP,{T0 + 9000},{T0}",
            f"UAH,{T0 + 5500},0,{T0},5474,-1,11",
            f"HRS,{T0},sh,{T0 + 60},117",
            recon_line(),
            f"BUDGET,{T0},21000,24000,1800",
            f"HRPROBE,{T0 + 9000},sh,120,{T0 - 3600},{T0 + 9000},120",
            f"STEPS,{T0 + 9000},{T0 - 27000},8123,7500,1",
            f"GLANCE,{T0 + 9100},31000",
            f"MAXHR,{T0},196,live",
            f"SKIP,{T0 - DAY},no_duration",
            f"UAHN,{T0 + 5500},8,0",
            f"HRGAPS,{T0 + 9000},sh,0,0,0,0,0,0,110,4,1,2",
            f"TRUNC,{T0},sh,800",
            f"STOREFAIL,{T0 + 10},done",
        ])
        self.assertEqual(log.completed, [(T0 + 5500, 11, 0)])
        self.assertEqual(log.catchup, [(T0 + 9000, T0)])
        self.assertEqual(log.uah, [(T0 + 5500, 0, T0, 5474, None, 11)])
        self.assertEqual(log.hrs, [(T0, "sh", T0 + 60, 117)])
        self.assertEqual((log.budget[0].peak_bytes, log.budget[0].elapsed_ms), (24000, 1800))
        self.assertEqual((log.probes[0].count, log.probes[0].median_interval), (120, 120))
        self.assertEqual((log.steps[0].steps, log.steps[0].is_today), (8123, True))
        self.assertEqual(log.glance, [(T0 + 9100, 31000)])
        self.assertEqual(log.max_hr, [(T0, 196, "live")])
        self.assertEqual(log.skipped, [(T0 - DAY, "no_duration")])
        self.assertEqual(log.history_counts, [(T0 + 5500, 8, False)])
        self.assertEqual(log.gaps[0].buckets, [0, 0, 0, 0, 0, 0, 110, 4, 1, 2])
        self.assertEqual(log.truncated, [(T0, "sh", 800)])
        self.assertEqual(log.store_failures, [(T0 + 10, "done")])

    def test_probe_columns_added_later_are_optional(self):
        """The first wear days logged seven columns; the cap and what was asked for came after.
        Both have to read, or the early probes would have to be thrown away."""
        old = sr.parse_spike_log([f"HRPROBE,{T0 + 9000},sh,400,{T0 - 3600},{T0 + 4155},60"])
        self.assertIsNone(old.probes[0].requested)
        self.assertFalse(old.probes[0].capped)
        self.assertEqual(old.probes[0].staleness, 4845)
        new = sr.parse_spike_log([f"HRPROBE,{T0 + 9000},sh,5000,{T0 - 3600},{T0 + 9000},60,86400,1"])
        self.assertEqual(new.probes[0].requested, 86400)
        self.assertTrue(new.probes[0].capped)
        self.assertEqual(new.probes[0].staleness, 0)

    def test_buffered_lines_are_unprefixed_and_deduplicated(self):
        # The same record reaching the file directly and through the Storage dump counts once.
        log = sr.parse_spike_log([recon_line(), f"DUMP,{T0},2,3", "BUF," + recon_line(),
                                  "BUF," + recon_line(start=T0 + DAY)])
        self.assertEqual(len(log.recon), 2)
        self.assertEqual(log.buffered, 2)
        self.assertEqual(log.dropped, 3)

    def test_junk_and_field_lines_are_ignored(self):
        log = sr.parse_spike_log(["", "junk", "SESSION,1,2,3,4,5,6,7,ok,2026", "RECON,short"])
        self.assertEqual(log.recon, [])


# ---------------------------------------------------------------- FIT records

class FitRecordTest(unittest.TestCase):
    def test_record_mean_hr_over_the_window(self):
        data = build_fit([(0, 100), (60, 110), (120, 120), (5000, 255)])
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "r.fit")
            with open(path, "wb") as f:
                f.write(data)
            # 255 is INVALID_HR_SAMPLE and must not drag the mean down.
            self.assertAlmostEqual(sr.record_mean_hr(path, T0, T0 + 200), 110.0)
            self.assertAlmostEqual(sr.record_mean_hr(path, T0, T0 + 60), 105.0)
            self.assertIsNone(sr.record_mean_hr(path, T0 + 6000, T0 + 7000))
            # The default parse() still yields no records, so check_sessions stays fast.
            self.assertEqual([n for n, _ in parse(path)], [])


# ---------------------------------------------------------------- matching and statistics

class MatchTest(unittest.TestCase):
    def test_matches_within_tolerance_and_computes_error(self):
        rows, _ = rows_for([({}, 300, {"avg_hr_x10": 1175})])
        row = rows[0]
        self.assertIsNotNone(row.session)
        self.assertAlmostEqual(row.error("SH-T"), 1.5)  # 117.5 reconstructed against 116 in the FIT
        self.assertTrue(row.points_match("SH-T"))
        self.assertEqual(row.trigger, "completed")

    def test_start_two_seconds_out_still_matches(self):
        activity = fit()
        spike = sr.parse_spike_log([recon_line(start=T0 + 2)])
        rows = sr.match([activity], spike, [session(start=T0 + 2)], want_records=False)
        self.assertTrue(rows[0].recon)
        self.assertIsNotNone(rows[0].session)

    def test_start_far_out_does_not_match(self):
        activity = fit()
        spike = sr.parse_spike_log([recon_line(start=T0 + 600)])
        rows = sr.match([activity], spike, [session(start=T0 + 600)], want_records=False)
        self.assertEqual(rows[0].recon, {})
        self.assertIsNone(rows[0].session)
        self.assertEqual(rows[0].trigger, "missed")

    def test_catchup_trigger_is_reported(self):
        spike = sr.parse_spike_log([recon_line(), f"CATCHUP,{T0 + 9000},{T0}"])
        rows = sr.match([fit()], spike, [session()], want_records=False)
        self.assertEqual(rows[0].trigger, "catchup")

    def test_boundary_distance_uses_the_watchs_columns(self):
        # FIT average 116, boundaries logged at 114 and 138: the nearer one is 2 bpm away.
        rows, _ = rows_for([({}, 300, {})])
        self.assertAlmostEqual(rows[0].boundary_distance("SH-T"), 2.0)

    def test_summary_counts_matches_and_errors(self):
        rows, _ = rows_for([
            ({}, 300, {"avg_hr_x10": 1160}),                       # exact
            ({"start": T0 + DAY}, 300, {"avg_hr_x10": 1180}),      # +2 bpm
            ({"start": T0 + 2 * DAY}, 100, {"avg_hr_x10": 1160}),  # points disagree
        ])
        s = sr.summarise(rows, "SH-T")
        self.assertEqual((s["n"], s["scored"], s["matched"]), (3, 3, 2))
        self.assertAlmostEqual(s["max_error"], 2.0)
        self.assertEqual(s["histogram"]["<=1"], 2)  # the two 0 bpm errors
        self.assertEqual(s["histogram"]["<=2"], 1)


class SplitTest(unittest.TestCase):
    def test_split_is_by_time_and_holds_the_tuning_count(self):
        specs = [({"start": T0 + i * DAY}, 300, {}) for i in range(12)]
        rows, _ = rows_for(specs)
        tuning, holdout = sr.split(rows, 8)
        self.assertEqual(len(tuning), 8)
        self.assertEqual(len(holdout), 4)
        self.assertEqual([r.start for r in tuning], sorted(r.start for r in tuning))
        self.assertTrue(max(r.start for r in tuning) < min(r.start for r in holdout))

    def test_only_sessions_with_field_and_recon_qualify(self):
        activity = fit()
        spike = sr.parse_spike_log([recon_line()])
        # No field SESSION line to compare against, so it can't be part of the decision.
        rows = sr.match([activity], spike, [], want_records=False)
        self.assertEqual(sr.qualifying(rows), [])


# ---------------------------------------------------------------- verdicts

class VerdictTest(unittest.TestCase):
    def holdout(self, specs):
        rows, _ = rows_for(specs)
        return rows

    def test_go_when_points_match_and_error_within_one_bpm(self):
        specs = [({"start": T0 + i * DAY}, 300, {"avg_hr_x10": 1165}) for i in range(7)]
        result, reasons, error = sr.verdict(self.holdout(specs), "SH-T", [])
        self.assertEqual(result, "GO")
        self.assertAlmostEqual(error, 0.5)
        self.assertTrue(reasons)

    def test_conditional_go_when_the_only_mismatch_is_near_a_boundary(self):
        # Six clean sessions plus one that disagrees while sitting 2 bpm from a tier boundary,
        # with the worst error also 2 bpm: inside the band, so it is a conditional go.
        specs = [({"start": T0 + i * DAY}, 300, {"avg_hr_x10": 1160}) for i in range(6)]
        specs.append(({"start": T0 + 6 * DAY}, 100, {"avg_hr_x10": 1180}))
        result, reasons, error = sr.verdict(self.holdout(specs), "SH-T", [])
        self.assertTrue(result.startswith("CONDITIONAL GO"), result)
        self.assertIn("sign-off", " ".join(reasons))
        self.assertAlmostEqual(error, 2.0)

    def test_no_go_when_a_mismatch_is_far_from_any_boundary(self):
        specs = [({"start": T0 + i * DAY}, 300, {"avg_hr_x10": 1160}) for i in range(6)]
        # Points disagree with no HR error at all, so no boundary excuses it.
        specs.append(({"start": T0 + 6 * DAY}, 100, {"avg_hr_x10": 1160}))
        result, reasons, _ = sr.verdict(self.holdout(specs), "SH-T", [])
        self.assertEqual(result, "NO-GO")
        self.assertIn("outside", " ".join(reasons))

    def test_no_go_when_the_error_exceeds_three_bpm(self):
        specs = [({"start": T0 + i * DAY}, 300, {"avg_hr_x10": 1160}) for i in range(6)]
        specs.append(({"start": T0 + 6 * DAY}, 300, {"avg_hr_x10": 1210}))  # +5 bpm
        result, reasons, error = sr.verdict(self.holdout(specs), "SH-T", [])
        self.assertEqual(result, "NO-GO")
        self.assertAlmostEqual(error, 5.0)
        self.assertIn("limit for a conditional go", " ".join(reasons))

    def test_no_go_when_an_activity_was_never_captured(self):
        specs = [({"start": T0 + i * DAY}, 300, {"avg_hr_x10": 1160}) for i in range(7)]
        rows = self.holdout(specs)
        missed = [sr.Row(fit=fit(start=T0 + 20 * DAY))]
        result, reasons, _ = sr.verdict(rows, "SH-T", missed)
        self.assertEqual(result, "NO-GO")
        self.assertIn("neither the trigger nor the catch-up captured", " ".join(reasons))

    def test_no_go_when_a_session_has_no_reconstructed_hr(self):
        specs = [({"start": T0 + i * DAY}, 300, {"avg_hr_x10": 1160}) for i in range(6)]
        specs.append(({"start": T0 + 6 * DAY}, 0, {"avg_hr_x10": -1, "points": 0, "reason": "no_hr"}))
        result, reasons, _ = sr.verdict(self.holdout(specs), "SH-T", [])
        self.assertEqual(result, "NO-GO")
        self.assertIn("no reconstructed average HR", " ".join(reasons))

    def test_too_few_holdout_sessions_is_not_a_verdict(self):
        specs = [({"start": T0 + i * DAY}, 300, {}) for i in range(3)]
        result, reasons, _ = sr.verdict(self.holdout(specs), "SH-T", [])
        self.assertEqual(result, "NOT ENOUGH DATA")
        self.assertIn("at least", " ".join(reasons))


class StepReportTest(unittest.TestCase):
    def test_nonsense_start_of_day_is_skipped_not_crashed(self):
        # The simulator reports large negative startOfDay values, which datetime.fromtimestamp
        # raises on. A day the watch can't place must be skipped and counted, not fatal.
        spike = sr.parse_spike_log([f"STEPS,{T0},{T0 - 27000},8123,7500,1",
                                    f"STEPS,{T0},-1874485696,0,5000,0"])
        text = "\n".join(sr.step_report(spike))
        self.assertIn("8123 steps", text)
        self.assertIn("unusable startOfDay", text)

    def test_days_are_grouped_into_saturday_weeks(self):
        spike = sr.parse_spike_log([f"STEPS,{T0},{T0},10500,7500,1",
                                    f"STEPS,{T0},{T0 + 7 * DAY},9000,7500,1"])
        text = "\n".join(sr.step_report(spike))
        self.assertEqual(text.count("Week from"), 2)  # a Saturday starts each programme week


class HistoryGateTest(unittest.TestCase):
    """Q11: an activity that never reaches the watch's activity history can never be rebuilt, so
    the report has to say so plainly rather than leaving a page of empty reconstructions."""

    def test_stale_history_is_called_out_against_activities_since_the_log_began(self):
        old_start = T0 - 400 * DAY
        lines = [f"UAH,{T0 - 60},0,{old_start},1585,5010,1", f"UAHN,{T0 - 60},8,0",
                 f"HRPROBE,{T0 - 60},sh,400,{T0 - 3600},{T0 - 100},60,28800,1"]
        spike = sr.parse_spike_log(lines)
        activities = [fit(start=T0, elapsed=1800.0)]
        rows = sr.match(activities, spike, [session(start=T0)], want_records=False)
        text = "\n".join(sr.history_report(rows, spike))
        self.assertIn("400.0 days old", text)
        self.assertIn("NEVER appeared in the history", text)
        self.assertIn("GATE FAILED", text)
        self.assertIn("that is all it keeps", text)  # UAHN said we did not stop asking early

    def test_an_activity_that_reaches_the_history_passes_the_gate(self):
        # A probe before the activity, so the spike was demonstrably watching when it ran.
        lines = [f"HRPROBE,{T0 - 100},sh,400,{T0 - 3600},{T0 - 100},60,86400,0",
                 f"UAH,{T0 + 2000},0,{T0},1800,3000,11", f"UAHN,{T0 + 2000},9,1"]
        spike = sr.parse_spike_log(lines)
        rows = sr.match([fit(start=T0, elapsed=1800.0)], spike, [session(start=T0)],
                        want_records=False)
        text = "\n".join(sr.history_report(rows, spike))
        self.assertIn("of those, 1 reached the history", text)
        self.assertNotIn("GATE FAILED", text)
        self.assertIn("we stopped asking", text)  # UAHN said the history had more to give

    def test_no_activity_since_the_log_began_leaves_the_gate_open(self):
        spike = sr.parse_spike_log([f"UAH,{T0},0,{T0 - 400 * DAY},1585,5010,1"])
        text = "\n".join(sr.history_report([], spike))
        self.assertIn("still open", text)
        self.assertNotIn("GATE FAILED", text)


class InstrumentationTest(unittest.TestCase):
    """Q12: the spike must be able to record its own findings, and say when it could not."""

    def test_losses_are_reported_rather_than_implied(self):
        spike = sr.parse_spike_log([f"DUMP,{T0},20,7", f"TRUNC,{T0},sh,800",
                                    f"STOREFAIL,{T0},done", f"STOREFAIL,{T0 + 1},done",
                                    "BUF," + recon_line()])
        text = "\n".join(sr.instrumentation_report(spike))
        self.assertIn("7 were dropped", text)
        self.assertIn("hit the sample cap", text)
        self.assertIn("done x2", text)

    def test_a_clean_run_says_so(self):
        text = "\n".join(sr.instrumentation_report(sr.parse_spike_log([recon_line()])))
        self.assertIn("none were dropped", text)
        self.assertIn("No Storage write threw", text)
        self.assertIn("No spike crash", text)

    def test_a_silent_stretch_is_lost_log(self):
        # The first wear week: hourly lines, then nothing for six hours.
        lines = [f"HRPROBE,{T0 + h * 3600},sh,100,{T0 - 3600},{T0},60,86400,0" for h in range(3)]
        lines.append(f"HRPROBE,{T0 + 9 * 3600},sh,100,{T0 - 3600},{T0},60,86400,0")
        text = "\n".join(sr.instrumentation_report(sr.parse_spike_log(lines)))
        self.assertIn("LOST LOG: 7.0 h", text)
        steady = sr.parse_spike_log(lines[:3])
        self.assertNotIn("LOST LOG", "\n".join(sr.instrumentation_report(steady)))

    def test_windows_abandons_and_crashes_are_read(self):
        spike = sr.parse_spike_log([f"WINDOW,{T0},sh,4800,4851,3", f"ABANDON,{T0},am,2000",
                                    f"CHUNK,{T0},sh,2000,1,30000,900"])
        self.assertEqual(spike.windows, [(T0, "sh", 4800, 4851, 3)])
        self.assertEqual(spike.abandoned, [(T0, "am", 2000)])
        self.assertEqual(spike.chunks, 1)
        crash = ["Error: 'Watchdog Tripped Error - Code Executed Too Long'",
                 "Time: 2026-09-27T18:39:17Z", "Appname: Recon Spike", "Stack: ",
                 "    Function: logProbe", "    Function: onTemporalEvent",
                 "Error: Unhandled Exception", "Appname: Other App", "    Function: x"]
        self.assertEqual(sr.parse_crash_log(crash),
                         [("2026-09-27T18:39:17Z", "Watchdog Tripped Error - Code Executed Too Long",
                           "logProbe")])

    def test_old_rebuilds_do_not_move_the_start(self):
        # A rebuild of a May 2025 history entry carries that start; the spike wasn't watching then.
        spike = sr.parse_spike_log([recon_line(start=1748352439), f"UAHN,{T0},30,0"])
        self.assertEqual(spike.first_seen(), T0)


class AnswersTest(unittest.TestCase):
    """ROADMAP #029: CONFIRM and MANUAL lines."""

    def confirm(self, kind="yes", start=T0, line=113, lo=113, hi=120, low=300, high=300):
        return f"CONFIRM,{T0 + DAY},{start},{kind},{line},{lo},{hi},1160,0,300,{low},{high},196"

    def test_the_last_answer_stands_and_a_clear_removes_it(self):
        spike = sr.parse_spike_log([self.confirm("yes"), self.confirm("no", line=118, hi=117)])
        self.assertEqual(spike.answer_for(T0).window(), "113-117 bpm")
        spike = sr.parse_spike_log([self.confirm("yes"), self.confirm("clear", line=-1)])
        self.assertIsNone(spike.answer_for(T0))
        self.assertIsNone(sr.parse_spike_log([self.confirm(start=T0 + DAY)]).answer_for(T0))

    def test_a_fit_average_outside_the_answer_is_flagged(self):
        rows, _ = rows_for([({}, 300, {})], [self.confirm(lo=113, hi=120)])
        self.assertFalse(rows[0].answer_contradicts_fit())  # FIT average 116
        rows, spike = rows_for([({}, 300, {})], [self.confirm(lo=117, hi=120)])
        self.assertTrue(rows[0].answer_contradicts_fit())
        text = "\n".join(sr.answers_report(rows, spike))
        self.assertIn("1 contradicted", text)
        self.assertIn("FIT average 116", text)

    def test_manual_entries_follow_their_edits_and_deletes(self):
        spike = sr.parse_spike_log([
            f"MANUAL,{T0},1,add,{T0},100,0",
            f"MANUAL,{T0 + 1},2,add,{T0},50,1",
            f"MANUAL,{T0 + 2},1,edit,{T0},200,0",
            f"MANUAL,{T0 + 3},2,delete,{T0},50,1",
        ])
        entries = spike.manual_entries()
        self.assertEqual([(m.id, m.points) for m in entries], [(1, 200)])
        self.assertIn("200 points", "\n".join(sr.answers_report([], spike)))

    def test_nothing_is_reported_without_answers(self):
        self.assertEqual(sr.answers_report([], sr.parse_spike_log([recon_line()])), [])


class ReportTest(unittest.TestCase):
    def render(self, specs, estimator=None, tuning_count=8):
        rows, spike = rows_for(specs)
        args = sr.argparse.Namespace(estimator=estimator, tuning_count=tuning_count)
        return "\n".join(sr.report(rows, spike, args))

    def test_no_verdict_and_no_holdout_summary_without_an_estimator(self):
        specs = [({"start": T0 + i * DAY}, 300, {}) for i in range(12)]
        text = self.render(specs)
        self.assertIn("No verdict", text)
        self.assertIn("deliberately not summarised", text)
        self.assertNotIn("GO", text.split("== Verdict")[1])

    def test_verdict_is_printed_once_an_estimator_is_named(self):
        specs = [({"start": T0 + i * DAY}, 300, {"avg_hr_x10": 1160}) for i in range(16)]
        text = self.render(specs, estimator="SH-T")
        self.assertIn("Holdout (the verdict is taken on SH-T alone)", text)
        self.assertIn("GO", text)

    def test_main_refuses_nothing_and_writes_a_report(self):
        # End to end through main(), with the logs and FIT files given explicitly.
        with tempfile.TemporaryDirectory() as tmp:
            logs = os.path.join(tmp, "logs")
            os.makedirs(logs)
            with open(os.path.join(logs, "RECONSPIKE.TXT"), "w", encoding="utf-8") as f:
                f.write(recon_line() + "\n")
            with open(os.path.join(logs, "POINTTALLY.TXT"), "w", encoding="utf-8") as f:
                f.write(f"SESSION,{T0},5474,5474,116,591,196,300,ok,2026-18-64,reset\n")
            out = io.StringIO()
            with redirect_stdout(out):
                code = sr.main(["--log", logs, "--fit", os.path.join(tmp, "none")])
            self.assertEqual(code, 0)
            self.assertIn("Session reconstruction spike report", out.getvalue())


# ---------------------------------------------------------------- the generated shared files

class SpikeSharedTest(unittest.TestCase):
    def test_annotation_goes_before_top_level_declarations(self):
        text = "import Toybox.Lang;\n\n//! Doc.\nclass Tier {\n}\n\nmodule Classifier {\n}\n"
        out = ss.annotate(text)
        self.assertIn("//! Doc.\n(:background)\nclass Tier {", out)
        self.assertIn("(:background)\nmodule Classifier {", out)

    def test_nested_and_already_annotated_declarations_are_left_alone(self):
        text = "(:background)\nmodule A {\n    class Inner {\n    }\n}\n"
        self.assertEqual(ss.annotate(text), text)

    def test_generated_copies_are_current(self):
        # The glance build regenerates them, so a stale gen/ folder only matters if it is present.
        if os.path.isdir(ss.GEN_DIR):
            self.assertEqual(ss.write(check=True), [],
                             "apps/glance/gen/shared is stale; run py tools/gen_shared.py")

    def test_every_shared_file_is_copied_with_a_banner(self):
        for name in ss.shared_files():
            text = ss.generated_text(name)
            self.assertIn("GENERATED by tools/gen_shared.py", text)
            self.assertIn("(:background)", text)


if __name__ == "__main__":
    unittest.main()
