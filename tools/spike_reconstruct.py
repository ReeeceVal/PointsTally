"""Session reconstruction spike (ROADMAP #027): does a rebuilt session score like the field's?

Reads the watch's FIT files, the field's POINTTALLY log and the spike's RECONSPIKE log, matches
them by start time, and reports per session, per estimator, and then a verdict against the
criteria fixed in docs/features/027-session-reconstruction-spike.md.

    py tools/spike_reconstruct.py                        # tuning summary only, no verdict
    py tools/spike_reconstruct.py --estimator SH-T       # verdict on the holdout
    py tools/spike_reconstruct.py --tuning-count 8 --estimator SH-T
    py tools/spike_reconstruct.py --fit <file/folder> ... --log <folder> ...

The holdout matters: the estimator is chosen on the first --tuning-count sessions in time order,
and the verdict is taken on the rest. Without --estimator this tool prints the tuning set only,
so the holdout cannot be peeked at by accident and the choice cannot be fitted to the answer.

Nothing here re-implements the rules. Points come from the watch's own RECON and SESSION lines,
and tier boundaries from the boundary columns the watch logged (D-015).
"""
import argparse
import glob
import os
import sys
from dataclasses import dataclass, field

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_sessions import (DEFAULT_DATA, START_TOLERANCE_S, fit_files, fmt_dur, local,  # noqa: E402
                            log_files, parse_log, read_fit, week_start)
from fit_session import FIT_EPOCH, INVALID_U8, RECORD, parse  # noqa: E402

ESTIMATORS = ["SH-M", "SH-T", "AM-M", "AM-T"]
DEFAULT_TUNING_COUNT = 8
MIN_HOLDOUT = 7
# The verdict thresholds from the spec, in bpm.
GO_ERROR_BPM = 1
CONDITIONAL_MAX_ERROR_BPM = 3


# ---------------------------------------------------------------- spike log records

@dataclass
class Recon:
    start: int
    estimator: str
    samples: int
    avg_hr: "float | None"     # None when the window had no valid samples
    duration: int
    distance: "int | None"
    sport: "int | None"
    max_hr: int
    points: int
    reason: str
    lower_bpm: "float | None"  # the average HR at which this session would drop a tier
    upper_bpm: "float | None"  # ... and rise one; None when there is no tier that way


@dataclass
class Confirm:
    """A CONFIRM line (ROADMAP #029): the user's yes/no answer about one rebuilt session, and the
    window of average HRs it leaves. kind is yes, no, clear or heal."""
    when: int
    start: int
    kind: str
    line: "int | None"
    from_bpm: int
    to_bpm: int
    rebuilt_x10: int
    old_low: int
    old_high: int
    low: int
    high: int
    max_hr: int

    def window(self):
        return f"{self.from_bpm}-{self.to_bpm} bpm"


@dataclass
class Manual:
    """A MANUAL line (ROADMAP #029, D-034): a manual entry added, edited or deleted."""
    when: int
    id: int
    action: str
    day: int
    points: int
    label: int


@dataclass
class Budget:
    start: int
    used_bytes: int
    peak_bytes: int
    elapsed_ms: int


@dataclass
class Probe:
    when: int
    source: str
    count: int
    oldest: int
    newest: int
    median_interval: int
    requested: "int | None" = None   # how many seconds back the probe asked for
    capped: bool = False             # the probe stopped at its own cap, so this is not the limit

    @property
    def staleness(self):
        """How old the newest sample was when the probe ran. The first probes reported about
        4,845 s here, which turned out to be their own sample cap and not the watch's lag."""
        return None if self.newest <= 0 else self.when - self.newest


@dataclass
class Gaps:
    """The HRGAPS histogram: how many gaps between consecutive samples fell in each bucket. It
    answers what a median hides — whether the watch samples faster during an activity."""
    when: int
    source: str
    buckets: list

    EDGES = [1, 2, 5, 10, 15, 30, 60, 120, 300]

    def text(self):
        labels = [f"<={e}s" for e in self.EDGES] + [">300s"]
        return "  ".join(f"{label}: {n}" for label, n in zip(labels, self.buckets) if n)


@dataclass
class StepDay:
    when: int
    start_of_day: int
    steps: "int | None"
    goal: "int | None"
    is_today: bool


