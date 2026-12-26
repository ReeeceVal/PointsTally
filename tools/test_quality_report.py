"""Tests for quality_report.py and gen_shared.py:  py tools/test_quality_report.py"""
import io
import os
import struct
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from datetime import datetime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import quality_report as qr  # noqa: E402
import gen_shared as ss  # noqa: E402
from check_sessions import FitActivity, LogSession  # noqa: E402
from fit_session import FIT_EPOCH, RECORD, parse  # noqa: E402

T0 = int(datetime(2026, 10, 3, 7, 30, 0).timestamp())  # a Saturday, so it starts a programme week
DAY = 86400
BANDS = [(90, 3), (30, 4), (0, 5)]


# ---------------------------------------------------------------- builders

def recon_line(start=T0, estimator="SH-M", samples=60, avg_hr_x10=1409, duration=3624, distance=0,
               sport=10, max_hr=196, points=300, reason="ok", lower=1350, upper=-1, low=300, high=300,
               flags=0):
    """A RECON line as the production app writes it (16 fields)."""
    return (f"RECON,{start},{estimator},{samples},{avg_hr_x10},{duration},{distance},{sport},"
            f"{max_hr},{points},{reason},{lower},{upper},{low},{high},{flags}")


def spike_recon_line(start=T0, estimator="SH-T", avg_hr_x10=1160):
    """A RECON line as the #027 spike wrote it (13 fields, several estimators)."""
    return f"RECON,{start},{estimator},16,{avg_hr_x10},5474,-1,-1,196,300,ok,1140,1380"


def journal_line(when, first, last, evicted=0):
    return f"JOURNAL,{when},{first},{last},{evicted}"


def health_line(when=T0, last_wake=T0 - 60, trigger=0, abandons=0, store_fails=0, extra=""):
    return (f"HEALTH,{when},{last_wake},{trigger},295,5,{abandons},{store_fails},{T0},31808,30216,1396"
            + extra)


def fit(start=T0, elapsed=3625.0, avg_hr=143, sport="training", path="a.fit"):
    return FitActivity(path, start, elapsed, avg_hr, sport, 1, 10, None)


def session(start=T0, avg_hr=143, points=300):
    return LogSession(start, 3624, 3624, avg_hr, 729.0, 196, points, "ok", "2026-18-64", "reset",
                      None, None, None, None)


def rows_for(specs, extra_lines=()):
    """specs: [(fit kwargs, recon kwargs)] -> (rows, log), without FIT records."""
    activities, lines = [], list(extra_lines)
    for fit_kwargs, recon_kwargs in specs:
        activity = fit(**fit_kwargs)
        activities.append(activity)
        lines.append(recon_line(start=activity.start, **recon_kwargs))
    log = qr.parse_glance_log(lines)
    return qr.match(activities, log, [], want_records=False), log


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

