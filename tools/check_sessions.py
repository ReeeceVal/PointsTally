"""Missed-workout check: does every watch activity have a matching PointTally SESSION?

Compares the watch's own FIT activity files with the SESSION and EVENT lines PointTally writes
to POINTTALLY.TXT. Prints one table per programme week (Saturday to Friday) with the week's
PointTally total, to put next to the official tally, and saves the same report to
watch_data/report.txt.

Easiest: double-click Check-Watch.cmd in the repo root (copies from the watch, then runs this).

    py tools/check_sessions.py                  # uses watch_data/fit and watch_data/logs
    py tools/check_sessions.py --all            # include activities from before logging started
    py tools/check_sessions.py --since 2026-09-12
    py tools/check_sessions.py --fit <file or folder> ... --log <POINTTALLY.TXT> ...

It compares captured inputs (start, elapsed, avg HR, sport, distance) and never re-scores: points come from the
SESSION lines, so the tiers live only in PointsConfig / Classifier on the watch.
"""
import argparse
import glob
import os
import struct
import sys
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fit_session import FIT_EPOCH, INVALID_U32, SESSION, parse  # noqa: E402

# Mirrors of PointsConfig, used only to group and total the logged points by week.
WEEK_START_WEEKDAY = 5  # Saturday (Python weekday: Monday = 0)
SESSION_DAY_BY_END = True
BEST_SESSION_PER_DAY = True

START_TOLERANCE_S = 2
ELAPSED_TOLERANCE_S = 2
# The field's last cached distance against the FIT total: whichever is larger.
DISTANCE_TOLERANCE_M = 10
DISTANCE_TOLERANCE_FRACTION = 0.01
# How long after an activity ends to look for its EVENT lines (the save screen can wait).
EVENT_WINDOW_AFTER_S = 30 * 60

SPORTS = {0: "generic", 1: "run", 2: "cycle", 4: "cardio eq", 5: "swim", 6: "basketball",
          7: "soccer", 8: "tennis", 10: "training", 11: "walk", 12: "xc ski", 13: "ski",
          15: "row", 16: "mountaineer", 17: "hike", 19: "paddle", 21: "e-bike", 25: "golf"}

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DATA = os.path.join(REPO_ROOT, "watch_data")


@dataclass
class FitActivity:
    path: str
    start: int
    elapsed: float
    avg_hr: "int | None"
    sport: str
    sessions: int = 1
    sport_code: "int | None" = None  # FIT sport, the same numbers as Activity.SPORT_*
    distance: "float | None" = None  # metres

    @property
    def end(self):
        return self.start + self.elapsed


@dataclass
class LogSession:
    start: int
    timer: int
    elapsed: int
    avg_hr: "int | None"
    hr_pct: float
    max_hr: int
    points: int
    reason: str
    schema: str
    commit: "str | None" = None  # "stop" | "reset"; None on logs predating the column
    # The speed-workout columns; None when unknown or on logs predating them.
    sport: "int | None" = None
    sub_sport: "int | None" = None
    distance: "int | None" = None  # metres
    speed_mph: "int | None" = None  # metres per hour, over timer time

    @property
    def end(self):
        return self.start + self.elapsed


@dataclass
class LogEvent:
    name: str
    epoch: int
    timer_ms: int
    elapsed_ms: int


@dataclass
class Row:
    status: str  # OK, MISMATCH, MISSING, ORPHAN
    fit: "FitActivity | None" = None
    session: "LogSession | None" = None
    notes: list = field(default_factory=list)
    trail: list = field(default_factory=list)

    @property
    def day(self):
        s = self.session or self.fit
        return session_day(s.start, s.elapsed)

    @property
    def start(self):
        return (self.fit or self.session).start


# ---------------------------------------------------------------- reading inputs