@dataclass
class SpikeLog:
    completed: list = field(default_factory=list)   # (when, sport, sub_sport)
    catchup: list = field(default_factory=list)     # (when, start)
    uah: list = field(default_factory=list)         # (when, index, start, duration, distance, type)
    hrs: list = field(default_factory=list)         # (start, source, when, bpm)
    recon: list = field(default_factory=list)
    budget: list = field(default_factory=list)
    probes: list = field(default_factory=list)
    steps: list = field(default_factory=list)
    glance: list = field(default_factory=list)      # (when, peak_bytes)
    gaps: list = field(default_factory=list)
    history_counts: list = field(default_factory=list)  # (when, count, capped)
    truncated: list = field(default_factory=list)   # (start, source, kept) windows cut short
    store_failures: list = field(default_factory=list)  # (when, which Storage write threw)
    max_hr: list = field(default_factory=list)      # (when, max_hr, source)
    skipped: list = field(default_factory=list)     # (start, why)
    windows: list = field(default_factory=list)     # (start, source, samples, duration, chunks)
    abandoned: list = field(default_factory=list)   # (start, source, samples read) given up on
    chunks: int = 0                                 # CHUNK lines: one per wake spent on a job
    whens: list = field(default_factory=list)       # the time of every line that carries one
    crashes: list = field(default_factory=list)     # (time text, error, function) from CIQ_LOG
    confirms: list = field(default_factory=list)    # Confirm, in log order
    manual: list = field(default_factory=list)      # Manual, in log order
    buffered: int = 0                               # lines recovered from the Storage buffer
    dropped: int = 0                                # lines the buffer had to drop

    def recon_for(self, start, estimator):
        for r in self.recon:
            if r.start == start and r.estimator == estimator:
                return r
        return None

    def first_seen(self):
        """The earliest timestamp anywhere in the spike's log: roughly when the app went on the
        watch, except that the watch's log file rotates, so a pull that came late can make this
        look later than it was. Activities before it are not the spike's to have caught."""
        # Not the RECON starts: a rebuild of an old history entry carries that entry's start,
        # which dragged this back to May 2025 and put a year of activities in the report.
        whens = ([c[0] for c in self.completed] + [c[0] for c in self.catchup]
                 + [u[0] for u in self.uah] + [p.when for p in self.probes]
                 + [d.when for d in self.steps] + [g[0] for g in self.glance]
                 + [h[0] for h in self.history_counts] + list(self.whens))
        whens = [w for w in whens if w]
        return min(whens) if whens else None

    def newest_history_start(self):
        """The newest activity start the watch's activity history has ever offered."""
        starts = [u[2] for u in self.uah if u[2] and u[2] > 0]
        return max(starts) if starts else None

    def answer_for(self, start):
        """The answer standing for the session that started at `start`: its last CONFIRM line,
        or None when there is none or the last one cleared it."""
        last = None
        for c in self.confirms:
            if abs(c.start - start) <= START_TOLERANCE_S:
                last = c
        return None if last is None or last.kind == "clear" else last

    def manual_entries(self):
        """The manual entries as they stand after every add, edit and delete, by id."""
        entries = {}
        for m in self.manual:
            if m.action == "delete":
                entries.pop(m.id, None)
            else:
                entries[m.id] = m
        return sorted(entries.values(), key=lambda m: (m.day, m.id))

    def estimators_seen(self):
        seen = [e for e in ESTIMATORS if any(r.estimator == e for r in self.recon)]
        return seen or ESTIMATORS


def maybe_int(text):
    try:
        return int(text)
    except ValueError:
        return None


def unknown_to_none(value, unknown=-1):
    return None if value is None or value == unknown else value