class ParseGlanceLogTest(unittest.TestCase):
    def test_production_recon_line_parses(self):
        r = qr.parse_glance_log([recon_line(low=0, high=200, flags=1, points=0)]).recon[0]
        self.assertEqual((r.start, r.estimator, r.samples, r.minutes), (T0, "SH-M", 60, 60))
        self.assertAlmostEqual(r.avg_hr, 140.9)
        self.assertAlmostEqual(r.lower_bpm, 135.0)
        self.assertIsNone(r.upper_bpm)
        self.assertEqual((r.low, r.points, r.high, r.flags), (0, 0, 200, 1))

    def test_spike_lines_still_parse_and_production_wins(self):
        log = qr.parse_glance_log([spike_recon_line(estimator="SH-T"), spike_recon_line(estimator="SH-M"),
                                   spike_recon_line(estimator="AM-M")])
        self.assertEqual(len(log.recon), 3)
        self.assertIsNone(log.recon[0].low)
        self.assertEqual(log.recon_for(T0).estimator, "SH-M")

    def test_unknowns_stay_unknown(self):
        r = qr.parse_glance_log([recon_line(avg_hr_x10=-1, distance=-1, sport=-1, lower=-1, upper=-1,
                                            points=0, reason="no_hr")]).recon[0]
        # No samples in the window is unknown, never zero (VISION principle 5).
        self.assertIsNone(r.avg_hr)
        self.assertIsNone(r.distance)
        self.assertIsNone(r.sport)
        self.assertIsNone(r.lower_bpm)

    def test_every_production_line_type_parses(self):
        log = qr.parse_glance_log([
            f"COMPLETED,{T0 + 3630},10,26",
            f"STEPS,{T0},{T0 - 27000},8123",
            f"WEEK,{T0},650,600,650,50,100,50,100,50,200,50,100",
            health_line(extra=",1,2,70000"),
            journal_line(T0, 1, 12, 3),
            f"ABANDON,{T0},sh,2000",
            f"STOREFAIL,{T0 + 10},weeks",
            f"KILLED,{T0 + 20}",
        ])
        self.assertEqual(log.completed, [(T0 + 3630, 10, 26)])
        self.assertEqual(log.steps[0].steps, 8123)
        week = log.weeks[0]
        self.assertEqual((week.goal, week.low, week.high, week.days[5], week.manual), (650, 600, 650, 200, 100))
        h = log.health[0]
        self.assertEqual((h["trigger"], h["glance_peak"], h["bg_ms"]), (0, 31808, 1396))
        self.assertEqual((h["killed"], h["waiting"], h["app_peak"]), (1, 2, 70000))  # part B's columns
        self.assertEqual(log.journal[0], qr.Journal(T0, 1, 12, 3))
        self.assertEqual(log.abandoned, [(T0, 2000)])
        self.assertEqual(log.store_failures, [(T0 + 10, "weeks")])
        self.assertEqual(log.killed, [T0 + 20])

    def test_a_health_line_before_part_b_has_no_new_counters(self):
        h = qr.parse_glance_log([health_line()]).health[0]
        self.assertNotIn("killed", h)
        self.assertNotIn("version", h)

    def test_each_rebuild_gets_the_version_of_the_print_that_carried_it(self):
        log = qr.parse_glance_log([recon_line(), health_line(extra=",0,0,0,1.0.0-b1"),
                                   recon_line(start=T0 + DAY), health_line(T0 + DAY, extra=",0,0,0,1.0.0-b2"),
                                   recon_line(), health_line(T0 + DAY, extra=",0,0,0,1.0.0-b2")])
        self.assertEqual([r.version for r in log.recon], ["1.0.0-b1", "1.0.0-b2"])
        self.assertEqual(log.versions, ["1.0.0-b1", "1.0.0-b2"])
        self.assertEqual(log.health[-1]["app_peak"], 0)  # the counters still read by position
        self.assertIn("Version 1.0.0-b1, 1.0.0-b2", "\n".join(qr.health_report(log, {})))

    def test_buffered_and_reprinted_lines_count_once_but_prints_are_kept(self):
        log = qr.parse_glance_log([recon_line(), "BUF," + recon_line(), recon_line(),
                                   health_line(), journal_line(T0, 1, 1), health_line(), journal_line(T0, 1, 1)])
        self.assertEqual(len(log.recon), 1)
        self.assertEqual(len(log.journal), 2)
        self.assertEqual(len(log.health), 2)

    def test_junk_and_field_lines_are_ignored(self):
        log = qr.parse_glance_log(["", "junk", "SESSION,1,2,3,4,5,6,7,ok,2026", "RECON,short",
                                   "HRPROBE,1,sh,1,2,3,60"])
        self.assertEqual(log.recon, [])

    def test_crashes_are_matched_by_file_name_not_the_shared_app_name(self):
        crash = ["Error: 'Watchdog Tripped Error - Code Executed Too Long'",
                 "Time: 2026-10-01T15:50:27Z", "Filename: ReconSpike", "Appname: PointTally",
                 "    Function: bucketFor", "    Function: add",
                 "Error: Unhandled Exception", "Time: 2026-10-02T10:00:00Z", "Filename: PointTally",
                 "Appname: PointTally", "    Function: compute"]
        self.assertEqual(qr.parse_crash_log(crash),
                         [("2026-10-01T15:50:27Z", "Watchdog Tripped Error - Code Executed Too Long",
                           "bucketFor")])

    def test_log_files_are_the_glance_apps_bak_first(self):
        with tempfile.TemporaryDirectory() as tmp:
            for name in ("ReconSpike.TXT", "ReconSpike.BAK", "TALLY.TXT", "PointTally.TXT", "TALLYWIDGET.TXT"):
                open(os.path.join(tmp, name), "w").close()
            names = [os.path.basename(p) for p in qr.app_log_files([tmp])]
            self.assertEqual(names, ["ReconSpike.BAK", "ReconSpike.TXT", "TALLY.TXT"])
            self.assertEqual([os.path.basename(p) for p in qr.app_log_files([tmp], "widget")],
                             ["TALLYWIDGET.TXT"])

    def test_the_app_is_the_widget_only_when_its_log_is_alone(self):
        with tempfile.TemporaryDirectory() as tmp:
            open(os.path.join(tmp, "TallyWidget.TXT"), "w").close()
            open(os.path.join(tmp, "CIQ_LOG.YML"), "w").close()
            self.assertEqual(qr.detect_app([tmp]), "widget")
            open(os.path.join(tmp, "TALLY.TXT"), "w").close()
            self.assertEqual(qr.detect_app([tmp]), "glance")

    def test_a_log_given_by_name_says_whose_it_is(self):
        with tempfile.TemporaryDirectory() as tmp:
            widget, glance = os.path.join(tmp, "TALLYWIDGET.TXT"), os.path.join(tmp, "ReconSpike.TXT")
            for path in widget, glance:
                open(path, "w").close()
            self.assertEqual(qr.detect_app([widget]), "widget")
            self.assertEqual(qr.detect_app([glance]), "glance")
            self.assertEqual(qr.detect_app([widget, glance]), "glance")

    def write(self, folder, name, lines=()):
        with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
            f.write("".join(line + "\n" for line in lines))

    def test_a_store_installs_log_is_its_own_copy(self):
        with tempfile.TemporaryDirectory() as tmp:
            for name in ("ReconSpike.TXT", "TALLYSTORE_GBQA5923.TXT", "TALLYSTORE_GBQA5923.BAK", "TALLY.TXT"):
                self.write(tmp, name)
            sources = qr.log_sources([tmp])
            self.assertEqual([os.path.basename(p) for p in sources["dev"]], ["ReconSpike.TXT", "TALLY.TXT"])
            self.assertEqual([os.path.basename(p) for p in sources["GBQA5923"]],
                             ["TALLYSTORE_GBQA5923.BAK", "TALLYSTORE_GBQA5923.TXT"])
            self.assertEqual(qr.detect_app([os.path.join(tmp, "TALLYSTORE_GBQA5923.TXT")]), "glance")

    def test_weekly_points_log_is_never_picked(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.write(tmp, "TALLYSTORE_GBQA5923.TXT", [health_line()])
            self.write(tmp, "TALLYSTORE_GCN75625.TXT", ["OPEN,2000000000,1.0.3+api.3f2a9c1", "2000000000,SYNC,app,ok,200,1,4,1"])
            self.assertEqual(qr.choose_source(qr.log_sources([tmp])), "GBQA5923")

    def test_the_store_installs_log_is_read_once_it_has_lines(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.write(tmp, "ReconSpike.TXT", [health_line()])
            self.write(tmp, "TALLYSTORE_GBQA5923.TXT", [""])  # as the pull makes it: one newline
            self.assertEqual(qr.choose_source(qr.log_sources([tmp])), "dev")
            self.assertEqual(qr.choose_source(qr.log_sources([tmp]), "store"), "GBQA5923")
            self.write(tmp, "TALLYSTORE_GBQA5923.TXT", [health_line()])
            self.assertEqual(qr.choose_source(qr.log_sources([tmp])), "GBQA5923")
            self.assertEqual(qr.choose_source(qr.log_sources([tmp]), "dev"), "dev")
            # The dev build was the kit copy before dev-channel, and --source still takes that.
            self.assertEqual(qr.choose_source(qr.log_sources([tmp]), "kit"), "dev")
            self.assertEqual(qr.choose_source(qr.log_sources([tmp]), "Dev"), "dev")

    # dev-channel: pull_watch.ps1 saves the dev build's log as TALLYDEV_<its name on the watch>.
    def test_the_dev_builds_log_is_found_by_its_prefix(self):
        with tempfile.TemporaryDirectory() as tmp:
            for name in ("TALLYDEV_RECONSPIKE.TXT", "TALLYDEV_TALLY.TXT", "TALLYDEV_RECONSPIKE.BAK",
                         "TALLYSTORE_GBQA5923.TXT", "TALLYWIDGET.TXT", "TALLYAPI.TXT", "POINTTALLY.TXT"):
                self.write(tmp, name)
            sources = qr.log_sources([tmp])
            self.assertEqual([os.path.basename(p) for p in sources["dev"]],
                             ["TALLYDEV_RECONSPIKE.BAK", "TALLYDEV_RECONSPIKE.TXT", "TALLYDEV_TALLY.TXT"])
            self.assertEqual(sorted(sources), ["GBQA5923", "dev"])

    def test_builds_txt_names_the_build_of_every_log(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.write(tmp, "TALLYDEV_ReconSpike.TXT", [health_line() + ",1.0.1+dev.3f2a9c1"])
            self.write(tmp, "TALLYDEV_TALLY.TXT", [health_line()])
            self.write(tmp, "TALLYSTORE_GBQA5923.TXT", [health_line() + ",1.0.1-b5+beta"])
            self.write(tmp, "TALLYSTORE_HXYZ1234.TXT", [health_line() + ",1.0.0"])
            self.write(tmp, "POINTTALLY.TXT", ["SESSION,1"])
            self.write(tmp, "GC3G3903.TXT", [""])
            self.write(tmp, "CIQ_LOG.YML", ["x"])
            text = qr.write_builds(tmp)
            with open(os.path.join(tmp, "BUILDS.txt"), encoding="utf-8") as f:
                self.assertEqual(f.read(), text)
        rows = {line.split()[0]: line for line in text.splitlines()[4:] if line.endswith((".TXT", "-")) or "+" in line
                or line[:1].isupper() and ".TXT" in line}
        self.assertEqual(sorted(rows), ["GC3G3903.TXT", "POINTTALLY.TXT", "TALLYDEV_ReconSpike.TXT", "TALLYDEV_TALLY.TXT",
                                        "TALLYSTORE_GBQA5923.TXT", "TALLYSTORE_HXYZ1234.TXT"])
        self.assertIn("not matched to an app", rows["GC3G3903.TXT"])
        self.assertEqual(qr.build_of("GC3K1411.TXT", "1.0.0-b7"), "glance app, install not found")
        self.assertIn("the data field", rows["POINTTALLY.TXT"])
        self.assertRegex(rows["TALLYDEV_ReconSpike.TXT"], r"ReconSpike\.TXT\s+dev\s.*1\.0\.1\+dev\.3f2a9c1$")
        self.assertRegex(rows["TALLYDEV_TALLY.TXT"], r"TALLY\.TXT\s+dev\s+2026-\S+ \S+\s+-$")
        self.assertRegex(rows["TALLYSTORE_GBQA5923.TXT"], r"GBQA5923\.TXT\s+store beta\s")
        self.assertIn("store (its build not logged yet)", rows["TALLYSTORE_HXYZ1234.TXT"])

    def test_an_old_pulls_api_log_is_not_a_store_install(self):
        # Pulls before dev-channel saved the API test build's log as if a store install's.
        self.assertIsNone(qr.store_name("TALLYSTORE_TallyApi.TXT"))
        self.assertEqual(qr.log_owner("TALLYSTORE_TallyApi.TXT"), "api")
        with tempfile.TemporaryDirectory() as tmp:
            self.write(tmp, "TALLYSTORE_TallyApi.TXT")
            self.assertEqual(list(qr.log_sources([tmp], "api")), ["dev"])
            self.assertEqual(qr.log_sources([tmp]), {})
        self.assertEqual(qr.store_name("TALLYSTORE_GC460442.TXT"), "GC460442")

    def test_the_build_is_split_off_the_version(self):
        self.assertEqual(qr.split_version("1.0.1+dev.3f2a9c1"), ("1.0.1", "dev"))
        self.assertEqual(qr.split_version("1.0.1+dev.3f2a9c1-dirty"), ("1.0.1", "dev"))
        self.assertEqual(qr.split_version("1.0.1-b5+beta"), ("1.0.1-b5", "beta"))
        self.assertEqual(qr.split_version("1.0.1+release"), ("1.0.1", "release"))
        self.assertEqual(qr.split_version("1.0.1"), ("1.0.1", None))
        self.assertEqual(qr.split_version("12"), ("12", None))

    def test_a_health_line_keeps_its_version_and_names_its_build(self):
        log = qr.parse_glance_log([health_line() + ",1.0.1+beta"])
        self.assertEqual((log.versions, log.builds), (["1.0.1"], ["beta"]))
        self.assertEqual(qr.build_name("GBQA5923", log), "the store install GBQA5923 (beta)")
        self.assertEqual(qr.build_name("GBQA5923"), "the store install GBQA5923")
        self.assertEqual(qr.build_name("dev", log), "the dev build")

    def test_of_two_store_installs_the_one_written_to_last_is_read(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.write(tmp, "TALLYSTORE_GBQA5923.TXT", [f"HEALTH,{T0 + DAY},1"])
            self.write(tmp, "TALLYSTORE_HXYZ1234.TXT", [f"HEALTH,{T0},1"])
            self.assertEqual(qr.choose_source(qr.log_sources([tmp])), "GBQA5923")
            self.assertEqual(qr.choose_source(qr.log_sources([tmp]), "hxyz1234"), "HXYZ1234")

    def test_store_crashes_are_matched_by_its_generated_name(self):
        crash = ["Error: Out Of Memory Error", "Time: 2026-11-29T08:00:00Z", "Filename: GBQA5923",
                 "Appname: PointTally", "    Function: onUpdate"]
        self.assertEqual(len(qr.parse_crash_log(crash, ("GBQA5923",), ())), 1)
        self.assertEqual(qr.parse_crash_log(crash), [])

    def test_widget_crashes_are_matched_by_its_file_name(self):
        crash = ["Error: Out Of Memory Error", "Time: 2026-10-29T08:00:00Z", "Filename: TallyWidget",
                 "Appname: PointTally Widget", "    Function: onUpdate"]
        app = qr.APPS["widget"]
        self.assertEqual(len(qr.parse_crash_log(crash, app["files"], app["crash_apps"])), 1)
        self.assertEqual(qr.parse_crash_log(crash), [])


# ---------------------------------------------------------------- bands

class BandsTest(unittest.TestCase):
    def test_bands_are_read_from_points_config(self):
        bands = qr.read_bands()
        self.assertEqual(bands[0][0], max(f for f, _ in bands))  # longest first
        self.assertEqual(bands[-1][0], 0)

    def test_a_band_is_scaled_and_rounded_up(self):
        glance = qr.read_bands()
        scaled = qr.read_bands(percent=140)
        self.assertEqual([f for f, _ in scaled], [f for f, _ in glance])
        self.assertEqual([b for _, b in scaled], [-(-b * 140 // 100) for _, b in glance])

    def test_each_apps_band_percent_is_read_from_its_traits(self):
        # The widget's value is provisional (#052), so only its direction is pinned here.
        self.assertEqual(qr.band_percent("glance"), 100)
        self.assertGreater(qr.band_percent("widget"), 100)

    def test_band_lookup_and_labels(self):
        self.assertEqual([qr.band_for(m, BANDS) for m in (18, 30, 89, 90, 145)], [5, 4, 4, 3, 3])
        self.assertEqual([qr.bucket_label(f, BANDS) for f in (0, 30, 90)],
                         ["under 30 min", "30-89 min", "90+ min"])


# ---------------------------------------------------------------- FIT records

class FitRecordTest(unittest.TestCase):
    def test_record_mean_hr_over_the_window(self):
        data = build_fit([(0, 100), (60, 110), (120, 120), (5000, 255)])
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "r.fit")
            with open(path, "wb") as f:
                f.write(data)
            # 255 is INVALID_HR_SAMPLE and must not drag the mean down.
            self.assertAlmostEqual(qr.record_mean_hr(path, T0, T0 + 200), 110.0)
            self.assertAlmostEqual(qr.record_mean_hr(path, T0, T0 + 60), 105.0)
            self.assertIsNone(qr.record_mean_hr(path, T0 + 6000, T0 + 7000))
            # The default parse() still yields no records, so check_sessions stays fast.
            self.assertEqual([n for n, _ in parse(path)], [])


# ---------------------------------------------------------------- matching

class MatchTest(unittest.TestCase):
    def test_error_is_against_the_watchs_own_average(self):
        rows, _ = rows_for([({"avg_hr": 152}, {"avg_hr_x10": 1476})])
        self.assertAlmostEqual(rows[0].error(), -4.4)

    def test_start_two_seconds_out_matches_and_far_out_does_not(self):
        log = qr.parse_glance_log([recon_line(start=T0 + 2)])
        self.assertIsNotNone(qr.match([fit()], log, [], want_records=False)[0].recon)
        log = qr.parse_glance_log([recon_line(start=T0 + 600)])
        self.assertIsNone(qr.match([fit()], log, [], want_records=False)[0].recon)

    def test_field_session_and_completed_latency_are_attached(self):
        log = qr.parse_glance_log([recon_line(), f"COMPLETED,{T0 + 3625 + 4},10,26"])
        row = qr.match([fit()], log, [session()], want_records=False)[0]
        self.assertEqual(row.session.points, 300)
        self.assertEqual(row.latency, 4)

    def test_fit_scores_from_the_logged_boundaries(self):
        # Boundaries at 135 (drop) and 155 (rise): 152 scores the same, 135 lower, 155 higher.
        scores = []
        for avg in (152, 135, 155):
            rows, _ = rows_for([({"avg_hr": avg}, {"avg_hr_x10": 1476, "lower": 1350, "upper": 1550})])
            scores.append(rows[0].fit_scores())
        self.assertEqual(scores, ["same", "lower", "higher"])
        rows, _ = rows_for([({"avg_hr": None}, {})])
        self.assertIsNone(rows[0].fit_scores())


# ---------------------------------------------------------------- the ledger

class LedgerTest(unittest.TestCase):
    def test_two_overlapping_pulls_give_one_row_per_session(self):
        first, _ = rows_for([({}, {}), ({"start": T0 + DAY}, {})])
        ledger = qr.update_ledger({}, first, BANDS, "2026-10-11")
        second, _ = rows_for([({"start": T0 + DAY}, {}), ({"start": T0 + 2 * DAY}, {})])
        ledger = qr.update_ledger(ledger, second, BANDS, "2026-10-18")
        self.assertEqual(sorted(ledger), [T0, T0 + DAY, T0 + 2 * DAY])
        self.assertEqual(ledger[T0]["last_seen"], "2026-10-11")         # rotated out, kept
        self.assertEqual(ledger[T0 + DAY]["first_seen"], "2026-10-11")  # seen twice
        self.assertEqual(ledger[T0 + DAY]["last_seen"], "2026-10-18")

    def test_an_empty_value_never_overwrites_a_known_one(self):
        first, _ = rows_for([({}, {})])
        ledger = qr.update_ledger({}, first, BANDS, "2026-10-11")
        later, _ = rows_for([({"avg_hr": None}, {})])
        ledger = qr.update_ledger(ledger, later, BANDS, "2026-10-18")
        self.assertEqual(ledger[T0]["fit_avg"], "143")

    def test_the_ledger_round_trips_through_csv(self):
        rows, _ = rows_for([({"avg_hr": 152}, {"avg_hr_x10": 1476, "duration": 1851})])
        ledger = qr.update_ledger({}, rows, BANDS, "2026-10-11")
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "q", "sessions.csv")
            qr.write_ledger(path, ledger)
            back = qr.read_ledger(path)
        self.assertEqual(back[T0]["error"], "-4.4")
        self.assertEqual((back[T0]["band"], back[T0]["inside_band"]), ("4", "no"))
        self.assertEqual(back[T0]["app"], "glance")

    def test_a_row_keeps_the_version_that_first_rebuilt_it(self):
        rows, _ = rows_for([({}, {})])
        rows[0].recon.version = "1.0.0-b1"
        ledger = qr.update_ledger({}, rows, BANDS, "2026-10-29")
        rows[0].recon.version = "1.0.0-b2"
        ledger = qr.update_ledger(ledger, rows, BANDS, "2026-11-05")
        self.assertEqual(ledger[T0]["version"], "1.0.0-b1")

    def test_rows_are_labelled_with_the_app_that_rebuilt_them(self):
        rows, _ = rows_for([({}, {})])
        ledger = qr.update_ledger({}, rows, BANDS, "2026-10-29", "widget")
        self.assertEqual(ledger[T0]["app"], "widget")


class PersonalApiTest(unittest.TestCase):
    """ROADMAP personal-api: the API's average HR beside the FIT file's, from stored summaries."""

    def api_rows(self, api):
        activities = [fit(), fit(start=T0 + DAY, avg_hr=150)]
        log = qr.parse_glance_log([recon_line(start=a.start) for a in activities])
        return qr.match(activities, log, [], want_records=False, api=api)

    def test_api_average_is_matched_by_start_within_two_seconds(self):
        rows = self.api_rows([(T0 + 2, 143.0), (T0 + DAY + 3, 150.0)])
        self.assertEqual(rows[0].api_avg, 143.0)
        self.assertIsNone(rows[1].api_avg)            # 3 s out: another activity
        self.assertEqual(rows[0].api_error(), 0)

    def test_api_average_goes_in_the_ledger_written_as_fit_averages_are(self):
        rows = self.api_rows([(T0, 143.0), (T0 + DAY, 151.5)])
        ledger = qr.update_ledger({}, rows, BANDS, "2026-11-05")
        self.assertEqual((ledger[T0]["api_avg"], ledger[T0 + DAY]["api_avg"]), ("143", "151.5"))
        self.assertEqual(qr.LEDGER_FIELDS[-2:], ["api_avg", "channel"])   # appended, so old ledgers load

    def test_the_ledger_says_which_build_each_row_came_from(self):
        rows = self.api_rows([(T0, 143.0)])
        self.assertEqual(qr.update_ledger({}, rows, BANDS, "2026-12-07", channel="dev")[T0]["channel"], "dev")
        self.assertEqual(qr.update_ledger({}, rows, BANDS, "2026-12-07")[T0]["channel"], "")

    def test_another_builds_rebuild_never_blends_into_an_entry(self):
        # The dev build and the store beta both rebuild the same activity, under the same start.
        beta = qr.update_ledger({}, self.api_rows([(T0, 143.0)]), BANDS, "2026-12-07", channel="beta")
        kept = dict(beta[T0])
        qr.update_ledger(beta, self.api_rows([(T0, 139.0)]), BANDS, "2026-12-08", channel="dev")
        self.assertEqual(beta[T0], kept)
        # A store log that names no build yet, and an entry from before dev-channel, still update.
        store = qr.update_ledger({}, self.api_rows([(T0, 143.0)]), BANDS, "2026-12-07", channel="store")
        qr.update_ledger(store, self.api_rows([(T0, 139.0)]), BANDS, "2026-12-08", channel="beta")
        self.assertEqual((store[T0]["channel"], store[T0]["last_seen"]), ("beta", "2026-12-08"))
        old = qr.update_ledger({}, self.api_rows([(T0, 143.0)]), BANDS, "2026-12-07")
        qr.update_ledger(old, self.api_rows([(T0, 139.0)]), BANDS, "2026-12-08", channel="dev")
        self.assertEqual(old[T0]["channel"], "dev")
        self.assertFalse(qr.same_build("beta", "release"))
        self.assertFalse(qr.same_build("store", "dev"))

    def test_an_old_ledger_without_the_column_loads_and_is_filled(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "sessions.csv")
            with open(path, "w", encoding="utf-8", newline="") as f:
                f.write("start,fit_avg\n" f"{T0},143\n")
            ledger = qr.fill_api(qr.read_ledger(path), [(T0 + 1, 143.0)])
        self.assertEqual(ledger[T0]["api_avg"], "143")

    def test_report_counts_exact_matches_and_lists_the_rest(self):
        rows = self.api_rows([(T0, 143.0), (T0 + DAY, 152.0)])
        ledger = qr.update_ledger({}, rows, BANDS, "2026-11-05")
        text = "\n".join(qr.api_report(ledger, rows))
        self.assertIn("Ledger: 1 of 2 rebuilt sessions match", text)
        self.assertIn("This pull: 1 of 2 FIT files", text)
        self.assertIn("API 152, FIT 150 (+2)", text)
        self.assertIn("API 152 (+2 vs FIT)", "\n".join(qr.session_block(rows[1], BANDS)))

    def test_no_api_data_adds_nothing(self):
        rows = self.api_rows([])
        self.assertEqual(qr.api_report(qr.update_ledger({}, rows, BANDS, "2026-11-05"), rows), [])
        self.assertEqual(qr.update_ledger({}, rows, BANDS, "2026-11-05")[T0]["api_avg"], "")


class CalibrationTest(unittest.TestCase):
    def ledger(self, errors_by_minutes):
        """{start: entry} from [(minutes, error)]."""
        return {T0 + i: {"minutes": str(m), "error": f"{e:.1f}"} for i, (m, e) in enumerate(errors_by_minutes)}

    def test_table_per_bucket(self):
        ledger = self.ledger([(30, -4.4), (60, -2.1), (145, -1.1), (20, 1.0)])
        rows = {r[0]: r for r in qr.calibration_rows(ledger, BANDS)}
        self.assertEqual(rows[30][1:3], (2, -3.25))
        self.assertAlmostEqual(rows[30][3], 4.4)
        self.assertEqual((rows[30][4], rows[30][5], rows[30][6]), (1, 4, 5))  # 1 of 2 covered; needs 5
        self.assertEqual(rows[0][6], 1)  # an exact 1.0 needs 1, not 2

    def test_outside_the_band_says_review_now(self):
        text = "\n".join(qr.calibration_report(self.ledger([(30, -4.4)]), BANDS))
        self.assertIn("OUTSIDE the +/-4 band", text)

    def test_recommends_only_at_the_evidence_bar(self):
        few = "\n".join(qr.calibration_report(self.ledger([(60, -2.0)] * 9), BANDS))
        self.assertIn("1 more session(s) before revisiting D-036", few)
        enough = "\n".join(qr.calibration_report(self.ledger([(60, -2.0)] * 10), BANDS))
        self.assertIn("enough to revisit D-036: recommend +/-3 (now +/-4)", enough)
        same = "\n".join(qr.calibration_report(self.ledger([(60, -3.0)] * 10), BANDS))
        self.assertIn("keep it", same)

    def test_each_app_is_calibrated_apart(self):
        ledger = self.ledger([(60, -2.0), (60, -1.0)])
        ledger[T0 + 9] = {"minutes": "60", "error": "-6.0", "app": "widget"}  # older rows have no app
        glance = {r[0]: r for r in qr.calibration_rows(qr.app_entries(ledger, "glance"), BANDS)}
        widget = {r[0]: r for r in qr.calibration_rows(qr.app_entries(ledger, "widget"), BANDS)}
        self.assertEqual((glance[30][1], widget[30][1]), (2, 1))
        self.assertIn("(1 sessions from PointTally Widget)", "\n".join(qr.calibration_report(ledger, BANDS, "widget")))
        self.assertIn("(2 sessions from the glance app)", "\n".join(qr.calibration_report(ledger, BANDS)))

    def test_the_header_and_capture_count_only_the_apps_own_rows(self):
        log = qr.parse_glance_log([f"STEPS,{T0 - 60},{T0 - 27000},100"])
        rows = qr.match([fit()], log, [], want_records=False)
        ledger = {T0: {"start": str(T0), "app": "glance"}}  # another app's session at the same time
        text = "\n".join(qr.report(rows, log, ledger, BANDS, {}, "widget"))
        self.assertIn("0 in the ledger", text)
        self.assertNotIn("in the ledger from earlier pulls 1", text)

    def test_bias_is_reported_not_corrected(self):
        text = "\n".join(qr.calibration_report(self.ledger([(60, -2.0), (60, -1.0), (60, 1.0)]), BANDS))
        self.assertIn("Overall bias -0.7 bpm; 2 of 3 read low", text)


# ---------------------------------------------------------------- capture

class CaptureTest(unittest.TestCase):
    def test_an_activity_with_no_rebuild_is_reported(self):
        log = qr.parse_glance_log([f"STEPS,{T0 - 60},{T0 - 27000},100", recon_line()])
        rows = qr.match([fit(), fit(start=T0 + DAY)], log, [], want_records=False)
        text = "\n".join(qr.capture_report(rows, log, {}))
        self.assertIn("NOT REBUILT 1", text)
        self.assertIn("NOT REBUILT:", text)

    def test_a_rebuild_from_an_earlier_pull_is_not_missing(self):
        log = qr.parse_glance_log([f"STEPS,{T0 - 60},{T0 - 27000},100"])
        rows = qr.match([fit()], log, [], want_records=False)
        text = "\n".join(qr.capture_report(rows, log, {T0: {"start": str(T0)}}))
        self.assertIn("in the ledger from earlier pulls 1", text)
        self.assertIn("none missed", text)


# ---------------------------------------------------------------- health and the journal

class JournalTest(unittest.TestCase):
    def test_the_11_oct_pattern_is_continuous(self):
        # The prints on the 11 Oct pull: 1-12, 13, 14, 15-18, ... 46-49, with nothing between.
        spans = [(1, 12), (13, 13), (14, 14), (15, 18), (19, 19), (20, 20), (21, 23), (24, 27), (28, 28)]
        journal = [qr.Journal(T0 + i * 3600, a, b, 0) for i, (a, b) in enumerate(spans)]
        self.assertEqual(qr.journal_breaks(journal), [])

    def test_quiet_hours_are_not_lost_log(self):
        # Three days apart, but the sequence carries on: nothing was lost.
        journal = [qr.Journal(T0, 1, 5, 0), qr.Journal(T0 + 3 * DAY, 6, 9, 0)]
        self.assertEqual(qr.journal_breaks(journal), [])

    def test_a_sequence_break_is_lost_log(self):
        journal = [qr.Journal(T0, 1, 5, 0), qr.Journal(T0 + DAY, 9, 12, 0)]
        self.assertEqual(qr.journal_breaks(journal), [(6, 8, T0 + DAY)])

    def test_a_write_log_reprint_is_not_a_break(self):
        journal = [qr.Journal(T0, 1, 5, 0), qr.Journal(T0 + 60, 1, 5, 0), qr.Journal(T0 + 120, 6, 6, 0)]
        self.assertEqual(qr.journal_breaks(journal), [])

    def test_lines_lost_between_pulls_show_through_the_state(self):
        journal = [qr.Journal(T0, 60, 70, 0)]
        self.assertEqual(qr.journal_breaks(journal, previous_last=49), [(50, 59, T0)])
        self.assertEqual(qr.journal_breaks(journal, previous_last=65), [])

    def test_health_report_on_a_clean_log(self):
        log = qr.parse_glance_log([health_line(), journal_line(T0, 1, 12), journal_line(T0 + 60, 13, 14)])
        text = "\n".join(qr.health_report(log, {}))
        self.assertIn("after an activity", text)
        self.assertIn("Problems: none (0 given up as unknown, 0 Storage failures)", text)
        self.assertIn("glance 31.1 of 64 KB (49%)", text)
        self.assertIn("0 break(s), 0 evicted", text)
        self.assertNotIn("LOST LOG", text)
        self.assertIn("No crash", text)

    def test_health_report_flags_problems_breaks_and_evictions(self):
        log = qr.parse_glance_log([health_line(abandons=1, extra=",2,0,0"), journal_line(T0, 1, 5, 4),
                                   journal_line(T0 + 60, 9, 9, 4)])
        text = "\n".join(qr.health_report(log, {"journal_evicted": 1}))
        self.assertIn("Problems: YES (1 given up as unknown, 0 Storage failures, 2 killed wakes)", text)
        self.assertIn("LOST LOG: lines 6-8", text)
        self.assertIn("EVICTED: 3 line(s)", text)

    def test_health_report_gives_the_history_length_and_a_cut_short_walk(self):
        ok = qr.parse_glance_log([health_line(extra=",0,0,0,183,1.0.0")])
        self.assertEqual(ok.health[0]["history"], 183)
        self.assertIn("Activity history: 183 entries", "\n".join(qr.health_report(ok, {})))
        cut = qr.parse_glance_log([health_line(extra=f",0,0,0,{qr.MAX_HISTORY_WALK + 1},1.0.0")])
        self.assertIn("HISTORY CUT SHORT", "\n".join(qr.health_report(cut, {})))
        # A line from before the counter: the version isn't read as a history length.
        old = qr.parse_glance_log([health_line(extra=",0,0,0,1.0.0")])
        self.assertNotIn("Activity history", "\n".join(qr.health_report(old, {})))
        # HISTCAP,<now>,<walked>: its first field is a time, not a count.
        self.assertEqual(qr.parse_glance_log([f"HISTCAP,{T0},400"]).whens, [T0])

    def test_state_carries_the_last_line_and_resets_with_the_journal(self):
        log = qr.parse_glance_log([journal_line(T0, 1, 12, 2)])
        self.assertEqual(qr.next_state({"journal_last": 80}, log), {"journal_last": 12, "journal_evicted": 2})
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "state.txt")
            qr.write_state(path, {"journal_last": 12})
            self.assertEqual(qr.read_state(path), {"journal_last": 12})

    def test_each_copy_keeps_its_own_journal_state(self):
        log = qr.parse_glance_log([journal_line(T0, 1, 12, 2)])
        state = qr.next_state({"journal_last": 80}, log, "GBQA5923")
        self.assertEqual(state, {"journal_last": 80, "journal_last_GBQA5923": 12, "journal_evicted_GBQA5923": 2})
        self.assertEqual(qr.source_state(state, "GBQA5923"), {"journal_last": 12, "journal_evicted": 2})
        self.assertEqual(qr.source_state(state), {"journal_last": 80})
        # The store install's first lines aren't a break after the kit copy's line 80.
        self.assertNotIn("LOST LOG", "\n".join(qr.health_report(log, qr.source_state({"journal_last": 80}, "GBQA5923"))))


# ---------------------------------------------------------------- the rest of the report

class AnswersTest(unittest.TestCase):
    def confirm(self, kind="yes", start=T0, line=116, lo=116, hi=123, low=200, high=200):
        return f"CONFIRM,{T0 + DAY},{start},{kind},{line},{lo},{hi},1188,0,200,{low},{high},196"

    def test_the_last_answer_stands_and_a_clear_removes_it(self):
        log = qr.parse_glance_log([self.confirm("yes"), self.confirm("no", line=120, hi=119)])
        self.assertEqual(log.answer_for(T0).window(), "116-119 bpm")
        log = qr.parse_glance_log([self.confirm("yes"), self.confirm("clear", line=-1)])
        self.assertIsNone(log.answer_for(T0))

    def test_a_fit_average_outside_the_answer_is_flagged(self):
        rows, log = rows_for([({"avg_hr": 121}, {})], [self.confirm(lo=116, hi=123)])
        self.assertFalse(rows[0].answer_contradicts_fit())
        rows, log = rows_for([({"avg_hr": 114}, {})], [self.confirm(lo=116, hi=123)])
        self.assertTrue(rows[0].answer_contradicts_fit())
        self.assertIn("1 contradicted", "\n".join(qr.answers_report(rows, log)))

    def test_manual_entries_follow_their_edits_and_deletes(self):
        log = qr.parse_glance_log([f"MANUAL,{T0},1,add,{T0},100,0", f"MANUAL,{T0 + 1},2,add,{T0},50,1",
                                   f"MANUAL,{T0 + 2},1,edit,{T0},200,0", f"MANUAL,{T0 + 3},2,delete,{T0},50,1"])
        self.assertEqual([(m.id, m.points) for m in log.manual_entries()], [(1, 200)])


class WeeksAndStepsTest(unittest.TestCase):
    def test_each_week_shows_its_last_line(self):
        log = qr.parse_glance_log([f"WEEK,{T0},650,600,600,50,100,50,100,50,200,50,100",
                                   f"WEEK,{T0},650,650,650,50,100,50,100,50,200,100,100"])
        text = "\n".join(qr.weeks_report(log))
        self.assertEqual(text.count("of 650"), 1)
        self.assertIn("650 of 650", text)
        self.assertIn("incl. 100 manual", text)

    def test_nonsense_start_of_day_is_skipped_not_crashed(self):
        # The simulator reports large negative startOfDay values, which datetime.fromtimestamp
        # raises on. A day the watch can't place must be skipped and counted, not fatal.
        log = qr.parse_glance_log([f"STEPS,{T0},{T0},8123", f"STEPS,{T0},-1874485696,0"])
        text = "\n".join(qr.step_report(log))
        self.assertIn("8123", text)
        self.assertIn("unusable startOfDay", text)


class MainTest(unittest.TestCase):
    def test_main_writes_the_report_ledger_and_state(self):
        with tempfile.TemporaryDirectory() as tmp:
            logs = os.path.join(tmp, "logs")
            os.makedirs(logs)
            with open(os.path.join(logs, "ReconSpike.TXT"), "w", encoding="utf-8") as f:
                f.write("\n".join([recon_line(), health_line(), journal_line(T0, 1, 3)]) + "\n")
            ledger = os.path.join(tmp, "quality", "sessions.csv")
            out = io.StringIO()
            with redirect_stdout(out):
                code = qr.main(["--log", logs, "--fit", os.path.join(tmp, "none"), "--ledger", ledger])
            self.assertEqual(code, 0)
            self.assertIn("Quality report (ROADMAP #032)", out.getvalue())
            self.assertTrue(os.path.exists(ledger))  # empty: no FIT file to compare with
            self.assertEqual(qr.read_state(os.path.join(tmp, "quality", "state.txt"))["journal_last"], 3)

    def test_main_reads_the_store_installs_log_and_says_so(self):
        with tempfile.TemporaryDirectory() as tmp:
            logs = os.path.join(tmp, "logs")
            os.makedirs(logs)
            with open(os.path.join(logs, "ReconSpike.TXT"), "w", encoding="utf-8") as f:
                f.write("\n".join([health_line(), journal_line(T0, 1, 90)]) + "\n")
            with open(os.path.join(logs, "TALLYSTORE_GBQA5923.TXT"), "w", encoding="utf-8") as f:
                f.write("\n".join([health_line(), journal_line(T0, 1, 3)]) + "\n")
            out = io.StringIO()
            with redirect_stdout(out):
                qr.main(["--log", logs, "--fit", os.path.join(tmp, "none"),
                         "--ledger", os.path.join(tmp, "q", "sessions.csv")])
            self.assertIn("the glance app: the store install GBQA5923\n", out.getvalue().splitlines(True)[0])
            self.assertIn("Not read: the dev build (--source picks one)", out.getvalue())
            state = qr.read_state(os.path.join(tmp, "q", "state.txt"))
            self.assertEqual(state["journal_last_GBQA5923"], 3)
            self.assertNotIn("journal_last", state)
            out = io.StringIO()
            with redirect_stdout(out):
                code = qr.main(["--log", logs, "--fit", os.path.join(tmp, "none"), "--source", "GBQA5932",
                                "--ledger", os.path.join(tmp, "q", "sessions.csv")])
            self.assertEqual(code, 1)
            self.assertIn("Copies with a log: GBQA5923, dev", out.getvalue())

    def test_main_reads_a_widget_pull_with_the_widgets_band(self):
        with tempfile.TemporaryDirectory() as tmp:
            logs = os.path.join(tmp, "logs")
            os.makedirs(logs)
            with open(os.path.join(logs, "TALLYWIDGET.TXT"), "w", encoding="utf-8") as f:
                f.write(recon_line(samples=30) + "\n")
            out = io.StringIO()
            with redirect_stdout(out):
                qr.main(["--log", logs, "--fit", os.path.join(tmp, "none"),
                         "--ledger", os.path.join(tmp, "q", "sessions.csv")])
            widest = max(b for _, b in qr.read_bands(percent=qr.band_percent("widget")))
            self.assertIn("PointTally Widget", out.getvalue().splitlines()[0])
            self.assertIn(f"+/-{widest}", out.getvalue())


# ---------------------------------------------------------------- the generated shared files

class SharedTest(unittest.TestCase):
    def test_annotation_goes_before_top_level_declarations(self):
        text = "import Toybox.Lang;\n\n//! Doc.\nclass Tier {\n}\n\nmodule Classifier {\n}\n"
        out = ss.annotate(text)
        self.assertIn("//! Doc.\n(:background)\nclass Tier {", out)
        self.assertIn("(:background)\nmodule Classifier {", out)

    def test_nested_and_already_annotated_declarations_are_left_alone(self):
        text = "(:background)\nmodule A {\n    class Inner {\n    }\n}\n"
        self.assertEqual(ss.annotate(text), text)

    def test_only_the_version_is_also_in_glance_scope(self):
        self.assertIn("(:background, :glance)\nmodule Version {", ss.generated_text("Version.mc"))
        self.assertNotIn(":glance", ss.generated_text("Classifier.mc"))

    def test_generated_copies_are_current(self):
        # The glance build regenerates them, so a stale gen/ folder only matters if it is present.
        if os.path.isdir(ss.GEN_DIR):
            self.assertEqual(ss.write(check=True), [],
                             "apps/glance/gen/shared is stale; run py tools/gen_shared.py")

    def test_every_shared_file_is_copied_with_a_banner(self):
        for name in ss.shared_files():
            text = ss.generated_text(name)
            self.assertIn("GENERATED by tools/gen_shared.py", text)
            self.assertIn(ss.ANNOTATIONS.get(name, "(:background)"), text)

    # dev-channel: Build.mc says which build this is.
    def test_dev_build_logs_and_shows_the_commit(self):
        text = ss.build_text("dev", "3f2a9c1")
        self.assertIn('const CHANNEL = "dev";', text)
        self.assertIn('return Version.VERSION + "+dev.3f2a9c1";', text)
        self.assertIn('return Version.VERSION + " dev 3f2a9c1";', text)
        self.assertIn('const NAME = "Tally Dev";', text)
        self.assertIn("(:background, :glance)\nmodule Build {", text)

    def test_a_dirty_dev_build_logs_dirty_and_shows_a_star(self):
        # The Version row stays the length checked on the watch; the log keeps the word.
        text = ss.build_text("dev", "3f2a9c1-dirty")
        self.assertIn('return Version.VERSION + "+dev.3f2a9c1-dirty";', text)
        self.assertIn('return Version.VERSION + " dev 3f2a9c1*";', text)

    def test_store_builds_log_their_channel_and_show_the_plain_version(self):
        for channel in ("beta", "release"):
            text = ss.build_text(channel, "3f2a9c1")
            self.assertIn(f'return Version.VERSION + "+{channel}";', text)
            self.assertIn('return Version.VERSION + "";', text)
            self.assertIn('const NAME = "PointTally";', text)
            self.assertNotIn("Dev", text.split("module Build", 1)[1])

    def test_an_api_beta_shows_the_stores_version_and_logs_the_commit_too(self):
        text = ss.build_text("api", "3f2a9c1", "0.3.3577")
        self.assertIn('return "0.3.3577" + "";', text)
        self.assertIn('return "0.3.3577" + "+api.3f2a9c1";', text)
        self.assertNotIn("Version.VERSION", text)

    def test_only_an_api_beta_takes_a_store_version(self):
        for channel, number in (("dev", "0.3.1"), ("release", "0.3.1"), ("api", "3577"), ("api", '0.3.1"')):
            with self.assertRaises(ValueError):
                ss.build_text(channel, "3f2a9c1", number)

    def test_unknown_channel_is_refused(self):
        with self.assertRaises(ValueError):
            ss.build_text("store", "3f2a9c1")

    def test_check_leaves_build_mc_alone(self):
        # Build.mc follows the commit, so --check must not call it stale after every commit.
        if os.path.isdir(ss.GEN_DIR):
            self.assertNotIn(ss.BUILD_FILE, ss.write(check=True))


if __name__ == "__main__":
    unittest.main()