def read_fit(path):
    """(FitActivity, None), or (None, why it can't be used)."""
    with open(path, "rb") as f:
        data = f.read()
    if len(data) < 12 or data[8:12] != b".FIT":
        return None, "not a FIT file"
    if len(data) < data[0] + struct.unpack("<I", data[4:8])[0]:
        return None, "incomplete file (copy interrupted?)"
    try:
        sessions = [rec for num, rec in parse(path) if num == SESSION]
    except (KeyError, IndexError, struct.error) as e:
        return None, f"couldn't be read ({type(e).__name__})"
    sessions = [s for s in sessions if s.get("start_time") not in (None, INVALID_U32)]
    if not sessions:
        return None, "no session summary (activity still in progress?)"

    starts = [s["start_time"] + FIT_EPOCH for s in sessions]
    ends = [st + (s.get("total_elapsed_time") or 0) / 1000 for st, s in zip(starts, sessions)]
    start = min(starts)
    sport_code = distance = None
    if len(sessions) == 1:
        avg_hr = sessions[0].get("avg_heart_rate")
        avg_hr = None if avg_hr in (None, 0, 0xFF) else avg_hr
        sport_code = sessions[0].get("sport")
        sport = sport_name(sport_code)
        raw_distance = sessions[0].get("total_distance")
        distance = None if raw_distance in (None, INVALID_U32) else raw_distance / 100
    else:
        avg_hr, sport = None, "multisport"
    return FitActivity(path, start, max(ends) - start, avg_hr, sport, len(sessions), sport_code, distance), None


def sport_name(code):
    return SPORTS.get(code, f"sport {code}")


def parse_log(lines):
    """SESSION and EVENT lines from POINTTALLY.TXT, deduplicated, in log order."""
    sessions, events, seen = [], [], set()
    for raw in lines:
        parts = raw.strip().strip("\x00").split(",")
        if parts[0] == "SESSION" and len(parts) >= 10 and is_int(parts[1]):
            key = tuple(parts[:15])
            if key in seen:
                continue
            seen.add(key)
            avg_hr = int(parts[4])
            speed = [None] * 4
            if len(parts) >= 15 and all(is_int(p) for p in parts[11:15]):
                speed = [None if int(p) < 0 else int(p) for p in parts[11:15]]
            sessions.append(LogSession(int(parts[1]), int(parts[2]), int(parts[3]),
                                       None if avg_hr < 0 else avg_hr, int(parts[5]) / 10,
                                       int(parts[6]), int(parts[7]), parts[8], parts[9],
                                       parts[10] if len(parts) >= 11 else None, *speed))
        elif parts[0] == "EVENT" and len(parts) >= 5 and all(is_int(p) for p in parts[2:5]):
            key = tuple(parts[:5])
            if key in seen:
                continue
            seen.add(key)
            events.append(LogEvent(parts[1], int(parts[2]), int(parts[3]), int(parts[4])))
    return collapse(sessions), events


def log_versions(lines):
    """The versions the log's VERSION lines name (#046), each once, in log order: the field
    prints one before each session's header. Logs from before #046 have none."""
    versions = []
    for raw in lines:
        parts = raw.strip().strip("\x00").split(",")
        if parts[0] == "VERSION" and len(parts) >= 2 and parts[1] and parts[1] not in versions:
            versions.append(parts[1])
    return versions


def collapse(sessions):
    """One session per start epoch. The field commits at timer stop and again at reset, so a
    session is logged twice; the later line supersedes the earlier one. Two activities can't
    share a start epoch, so this never merges different sessions."""
    by_start = {}
    for s in sessions:
        by_start[s.start] = s  # a repeated key keeps its position, takes the new value
    return list(by_start.values())


def is_int(text):
    return text.lstrip("-").isdigit()


def log_files(logs):
    """POINTTALLY log files, a rotated .BAK before the live .TXT."""
    paths = []
    for p in logs:
        if os.path.isdir(p):
            found = glob.glob(os.path.join(p, "POINTTALLY*"))
            paths += sorted(found, key=lambda f: (not f.upper().endswith(".BAK"), f))
        elif os.path.exists(p):
            paths.append(p)
    return paths


def fit_files(fits):
    paths = []
    for p in fits:
        if os.path.isdir(p):
            paths += sorted(glob.glob(os.path.join(p, "*.fit")) + glob.glob(os.path.join(p, "*.FIT")))
        elif os.path.exists(p):
            paths.append(p)
    return sorted(set(paths))


# ---------------------------------------------------------------- matching