def parse_spike_log(lines):
    """The spike's log records. Lines the foreground dumped from its Storage buffer arrive with a
    "BUF," prefix; the prefix is stripped and exact duplicates are dropped, so a line that
    reached the file directly and was also buffered is counted once."""
    log = SpikeLog()
    seen = set()
    for raw in lines:
        text = raw.strip().strip("\x00")
        buffered = text.startswith("BUF,")
        if buffered:
            text = text[4:]
            log.buffered += 1
        if not text or text in seen:
            continue
        seen.add(text)
        parts = text.split(",")
        kind = parts[0]
        numbers = [maybe_int(p) for p in parts[1:]]
        if kind in TIMED_KINDS and numbers and numbers[0]:
            log.whens.append(numbers[0])

        # RECON has 13 fields: the kind, then start .. upper boundary.
        if kind == "RECON" and len(parts) >= 13 and numbers[0] is not None:
            log.recon.append(Recon(
                start=numbers[0], estimator=parts[2], samples=numbers[2] or 0,
                avg_hr=None if (numbers[3] is None or numbers[3] < 0) else numbers[3] / 10,
                duration=numbers[4] or 0, distance=unknown_to_none(numbers[5]),
                sport=unknown_to_none(numbers[6]), max_hr=numbers[7] or 0,
                points=numbers[8] or 0, reason=parts[10],
                lower_bpm=None if not numbers[10] or numbers[10] < 0 else numbers[10] / 10,
                upper_bpm=None if not numbers[11] or numbers[11] < 0 else numbers[11] / 10))
        elif kind == "CONFIRM" and len(parts) >= 13 and None not in numbers[:2] + numbers[3:12]:
            log.confirms.append(Confirm(
                when=numbers[0], start=numbers[1], kind=parts[3], line=unknown_to_none(numbers[3]),
                from_bpm=numbers[4], to_bpm=numbers[5], rebuilt_x10=numbers[6], old_low=numbers[7],
                old_high=numbers[8], low=numbers[9], high=numbers[10], max_hr=numbers[11]))
        elif kind == "MANUAL" and len(parts) >= 7 and None not in numbers[:2] + numbers[3:6]:
            log.manual.append(Manual(numbers[0], numbers[1], parts[3], numbers[3], numbers[4], numbers[5]))
        elif kind == "COMPLETED" and len(parts) >= 4:
            log.completed.append((numbers[0], unknown_to_none(numbers[1]), unknown_to_none(numbers[2])))
        elif kind == "CATCHUP" and len(parts) >= 3:
            log.catchup.append((numbers[0], numbers[1]))
        elif kind == "UAH" and len(parts) >= 7:
            log.uah.append((numbers[0], numbers[1], numbers[2], unknown_to_none(numbers[3]),
                            unknown_to_none(numbers[4]), unknown_to_none(numbers[5])))
        elif kind == "HRS" and len(parts) >= 5:
            log.hrs.append((numbers[0], parts[2], numbers[2], numbers[3]))
        elif kind == "BUDGET" and len(parts) >= 5:
            log.budget.append(Budget(numbers[0], numbers[1] or 0, numbers[2] or 0, numbers[3] or 0))
        elif kind == "HRPROBE" and len(parts) >= 7:
            # Columns 8 and 9 (what the probe asked for, and whether it hit its own cap) were
            # added after the first wear days, so older lines are still read.
            log.probes.append(Probe(numbers[0], parts[2], numbers[2] or 0, numbers[3] or -1,
                                    numbers[4] or -1, numbers[5] if numbers[5] is not None else -1,
                                    requested=numbers[6] if len(parts) >= 8 else None,
                                    capped=len(parts) >= 9 and numbers[7] == 1))
        elif kind == "HRGAPS" and len(parts) >= 4:
            log.gaps.append(Gaps(numbers[0], parts[2], [n or 0 for n in numbers[2:]]))
        elif kind == "UAHN" and len(parts) >= 4:
            log.history_counts.append((numbers[0], numbers[1], numbers[2] == 1))
        elif kind == "TRUNC" and len(parts) >= 4:
            log.truncated.append((numbers[0], parts[2], numbers[2] or 0))
        elif kind == "STOREFAIL" and len(parts) >= 3:
            log.store_failures.append((numbers[0], parts[2]))
        elif kind == "STEPS" and len(parts) >= 6:
            log.steps.append(StepDay(numbers[0], numbers[1], unknown_to_none(numbers[2]),
                                     unknown_to_none(numbers[3]), numbers[4] == 1))
        elif kind == "GLANCE" and len(parts) >= 3:
            log.glance.append((numbers[0], numbers[1] or 0))
        elif kind == "MAXHR" and len(parts) >= 4:
            log.max_hr.append((numbers[0], numbers[1] or 0, parts[3]))
        elif kind == "SKIP" and len(parts) >= 3:
            log.skipped.append((numbers[0], parts[2]))
        elif kind == "WINDOW" and len(parts) >= 6:
            log.windows.append((numbers[0], parts[2], numbers[2] or 0, numbers[3] or 0, numbers[4] or 0))
        elif kind == "ABANDON" and len(parts) >= 4:
            log.abandoned.append((numbers[0], parts[2], numbers[2] or 0))
        elif kind == "CHUNK":
            log.chunks += 1
        elif kind == "DUMP" and len(parts) >= 4 and numbers[2] is not None:
            log.dropped = max(log.dropped, numbers[2])
    return log


# Line kinds whose first field is the time the line was written (the others carry a session's
# start there), for the log-coverage check.
TIMED_KINDS = {"COMPLETED", "CATCHUP", "UAH", "UAHN", "HRPROBE", "HRGAPS", "STEPS", "GLANCE",
               "MAXHR", "REGISTER", "REGISTER_FAIL", "DUMP", "STOREFAIL", "CONFIRM", "MANUAL"}
# A healthy spike writes at least one line an hour (the probe), so a longer silence is lost log.
SILENCE_S = 2 * 3600


def parse_crash_log(lines, app="Recon Spike"):
    """(time, error, first function) for each of `app`'s crashes in a CIQ_LOG file."""
    crashes, entry = [], None
    for raw in lines:
        line = raw.strip()
        if line.startswith("Error:"):
            entry = {"error": line[6:].strip().strip("'")}
        elif entry is not None and line.startswith("Time:"):
            entry["time"] = line[5:].strip()
        elif entry is not None and line.startswith("Appname:"):
            entry["app"] = line[8:].strip()
        elif entry is not None and line.startswith("Function:") and "function" not in entry:
            entry["function"] = line[9:].strip()
            if entry.get("app") == app:
                crashes.append((entry.get("time", "?"), entry["error"], entry["function"]))
    return crashes


def spike_log_files(logs):
    """The glance app's log files: RECONSPIKE (its name as the spike) before TALLY (its name from
    ROADMAP #016), and within each a rotated .BAK before the live .TXT (as check_sessions does)."""
    paths = []
    for p in logs:
        if os.path.isdir(p):
            for name in ("RECONSPIKE", "TALLY"):
                found = glob.glob(os.path.join(p, name + "*")) + glob.glob(os.path.join(p, name.lower() + "*"))
                paths += sorted(set(found), key=lambda f: (not f.upper().endswith(".BAK"), f))
        elif os.path.exists(p):
            paths.append(p)
    return paths


# ---------------------------------------------------------------- per-second truth from the FIT

def record_mean_hr(path, start, end):
    """The mean of the FIT file's own per-second heart-rate samples between start and end, which
    shows whether an error comes from sampling or from how Garmin averages. None if there are
    none (some files use compressed timestamps we don't decode)."""
    total = 0
    n = 0
    for num, rec in parse(path, messages=(RECORD,)):
        if num != RECORD:
            continue
        timestamp, bpm = rec.get("timestamp"), rec.get("heart_rate")
        if timestamp is None or bpm is None or bpm == INVALID_U8 or bpm <= 0:
            continue
        when = timestamp + FIT_EPOCH
        if start <= when <= end:
            total += bpm
            n += 1
    return total / n if n else None


# ---------------------------------------------------------------- matching

@dataclass
class Row:
    """One activity, with everything known about it from all three sources."""
    fit: object
    session: object = None          # the field's SESSION line
    recon: dict = field(default_factory=dict)  # estimator -> Recon
    uah: tuple = None
    budget: Budget = None
    trigger: str = "missed"        # completed | catchup | missed
    trigger_latency: "int | None" = None
    record_mean: "float | None" = None
    confirm: "Confirm | None" = None  # the user's standing answer (ROADMAP #029)

    @property
    def start(self):
        return self.fit.start

    def answer_contradicts_fit(self):
        """True when the FIT file's average HR is outside the window the user's answers left: a
        misread of the watch's history, or a band that failed. None when there's nothing to compare."""
        if self.confirm is None or self.fit.avg_hr is None:
            return None
        return not self.confirm.from_bpm <= self.fit.avg_hr <= self.confirm.to_bpm

    def error(self, estimator):
        """Reconstructed average HR minus the FIT file's, in bpm. None if either is missing."""
        recon = self.recon.get(estimator)
        if recon is None or recon.avg_hr is None or self.fit.avg_hr is None:
            return None
        return recon.avg_hr - self.fit.avg_hr

    def points_match(self, estimator):
        recon = self.recon.get(estimator)
        if recon is None or self.session is None:
            return None
        return recon.points == self.session.points

    def boundary_distance(self, estimator):
        """How far the FIT average HR is from the nearest tier boundary the watch logged, in bpm.
        None when the watch found no boundary either way (no HR, or no tier to move to)."""
        recon = self.recon.get(estimator)
        if recon is None or self.fit.avg_hr is None:
            return None
        distances = [abs(self.fit.avg_hr - b) for b in (recon.lower_bpm, recon.upper_bpm) if b is not None]
        return min(distances) if distances else None


def match(activities, spike, sessions, want_records=True):
    """One Row per FIT activity, newest last, with its spike and field records attached."""
    rows = []
    for fit in sorted(activities, key=lambda a: a.start):
        row = Row(fit=fit)
        row.session = nearest(sessions, fit.start, lambda s: s.start)
        starts = {r.start for r in spike.recon}
        recon_start = nearest_value(starts, fit.start)
        if recon_start is not None:
            row.recon = {r.estimator: r for r in spike.recon if r.start == recon_start}
            row.uah = next((u for u in spike.uah if u[2] == recon_start), None)
            row.budget = next((b for b in spike.budget if b.start == recon_start), None)
            row.trigger = "catchup" if any(c[1] == recon_start for c in spike.catchup) else "completed"
            completed = [c[0] for c in spike.completed if fit.end <= c[0] <= fit.end + 3600]
            if completed:
                row.trigger_latency = int(min(completed) - fit.end)
        row.confirm = spike.answer_for(fit.start)
        if want_records:
            row.record_mean = record_mean_hr(fit.path, fit.start, fit.end)
        rows.append(row)
    return rows


def nearest(items, start, key, tolerance=START_TOLERANCE_S):
    candidates = [i for i in items if abs(key(i) - start) <= tolerance]
    return min(candidates, key=lambda i: abs(key(i) - start), default=None)


def nearest_value(values, start, tolerance=START_TOLERANCE_S):
    candidates = [v for v in values if abs(v - start) <= tolerance]
    return min(candidates, key=lambda v: abs(v - start), default=None)


# ---------------------------------------------------------------- statistics and verdict

def qualifying(rows):
    """Sessions the decision can be taken on: the watch recorded them, the field scored them, and
    the spike produced at least one reconstruction."""
    return [r for r in rows if r.session is not None and r.recon]


def split(rows, tuning_count):
    """(tuning, holdout) in time order. The tuning set is the earliest sessions."""
    ordered = sorted(qualifying(rows), key=lambda r: r.start)
    return ordered[:tuning_count], ordered[tuning_count:]


def summarise(rows, estimator):
    """n, points-match rate, mean and max absolute HR error, and the error histogram."""
    errors = [abs(e) for e in (r.error(estimator) for r in rows) if e is not None]
    matches = [m for m in (r.points_match(estimator) for r in rows) if m is not None]
    buckets = {"<=1": 0, "<=2": 0, "<=3": 0, ">3": 0}
    for e in errors:
        key = "<=1" if e <= 1 else "<=2" if e <= 2 else "<=3" if e <= 3 else ">3"
        buckets[key] += 1
    return {
        "n": len(rows),
        "scored": len(matches),
        "matched": sum(matches),
        "mean_error": sum(errors) / len(errors) if errors else None,
        "max_error": max(errors) if errors else None,
        "histogram": buckets,
    }