def match(activities, sessions, events):
    """One Row per FIT activity (OK / MISMATCH / MISSING) plus one per unmatched SESSION (ORPHAN)."""
    activities = sorted(activities, key=lambda a: a.start)
    unused = list(sessions)
    first_event = min((e.epoch for e in events), default=None)
    first_log = min([e.epoch for e in events] + [s.start for s in sessions], default=None)
    last_log = max([e.epoch for e in events] + [s.end for s in sessions], default=None)
    rows = []
    for i, fit in enumerate(activities):
        session = closest(unused, fit, lambda s: abs(s.start - fit.start) <= START_TOLERANCE_S)
        if session is None:  # a start epoch that fell back to now - elapsed, say
            session = closest(unused, fit, lambda s: s.start < fit.end and s.end > fit.start)
        if session is None:
            next_start = activities[i + 1].start if i + 1 < len(activities) else None
            rows.append(missing_row(fit, events, next_start, first_log, first_event, last_log))
            continue
        unused.remove(session)
        rows.append(compare(fit, session))
    rows += [orphan_row(s, activities) for s in unused]
    return sorted(rows, key=lambda r: r.start)


def closest(sessions, fit, accept):
    candidates = [s for s in sessions if accept(s)]
    return min(candidates, key=lambda s: abs(s.start - fit.start), default=None)


def compare(fit, session):
    notes = []
    start_diff = session.start - fit.start
    if abs(start_diff) > START_TOLERANCE_S:
        notes.append(f"start off by {start_diff:+d} s")
    elapsed_diff = session.elapsed - fit.elapsed
    if abs(elapsed_diff) > ELAPSED_TOLERANCE_S:
        notes.append(f"elapsed off by {elapsed_diff:+.0f} s "
                     f"(log {fmt_dur(session.elapsed)}, FIT {fmt_dur(fit.elapsed)})")
    advisory = []
    if fit.sessions > 1:
        advisory.append(f"multisport ({fit.sessions} legs), avg HR not compared")
    else:
        if fit.avg_hr != session.avg_hr:
            notes.append(f"avg HR log {fmt_hr(session.avg_hr)} vs FIT {fmt_hr(fit.avg_hr)}")
        # Speed workouts depend on both, so a wrong sport or distance is a wrong score.
        if session.sport is not None and fit.sport_code is not None and session.sport != fit.sport_code:
            notes.append(f"sport log {sport_name(session.sport)} vs FIT {sport_name(fit.sport_code)}")
        if session.distance is not None and fit.distance is not None:
            distance_diff = session.distance - fit.distance
            if abs(distance_diff) > max(DISTANCE_TOLERANCE_M, fit.distance * DISTANCE_TOLERANCE_FRACTION):
                notes.append(f"distance off by {distance_diff:+.0f} m "
                             f"(log {session.distance} m, FIT {fit.distance:.0f} m)")
    if session.commit == "stop":
        advisory.append("committed at timer stop with no reset line: the reset callback never "
                        "fired and the fallback commit saved this session")
    return Row("MISMATCH" if notes else "OK", fit, session, notes + advisory)


def missing_row(fit, events, next_start, first_log, first_event, last_log):
    # The previous activity's reset can land seconds before this start, and the next one's
    # start event at its FIT start, so the window stops just short of both.
    window_end = fit.end + EVENT_WINDOW_AFTER_S
    if next_start is not None:
        window_end = min(window_end, next_start - START_TOLERANCE_S)
    trail = [e for e in events if fit.start - START_TOLERANCE_S <= e.epoch < window_end]
    names = [e.name for e in trail]

    if not trail:
        if first_log is None or first_log > fit.end:
            why = "before the log starts: logging wasn't on yet (or no log was copied)"
        elif first_event is None or first_event > fit.end:
            why = ("from a build before EVENT logging, so the cause can't be traced. "
                   "Was the field on this activity profile's data screens?")
        elif last_log is not None and last_log < fit.start:
            why = ("nothing in the log after this activity: copy the log again, "
                   "or the field wasn't on this activity profile's data screens")
        else:
            why = ("no EVENT lines at all: PointTally wasn't running. Add the field to this "
                   f"activity profile's data screens ({fit.sport})")
    elif "reset" not in names:
        why = ("timer events but no reset, and the stop fallback didn't commit either: check "
               "whether the stop event carried a timer time (a stop at 0 ms writes nothing)")
    elif all(e.timer_ms == 0 for e in trail if e.name == "reset"):
        why = "reset fired with the timer already at 0 (the save/reset race), so nothing was committed"
    else:
        why = "reset fired with data but no SESSION was written: check the crash log (CIQ_LOG)"
    return Row("MISSING", fit, None, [why], trail)