def verdict(holdout, estimator, missed):
    """GO / CONDITIONAL GO / NO-GO on the holdout, with the reasons. The rules are the spec's, and
    they are applied here rather than judged by eye."""
    reasons = []
    if len(holdout) < MIN_HOLDOUT:
        return "NOT ENOUGH DATA", [f"the holdout has {len(holdout)} sessions; the spec needs at least "
                                   f"{MIN_HOLDOUT}"], None
    if missed:
        reasons.append(f"{len(missed)} activity(ies) neither the trigger nor the catch-up captured: "
                       + ", ".join(f"{local(r.start):%a %d %b %H:%M}" for r in missed))

    mismatches = [r for r in holdout if r.points_match(estimator) is False]
    errors = [abs(e) for e in (r.error(estimator) for r in holdout) if e is not None]
    unknown = [r for r in holdout if r.error(estimator) is None]
    max_error = max(errors) if errors else None

    if unknown:
        reasons.append(f"{len(unknown)} session(s) have no reconstructed average HR to compare")
    if reasons:
        return "NO-GO", reasons, max_error
    if not mismatches and max_error is not None and max_error <= GO_ERROR_BPM:
        return "GO", [f"every session's points match and the worst HR error is {max_error:.1f} bpm"], max_error

    if max_error is None or max_error > CONDITIONAL_MAX_ERROR_BPM:
        reasons.append(f"the worst HR error is {max_error} bpm, over the {CONDITIONAL_MAX_ERROR_BPM} bpm "
                       "limit for a conditional go" if max_error is not None
                       else "no session could be compared")
        return "NO-GO", reasons, max_error

    # Every mismatch must sit inside the band E of a tier boundary, where E is the worst error.
    outside = []
    for row in mismatches:
        distance = row.boundary_distance(estimator)
        if distance is None or distance > max_error:
            outside.append((row, distance))
    if outside:
        for row, distance in outside:
            where = "unknown distance" if distance is None else f"{distance:.1f} bpm from a boundary"
            reasons.append(f"{local(row.start):%a %d %b %H:%M} scored "
                           f"{row.recon[estimator].points} against the field's {row.session.points} "
                           f"and is {where}, outside the {max_error:.1f} bpm band")
        return "NO-GO", reasons, max_error
    reasons.append(f"points match except within {max_error:.1f} bpm of a tier boundary "
                   f"({len(mismatches)} session(s)); needs the user's explicit sign-off")
    return f"CONDITIONAL GO (E = {max_error:.1f} bpm)", reasons, max_error


# ---------------------------------------------------------------- report

def fmt(value, digits=1, unknown="?"):
    if value is None:
        return unknown
    return f"{value:.{digits}f}" if isinstance(value, float) else str(value)


def session_block(row, estimators):
    fit = row.fit
    out = [f"  {local(row.start):%a %d %b %Y %H:%M}  {fit.sport:<10} "
           f"elapsed {fmt_dur(fit.elapsed):>8}  FIT avg HR {fmt(fit.avg_hr)}  "
           f"trigger {row.trigger}"
           + (f" (+{row.trigger_latency} s)" if row.trigger_latency is not None else "")]
    if row.uah is not None:
        duration = row.uah[3]
        which = []
        if duration is not None:
            if abs(duration - fit.elapsed) <= START_TOLERANCE_S:
                which.append("= FIT elapsed")
            if row.session is not None and abs(duration - row.session.timer) <= START_TOLERANCE_S:
                which.append("= field timer")
        out.append(f"      history: duration {fmt(duration)} s {' '.join(which)}, "
                   f"distance {fmt(row.uah[4])} m (FIT {fmt(fit.distance, 0)} m), sport {fmt(row.uah[5])}")
    if row.record_mean is not None:
        out.append(f"      FIT per-second mean HR {row.record_mean:.2f} "
                   f"(the watch's own average is {fmt(fit.avg_hr)})")
    field_points = row.session.points if row.session else None
    out.append(f"      field: {fmt(field_points)} points"
               + (f", reason {row.session.reason}" if row.session else " (no SESSION line)"))
    for estimator in estimators:
        recon = row.recon.get(estimator)
        if recon is None:
            out.append(f"      {estimator:<5} no reconstruction")
            continue
        error = row.error(estimator)
        distance = row.boundary_distance(estimator)
        match_text = {True: "match", False: "MISMATCH", None: "not comparable"}[row.points_match(estimator)]
        out.append(f"      {estimator:<5} avg HR {fmt(recon.avg_hr)} (n={recon.samples}), "
                   f"error {fmt(error, 1, 'n/a'):>5} bpm, {recon.points} points [{recon.reason}] "
                   f"{match_text}, {fmt(distance)} bpm from a boundary")
    if row.confirm is not None:
        c = row.confirm
        contradicts = row.answer_contradicts_fit()
        out.append(f"      confirmed by the user: {c.window()} (rebuilt {fmt(c.rebuilt_x10 / 10)}), "
                   f"{c.low}{'' if c.high == c.low else '-' + str(c.high)} points"
                   + ("  FIT AVERAGE OUTSIDE THE ANSWER" if contradicts else ""))
    if row.budget is not None:
        out.append(f"      budget: {row.budget.peak_bytes} bytes peak, {row.budget.elapsed_ms} ms")
    return out


def answers_report(rows, spike):
    """ROADMAP #029: what the user settled by hand, and whether the FIT files agree with it."""
    entries = spike.manual_entries()
    if not spike.confirms and not entries:
        return []
    out = ["", "== Answers and manual entries (ROADMAP #029) " + "=" * 31]
    answered = [r for r in rows if r.confirm is not None]
    contradicted = [r for r in answered if r.answer_contradicts_fit()]
    heals = sum(1 for c in spike.confirms if c.kind == "heal")
    out.append(f"  {len(answered)} activity(ies) with a standing answer, {len(contradicted)} contradicted "
               f"by the FIT average; {heals} answer(s) re-applied after a lost write (heal)")
    for row in contradicted:
        out.append(f"    {local(row.start):%a %d %b %H:%M}: answered {row.confirm.window()}, "
                   f"FIT average {fmt(row.fit.avg_hr)}")
    for m in entries:
        out.append(f"  manual: {local(m.day):%a %d %b}  {m.points} points (label {m.label})")
    return out


def summary_table(rows, estimators, title):
    out = [f"  {title} ({len(rows)} sessions)",
           f"    {'Est':<6}{'n':>4}{'points match':>14}{'mean err':>10}{'max err':>9}   error histogram"]
    for estimator in estimators:
        s = summarise(rows, estimator)
        h = s["histogram"]
        matched = f"{s['matched']}/{s['scored']}"
        out.append(f"    {estimator:<6}{s['n']:>4}{matched:>14}"
                   f"{fmt(s['mean_error']):>10}{fmt(s['max_error']):>9}   "
                   f"<=1: {h['<=1']}  <=2: {h['<=2']}  <=3: {h['<=3']}  >3: {h['>3']}")
    return out


def report(rows, spike, args):
    estimators = spike.estimators_seen()
    out = ["Session reconstruction spike report (ROADMAP #027)",
           f"  {len(rows)} watch activities, {len(spike.recon)} RECON lines, "
           f"{len(qualifying(rows))} usable sessions"]
    if spike.buffered:
        out.append(f"  {spike.buffered} log lines came from the Storage buffer (BUF)"
                   + (f", and {spike.dropped} were dropped before they could be read" if spike.dropped else ""))
    if spike.max_hr:
        sources = sorted({m[2] for m in spike.max_hr})
        out.append(f"  max HR in the background came from: {', '.join(sources)}")

    out.append("")
    out.append("== Per session " + "=" * 62)
    for row in rows:
        out += session_block(row, estimators)
        out.append("")

    missed = [r for r in rows if not r.recon]
    tuning, holdout = split(rows, args.tuning_count)
    out.append("== Summary " + "=" * 66)
    out += summary_table(tuning, estimators, "Tuning set (choose the estimator here)")
    if args.estimator:
        out.append("")
        out += summary_table(holdout, estimators, f"Holdout (the verdict is taken on {args.estimator} alone)")
    else:
        out.append("")
        out.append(f"  Holdout: {len(holdout)} sessions, deliberately not summarised. Choose the estimator on")
        out.append("  the tuning set, write it in the spec's Verification section, then rerun with")
        out.append("  --estimator <id> to see the holdout and the verdict.")

    out.append("")
    out.append("== Trigger, history and budget " + "=" * 46)
    latencies = [r.trigger_latency for r in rows if r.trigger_latency is not None]
    if latencies:
        out.append(f"  Q1 trigger latency after the activity ends: min {min(latencies)} s, "
                   f"max {max(latencies)} s, over {len(latencies)} activities")
    out.append(f"  Q1 capture: {sum(1 for r in rows if r.trigger == 'completed')} by the completed event, "
               f"{sum(1 for r in rows if r.trigger == 'catchup')} by the catch-up, {len(missed)} missed")
    phantom = phantom_completions(rows, spike)
    out.append(f"  Q1 discards: {len(phantom)} COMPLETED events with no FIT activity"
               + (" (a discarded activity fires the trigger)" if phantom else ""))
    for source in sorted({p.source for p in spike.probes}):
        probes = [p for p in spike.probes if p.source == source]
        spans = [(p.newest - p.oldest) / 3600 for p in probes if p.oldest > 0 and p.newest > 0]
        intervals = [p.median_interval for p in probes if p.median_interval > 0]
        stale = [p.staleness for p in probes if p.staleness is not None]
        capped = [p for p in probes if p.capped]
        out.append(f"  Q3 {source}: {len(probes)} probes, samples {min(p.count for p in probes)}-"
                   f"{max(p.count for p in probes)}, span "
                   f"{fmt(min(spans) if spans else None)}-{fmt(max(spans) if spans else None)} h, "
                   f"median interval {fmt(min(intervals) if intervals else None, 0)}-"
                   f"{fmt(max(intervals) if intervals else None, 0)} s")
        if stale:
            out.append(f"     newest sample was {min(stale)}-{max(stale)} s old when read")
        if capped:
            out.append(f"     {len(capped)} probe(s) stopped at their own cap, so that span is "
                       "ours and not the watch's")
        gaps = [g for g in spike.gaps if g.source == source]
        if gaps:
            totals = [0] * max(len(g.buckets) for g in gaps)
            for g in gaps:
                for i, n in enumerate(g.buckets):
                    totals[i] += n
            out.append(f"     gaps: {Gaps(0, source, totals).text()}")
    for source in sorted({w[1] for w in spike.windows}):
        wins = [w for w in spike.windows if w[1] == source and w[2] > 0]
        if wins:
            out.append(f"  Q3 {source} inside sessions: "
                       + ", ".join(f"{local(w[0]):%d %b %H:%M} one sample per {w[3] / w[2]:.1f} s"
                                   f" ({w[4]} wake{'s' if w[4] != 1 else ''})" for w in wins[-6:]))
    if spike.budget:
        out.append(f"  Q6 background: peak {max(b.peak_bytes for b in spike.budget)} bytes of 65536, "
                   f"slowest {max(b.elapsed_ms for b in spike.budget)} ms of 30000")
    if spike.glance:
        out.append(f"  Q9 glance: peak {max(g[1] for g in spike.glance)} bytes of 65536")
    if spike.skipped:
        out.append(f"  Skipped by the watch: {len(spike.skipped)} "
                   + ", ".join(f"{s[1]}" for s in spike.skipped[:5]))

    out += answers_report(rows, spike)
    out += history_report(rows, spike)
    out += instrumentation_report(spike)
    out += step_report(spike)

    out.append("")
    out.append("== Verdict " + "=" * 66)
    if not args.estimator:
        out.append("  No verdict: rerun with --estimator <id> once the estimator is chosen on the tuning set.")
        out.append(f"  Estimators available: {', '.join(estimators)}")
    else:
        result, reasons, _ = verdict(holdout, args.estimator, missed)
        out.append(f"  {args.estimator} on {len(holdout)} holdout sessions: {result}")
        for reason in reasons:
            out.append(f"    - {reason}")
    return out