def orphan_row(session, activities):
    day = session_day(session.start, session.elapsed)
    fit_days = {session_day(a.start, a.elapsed) for a in activities}
    if not activities or day < min(fit_days):
        why = "no FIT file copied from that far back (run the copy with -AllFit)"
    else:
        why = ("no watch activity at this time: probably discarded (reset fires on discard too). "
               "It still counts in PointTally's total but not the official one")
    return Row("ORPHAN", None, session, [why])


# ---------------------------------------------------------------- weeks and totals

def local(epoch):
    return datetime.fromtimestamp(epoch)


def session_day(start, elapsed):
    return local(start + elapsed if SESSION_DAY_BY_END else start).date()


def week_start(day):
    return day - timedelta(days=(day.weekday() - WEEK_START_WEEKDAY) % 7)


def best_per_day(sessions):
    best = {}
    for s in sessions:
        day = session_day(s.start, s.elapsed)
        best[day] = max(best.get(day, 0), s.points)
    return best


def week_total(sessions):
    """Uncapped total of the logged points, as the field shows it."""
    if BEST_SESSION_PER_DAY:
        return sum(best_per_day(sessions).values())
    return sum(s.points for s in sessions)


# ---------------------------------------------------------------- report

def fmt_dur(seconds):
    s = int(round(seconds))
    h, rem = divmod(s, 3600)
    m, sec = divmod(rem, 60)
    return f"{h}:{m:02d}:{sec:02d}" if h else f"{m}:{sec:02d}"


def fmt_hr(hr):
    return "none" if hr is None else str(hr)


def fmt_speed(metres_per_hour):
    return "unknown speed" if metres_per_hour is None else f"{metres_per_hour / 1000:.1f} km/h"


def fmt_time(epoch):
    return local(epoch).strftime("%H:%M:%S")


def report(rows, skipped, ignored, since, crash_notes):
    out = []
    counts = {k: sum(r.status == k for r in rows) for k in ("OK", "MISMATCH", "MISSING", "ORPHAN")}
    weeks = sorted({week_start(r.day) for r in rows})
    for week in weeks:
        week_rows = [r for r in rows if week_start(r.day) == week]
        week_sessions = [r.session for r in week_rows if r.session]
        best = best_per_day(week_sessions)
        out.append("")
        out.append(f"=== Week {week:%a %d %b} - {week + timedelta(days=6):%a %d %b %Y} " + "=" * 30)
        out.append(f"  {'When':<18}{'Sport':<12}{'Elapsed':>8}  {'Avg HR':>7}  {'Points':>7}   Status")
        for r in week_rows:
            src = r.fit or r.session
            sport = r.fit.sport if r.fit else (sport_name(r.session.sport) if r.session.sport is not None else "?")
            hr = r.session.avg_hr if r.session else (r.fit.avg_hr if r.fit else None)
            points = "-"
            if r.session:
                points = str(r.session.points)
                if BEST_SESSION_PER_DAY and r.session.points < best[r.day]:
                    points += "*"
            out.append(f"  {local(src.start):%a %d %b %H:%M}  {sport:<12}{fmt_dur(src.elapsed):>8}  "
                       f"{fmt_hr(hr):>7}  {points:>7}   {r.status}")
            for note in r.notes:
                out.append(f"      -> {note}")
            if r.session and r.session.reason == "ok_speed":  # the watch's own reason code, not re-scored
                out.append(f"      .. speed workout: {fmt_speed(r.session.speed_mph)} average over timer time")
            elif r.session and r.session.reason != "ok":
                out.append(f"      .. 0 points: {r.session.reason}, avg HR {r.session.hr_pct:.1f}% "
                           f"of max HR {r.session.max_hr}")
            for e in r.trail:
                out.append(f"         EVENT {e.name:<6} {fmt_time(e.epoch)}  "
                           f"timer {e.timer_ms // 1000} s, elapsed {e.elapsed_ms // 1000} s")
        total = week_total(week_sessions)
        line = f"  PointTally total for this week: {total}"
        orphans = [r.session for r in week_rows if r.status == "ORPHAN"]
        if orphans:
            line += f"  ({week_total([s for s in week_sessions if s not in orphans])} without orphans)"
        out.append(line + "      Official tally: ________")
    if any(r.session and r.session.points < best_per_day([r.session for r in rows if r.session])[r.day]
           for r in rows if r.session) and BEST_SESSION_PER_DAY:
        out.append("")
        out.append("  * not the best session that day, so it doesn't count (only the best one per day does)")

    out.append("")
    out.append("=" * 78)
    if skipped:
        out.append("FIT files that couldn't be used:")
        out += [f"  {os.path.basename(p)}: {why}" for p, why in skipped]
    if ignored:
        out.append(f"{ignored} older watch activities ignored (before {since:%d %b %Y %H:%M}). "
                   "Add --all to include them.")
    out += crash_notes
    out.append(f"Activities checked: {counts['OK'] + counts['MISMATCH'] + counts['MISSING']}   "
               f"OK {counts['OK']}   MISMATCH {counts['MISMATCH']}   MISSING {counts['MISSING']}   "
               f"ORPHAN {counts['ORPHAN']}")
    if not rows:
        out.append("RESULT: nothing to check yet. Record an activity with the field on screen, then run again.")
    elif counts["MISSING"] or counts["MISMATCH"]:
        out.append("RESULT: ATTENTION. Some activities are missing or don't match, see '->' notes above.")
    elif counts["ORPHAN"]:
        out.append("RESULT: every activity matched. Orphans are listed above (usually discarded activities).")
    else:
        out.append("RESULT: ALL GOOD. Every watch activity has a matching SESSION.")
    return out