def history_report(rows, spike):
    """Q11, the gate: does the watch's activity history ever gain a new activity? Reconstruction
    reads the session's window from there, so if a finished activity never appears, no estimator
    can help and the answer is NO-GO whatever the heart-rate numbers say."""
    out = ["", "== Activity history freshness (Q11, the gate) " + "=" * 31]
    if not spike.uah:
        out.append("  No UAH lines: the history was never read, so the gate is untested.")
        return out

    newest = spike.newest_history_start()
    counts = [c[1] for c in spike.history_counts if c[1] is not None and c[1] >= 0]
    if counts:
        capped = any(c[2] for c in spike.history_counts)
        out.append(f"  Entries offered: {min(counts)}-{max(counts)}"
                   + (" (we stopped asking, so the watch may keep more)" if capped
                      else " (the watch ran out, so that is all it keeps)"))
    distinct = sorted({u[2] for u in spike.uah if u[2] and u[2] > 0})
    if distinct:
        out.append(f"  Distinct activities the history has ever offered: {len(distinct)}, "
                   f"from {local(distinct[0]):%d %b %Y} to {local(distinct[-1]):%d %b %Y}")

    last_read = max(u[0] for u in spike.uah)
    if newest:
        age_days = (last_read - newest) / 86400
        out.append(f"  Newest entry is {local(newest):%a %d %b %Y %H:%M}, "
                   f"{age_days:.1f} days old at the last read")

    first = spike.first_seen()
    since = [r for r in rows if first is not None and r.fit.end >= first]
    found = [r for r in since
             if any(abs(u[2] - r.start) <= START_TOLERANCE_S for u in spike.uah if u[2])]
    if not since:
        out.append("  No activity has been recorded since the spike's log begins, so the gate is")
        out.append("  still open. One short activity, then a pull, answers it.")
    else:
        out.append(f"  Activities recorded since the log begins: {len(since)}; "
                   f"of those, {len(found)} reached the history.")
        for row in since:
            mark = "in the history" if row in found else "NEVER appeared in the history"
            out.append(f"    {local(row.start):%a %d %b %H:%M}  {row.fit.sport:<10} {mark}")
        if not found:
            out.append("  GATE FAILED so far: reconstruction has nothing to rebuild from. Before")
            out.append("  spending wear days, settle whether the history ever updates at all.")
    return out


def instrumentation_report(spike):
    """Q12: is the spike able to record its own findings? A lost RECON line is a lost wear day."""
    out = ["", "== Instrumentation health (Q12) " + "=" * 45]
    out.append(f"  Lines recovered from the Storage buffer: {spike.buffered}"
               + (f"; {spike.dropped} were dropped before they could be read" if spike.dropped
                  else "; none were dropped"))
    whens = sorted(w for w in spike.whens if w)
    if whens:
        gap, gap_at = max(((b - a, a) for a, b in zip(whens, whens[1:])), default=(0, None))
        out.append(f"  The log covers {local(whens[0]):%a %d %b %H:%M} to {local(whens[-1]):%a %d %b %H:%M}")
        if gap > SILENCE_S:
            out.append(f"  LOST LOG: {gap / 3600:.1f} h with no line from {local(gap_at):%a %d %b %H:%M}. "
                       "The watch keeps about 10 KB of log, so pull more often, or the wake crashed")
    if spike.crashes:
        out.append(f"  CRASHES in CIQ_LOG: {len(spike.crashes)}: "
                   + "; ".join(f"{c[0]} {c[1]} in {c[2]}" for c in spike.crashes[:5]))
    else:
        out.append("  No spike crash in CIQ_LOG.")
    if spike.abandoned:
        out.append(f"  {len(spike.abandoned)} rebuild(s) abandoned after repeated failures: "
                   + ", ".join(f"{local(a[0]):%d %b %H:%M} {a[1]}" for a in spike.abandoned[:5]))
    if spike.truncated:
        out.append(f"  {len(spike.truncated)} window(s) hit the sample cap and were logged as "
                   "TRUNC rather than averaged: "
                   + ", ".join(f"{local(t[0]):%d %b %H:%M} {t[1]} kept {t[2]}"
                               for t in spike.truncated[:5]))
    if spike.store_failures:
        kinds = {}
        for _, which in spike.store_failures:
            kinds[which] = kinds.get(which, 0) + 1
        out.append("  Storage writes that threw: "
                   + ", ".join(f"{k} x{n}" for k, n in sorted(kinds.items())))
    else:
        out.append("  No Storage write threw.")
    out.append(f"  GLANCE lines: {len(spike.glance)} (one per launch; they share the log with "
               "the findings)")
    return out


def phantom_completions(rows, spike):
    """COMPLETED events with no FIT activity anywhere near them: a discarded activity, if the
    trigger fires for those."""
    ends = [r.fit.end for r in rows]
    return [c for c in spike.completed
            if not any(end <= c[0] <= end + 3600 for end in ends)]


def sane_epoch(value):
    """True for an epoch a local date can be made of. The simulator reports nonsense
    ActivityMonitor.History.startOfDay values (large negatives), and datetime.fromtimestamp
    raises on those, so every step day is screened before it is formatted."""
    return isinstance(value, int) and 0 < value < 4_000_000_000


def step_report(spike):
    """Q8: the step days the watch reported, grouped into programme weeks (Saturday to Friday)."""
    if not spike.steps:
        return []
    out = ["", "== Steps (Q8, #018) " + "=" * 57]
    unusable = [d for d in spike.steps if not sane_epoch(d.start_of_day)]
    by_day = {}
    for day in spike.steps:
        if not sane_epoch(day.start_of_day) or day.steps is None:
            continue
        # The latest reading for a day wins; today's count grows until midnight.
        existing = by_day.get(day.start_of_day)
        if existing is None or day.when > existing.when:
            by_day[day.start_of_day] = day
    weeks = {}
    for start_of_day, day in by_day.items():
        weeks.setdefault(week_start(local(start_of_day).date()), []).append(day)
    for week in sorted(weeks):
        out.append(f"  Week from {week:%a %d %b %Y}")
        for day in sorted(weeks[week], key=lambda d: d.start_of_day):
            marker = " (today at the time of reading)" if day.is_today else ""
            out.append(f"    {local(day.start_of_day):%a %d %b}  {day.steps:>6} steps  "
                       f"goal {fmt(day.goal)}{marker}   Garmin Connect: ______")
    includes_today = any(d.is_today is False and sane_epoch(d.start_of_day)
                         and local(d.start_of_day).date() == local(d.when).date()
                         for d in spike.steps)
    out.append(f"  History includes today as a history day: {'yes' if includes_today else 'no'}")
    if unusable:
        out.append(f"  {len(unusable)} history day(s) had an unusable startOfDay "
                   f"(e.g. {unusable[0].start_of_day}) and were skipped")
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--data", default=DEFAULT_DATA, help="folder with fit/ and logs/ (default: watch_data)")
    ap.add_argument("--fit", nargs="+", help="FIT files or folders (instead of <data>/fit)")
    ap.add_argument("--log", nargs="+", help="log files or folders (instead of <data>/logs)")
    ap.add_argument("--estimator", choices=ESTIMATORS,
                    help="the estimator chosen on the tuning set; required for a verdict")
    ap.add_argument("--tuning-count", type=int, default=DEFAULT_TUNING_COUNT,
                    help=f"sessions in the tuning set (default {DEFAULT_TUNING_COUNT})")
    ap.add_argument("--no-records", action="store_true",
                    help="skip decoding the FIT per-second samples (faster)")
    args = ap.parse_args(argv)

    logs = args.log or [os.path.join(args.data, "logs")]
    field_lines, spike_lines = [], []
    for path in log_files(logs):
        with open(path, encoding="utf-8", errors="replace") as f:
            field_lines += f.readlines()
    for path in spike_log_files(logs):
        with open(path, encoding="utf-8", errors="replace") as f:
            spike_lines += f.readlines()
    sessions, _ = parse_log(field_lines)
    spike = parse_spike_log(spike_lines)
    for folder in [p for p in logs if os.path.isdir(p)]:
        for path in sorted(glob.glob(os.path.join(folder, "CIQ_LOG*"))):
            with open(path, encoding="utf-8", errors="replace") as f:
                spike.crashes += parse_crash_log(f.readlines())

    activities = []
    for path in fit_files(args.fit or [os.path.join(args.data, "fit")]):
        activity, _ = read_fit(path)
        if activity:
            activities.append(activity)
    # Only activities the spike could have seen: before its first line there is nothing to
    # compare. Every kind of line counts, not just the reconstructions — with none of those, the
    # probe and step lines still say when the spike was watching.
    first = spike.first_seen()
    if first is not None:
        activities = [a for a in activities if a.end >= first - START_TOLERANCE_S]

    rows = match(activities, spike, sessions, want_records=not args.no_records)
    text = "\n".join(report(rows, spike, args))
    print(text)
    if not args.fit and not args.log and os.path.isdir(args.data):
        out_path = os.path.join(args.data, "spike_report.txt")
        with open(out_path, "w", encoding="utf-8") as f:
            f.write(text + "\n")
        print(f"\nSaved to {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