def crash_log_notes(logs):
    notes = []
    for d in [p for p in logs if os.path.isdir(p)]:
        for path in glob.glob(os.path.join(d, "CIQ_LOG*")):
            with open(path, encoding="utf-8", errors="replace") as f:
                if "pointtally" in f.read().lower():
                    notes.append(f"CRASH LOG mentions PointTally: {path}")
    return notes


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--data", default=DEFAULT_DATA, help="folder with fit/ and logs/ (default: watch_data)")
    ap.add_argument("--fit", nargs="+", help="FIT files or folders (instead of <data>/fit)")
    ap.add_argument("--log", nargs="+", help="POINTTALLY.TXT files or folders (instead of <data>/logs)")
    ap.add_argument("--since", type=date.fromisoformat, help="first day to check (YYYY-MM-DD)")
    ap.add_argument("--all", action="store_true", help="check every activity, even before logging started")
    args = ap.parse_args(argv)

    fits = args.fit or [os.path.join(args.data, "fit")]
    logs = args.log or [os.path.join(args.data, "logs")]
    lines = []
    for path in log_files(logs):
        with open(path, encoding="utf-8", errors="replace") as f:
            lines += f.readlines()
    sessions, events = parse_log(lines)

    activities, skipped = [], []
    for path in fit_files(fits):
        activity, why = read_fit(path)
        if activity:
            activities.append(activity)
        else:
            skipped.append((path, why))

    out = [f"PointTally missed-workout check, {datetime.now():%a %d %b %Y %H:%M}",
           f"  {len(activities)} watch activities, {len(sessions)} SESSION lines, {len(events)} EVENT lines"]
    versions = log_versions(lines)
    if versions:
        out.append(f"  Logged by version {', '.join(versions)}")
    if not log_files(logs):
        out.append("  WARNING: no POINTTALLY log found. On the watch, GARMIN\\Apps\\LOGS\\POINTTALLY.TXT "
                   "must exist (create it empty) before PointTally can log.")
    elif not sessions and not events:
        out.append("  WARNING: the log is empty. Record an activity with the field on screen first.")

    # By default, skip activities that started before the first log line: they can't be in it.
    since = None
    if args.since:
        since = datetime.combine(args.since, datetime.min.time())
    elif not args.all:
        first = min([e.epoch for e in events] + [s.start for s in sessions], default=None)
        since = local(first - START_TOLERANCE_S) if first is not None else datetime.now() - timedelta(days=7)
    ignored = 0
    if since is not None:
        kept = [a for a in activities if a.start >= since.timestamp()]
        ignored = len(activities) - len(kept)
        activities = kept
        out.append(f"  Checking from {since:%a %d %b %Y %H:%M}")

    out += report(match(activities, sessions, events), skipped, ignored, since, crash_log_notes(logs))
    text = "\n".join(out)
    print(text)
    if not args.fit and not args.log and os.path.isdir(args.data):
        with open(os.path.join(args.data, "report.txt"), "w", encoding="utf-8") as f:
            f.write(text + "\n")


if __name__ == "__main__":
    main()
