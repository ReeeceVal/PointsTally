"""Quality report (ROADMAP #032): is the glance app's rebuild of each session right?

Reads the watch's FIT files, the glance app's log (the dev build's, which pull_watch.ps1 saves as
TALLYDEV_<name on the watch>.TXT, dev-channel; or a store install's, saved as
TALLYSTORE_<name>.TXT, store-log-name; docs/CHANNELS.md has which is which) or, on a
vivoactive 4, PointTally Widget's (TALLYWIDGET.TXT, #052, measured against its own wider band),
and, where it ran, the field's POINTTALLY log. It matches them by start time and keeps a ledger of every rebuilt
session in watch_data/quality/sessions.csv. The watch's log rotates, so the ledger is what lets
the evidence build up across pulls. Then it reports:

  - each session in this pull: the rebuilt average HR against the FIT file's, the band it had,
    and whether the FIT average would have scored the same
  - the calibration table over the whole ledger, per D-036 length bucket, measured against the
    bands in shared/source/PointsConfig.mc
  - capture: activities that were never rebuilt, and how soon the rebuilt ones were
  - answers and manual entries (#029), the stored weeks and the steps
  - health: the HEALTH counters, breaks in the journal's sequence, and crashes in CIQ_LOG

    py tools/quality_report.py
    py tools/quality_report.py --fit <file/folder> ... --log <folder> ... --ledger <file.csv>

Nothing here re-implements the rules. Points come from the watch's own RECON and SESSION lines,
and tier boundaries from the boundary columns the watch logged (D-015). The report measures the
bands; changing them is a `rules` PR (D-036, the #032 spec).
"""
import argparse
import csv
import glob
import math
import os
import re
import sys
from dataclasses import dataclass, field
from datetime import date

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_sessions import (DEFAULT_DATA, REPO_ROOT, START_TOLERANCE_S, fit_files, fmt_dur,  # noqa: E402
                            local, log_files, parse_log, read_fit, week_start)
from fit_session import FIT_EPOCH, INVALID_U8, RECORD, parse  # noqa: E402
import personal_api  # noqa: E402  (ROADMAP personal-api: reads only what fetch stored, no network)
import version as app_version  # noqa: E402

# The estimator the production app logs. The spike logged four; their lines still parse.
ESTIMATOR = "SH-M"
POINTS_CONFIG = os.path.join(REPO_ROOT, "shared", "source", "PointsConfig.mc")
# A length bucket needs this many sessions before the report recommends a new band (the #032
# spec, agreed 11 Oct), and the recommendation is the narrowest band that covered them all plus
# this margin.
EVIDENCE_BAR = 10
BAND_MARGIN_BPM = 1
# Memory and time limits on the VA5, for the HEALTH counters (#016's spec).
GLANCE_LIMIT_BYTES = 65536
BACKGROUND_LIMIT_BYTES = 65536
WAKE_LIMIT_MS = 30000
# Rebuild.TRIGGER_*, in order.
TRIGGERS = ["an activity", "the hourly wake", "the app opening", "a steps event"]
# Health.H_*, in order, after the HEALTH line's own time. Part B of #032 appends killed, waiting
# and app_peak; history-walk-cap appends history.
HEALTH_FIELDS = ["last_wake", "trigger", "wakes", "chunks", "abandons", "store_fails", "newest",
                 "glance_peak", "bg_peak", "bg_ms", "killed", "waiting", "app_peak", "history"]
# Rebuild.MAX_HISTORY_WALK: a history count above it means the walk stopped before the newest.
MAX_HISTORY_WALK = 400
# Per app: its log file names on the watch, the AppTraits.mc that holds its BAND_PERCENT, and how
# CIQ_LOG names it. The glance app's are the spike's (kept by a watch that had it) and its own.
# PointTally Widget's (ROADMAP #052) sessions have a wider band and 2-minute samples, so they are
# calibrated apart from the glance app's: each ledger row says which app rebuilt it.
APPS = {
    "glance": {"files": ("RECONSPIKE", "TALLY"),
               "traits": os.path.join(REPO_ROOT, "apps", "glance", "source", "AppTraits.mc"),
               "crash_apps": ("Recon Spike", "Tally Dev"), "title": "the glance app"},
    "widget": {"files": ("TALLYWIDGET",),
               "traits": os.path.join(REPO_ROOT, "apps", "widget", "source", "AppTraits.mc"),
               "crash_apps": ("PointTally Widget",), "title": "PointTally Widget"},
    # PointTally API (api-watch-spike) rebuilds as the glance app does, beside it on the same
    # watch, so its rows are its own: read it with --app api.
    "api": {"files": ("TALLYAPI",),
            "traits": os.path.join(REPO_ROOT, "apps", "api", "source", "AppTraits.mc"),
            "crash_apps": ("PointTally API",), "title": "PointTally API"},
}
# How pull_watch.ps1 saves a store install's log: its generated name after this (store-log-name).
STORE_PREFIX = "TALLYSTORE_"
# How it saves the dev build's (dev-channel): its name on the watch (ReconSpike, TALLY) after this.
DEV_PREFIX = "TALLYDEV_"
# The sideloaded copy's source name: the dev build (dev-channel), once called the kit copy. "kit"
# is still taken for --source.
DEV = "dev"
# The build a HEALTH line's version names after its "+" (dev-channel): 1.0.1+dev.3f2a9c1,
# 1.0.1+beta, 1.0.1+release. Lines from before it have none.
BUILD_SUFFIX_RE = re.compile(r"^(?P<version>[^+]+)\+(?P<build>dev|beta|release)(?:\.(?P<commit>[\w-]+))?$")


# ---------------------------------------------------------------- log records

@dataclass
class Recon:
    start: int
    estimator: str
    samples: int
    avg_hr: "float | None"     # None when the window had no valid samples
    duration: int              # timer seconds, from the activity history
    distance: "int | None"
    sport: "int | None"
    max_hr: int
    points: int                # the estimate: the low end while the session is tentative
    reason: str
    lower_bpm: "float | None"  # the average HR at which this session would drop a tier
    upper_bpm: "float | None"  # ... and rise one; None when there is no tier that way
    low: "int | None" = None   # the points at the ends of the band (D-033); None on spike lines
    high: "int | None" = None
    flags: int = 0
    version: str = ""          # the build that printed it: its print's HEALTH line says (#046)

    @property
    def minutes(self):
        return self.duration // 60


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
class StepDay:
    when: int
    start_of_day: int
    steps: "int | None"


@dataclass
class Week:
    """A WEEK line: a week's stored tally, written when it changes until it freezes."""
    start: int
    goal: int
    low: int
    high: int
    days: list   # Saturday to Friday
    manual: int


@dataclass
class Journal:
    """A JOURNAL line: which journal sequence numbers one print covered, and how many lines the
    Storage budget has evicted so far."""
    when: int
    first: int
    last: int
    evicted: int


@dataclass
class GlanceLog:
    recon: list = field(default_factory=list)
    completed: list = field(default_factory=list)      # (when, sport, sub_sport)
    confirms: list = field(default_factory=list)       # Confirm, in log order
    manual: list = field(default_factory=list)         # Manual, in log order
    steps: list = field(default_factory=list)
    weeks: list = field(default_factory=list)          # Week, in log order
    health: list = field(default_factory=list)         # dicts of HEALTH_FIELDS, in log order
    versions: list = field(default_factory=list)       # the HEALTH lines' versions, each once (#046)
    builds: list = field(default_factory=list)         # the builds they name (dev, beta, release), in order
    journal: list = field(default_factory=list)        # Journal, in log order
    abandoned: list = field(default_factory=list)      # (start, samples read) given up on
    store_failures: list = field(default_factory=list)  # (when, which Storage write threw)
    killed: list = field(default_factory=list)         # KILLED lines' times (#032 part B)
    crashes: list = field(default_factory=list)        # (time text, error, function) from CIQ_LOG
    whens: list = field(default_factory=list)          # the time of every line that carries one

    def recon_for(self, start):
        """The rebuild for a session, preferring the production estimator over the spike's."""
        found = [r for r in self.recon if abs(r.start - start) <= START_TOLERANCE_S]
        preferred = [r for r in found if r.estimator == ESTIMATOR]
        return (preferred or found or [None])[-1]

    def first_seen(self):
        """The earliest time on any line: roughly when the log begins. The watch's log rotates,
        so this moves later between pulls; the ledger remembers what came before."""
        whens = [w for w in self.whens if w]
        return min(whens) if whens else None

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

    def latest_weeks(self):
        """Each week's last WEEK line, oldest first."""
        by_start = {}
        for w in self.weeks:
            by_start[w.start] = w
        return [by_start[s] for s in sorted(by_start)]


def maybe_int(text):
    try:
        return int(text)
    except ValueError:
        return None


def unknown_to_none(value, unknown=-1):
    return None if value is None or value == unknown else value


def bpm_x10(value):
    return None if value is None or value < 0 else value / 10


# Line kinds whose first field is the time the line was written (the others carry a session's
# start there).
TIMED_KINDS = {"COMPLETED", "UAH", "STEPS", "MAXHR", "MIGRATE", "REGISTER_FAIL", "STOREFAIL",
               "CONFIRM", "MANUAL", "HEALTH", "JOURNAL", "NOTIFY", "STEPSWAKE", "KILLED",
               "GLANCE", "HRPROBE", "DUMP", "HISTCAP", "RESCORE"}


def parse_glance_log(lines):
    """The glance app's log records. Lines the spike dumped from its Storage buffer arrive with a
    "BUF," prefix; it is stripped, and exact duplicates are dropped, so a line that reached the
    file directly and was also buffered, or was reprinted by Write log, counts once. JOURNAL and
    HEALTH lines are kept every time: their repeats are the record of each print."""
    log = GlanceLog()
    seen = set()
    # RECON lines waiting for a version: the HEALTH line that ends each print names the build
    # that printed them (#046). A line reprinted by Write log was counted at its first print.
    unversioned = []
    for raw in lines:
        text = raw.strip().strip("\x00")
        if text.startswith("BUF,"):
            text = text[4:]
        parts = text.split(",")
        kind = parts[0]
        if not text or (text in seen and kind not in ("JOURNAL", "HEALTH")):
            continue
        seen.add(text)
        numbers = [maybe_int(p) for p in parts[1:]]
        if kind in TIMED_KINDS and numbers and numbers[0]:
            log.whens.append(numbers[0])

        # RECON: 13 fields on the spike's lines, 16 since #016 (low, high, flags).
        if kind == "RECON" and len(parts) >= 13 and numbers[0] is not None:
            extra = len(parts) >= 16 and None not in numbers[12:15]
            log.recon.append(Recon(
                start=numbers[0], estimator=parts[2], samples=numbers[2] or 0,
                avg_hr=bpm_x10(numbers[3]), duration=numbers[4] or 0,
                distance=unknown_to_none(numbers[5]), sport=unknown_to_none(numbers[6]),
                max_hr=numbers[7] or 0, points=numbers[8] or 0, reason=parts[10],
                lower_bpm=bpm_x10(numbers[10]) if numbers[10] else None,
                upper_bpm=bpm_x10(numbers[11]) if numbers[11] else None,
                low=numbers[12] if extra else None, high=numbers[13] if extra else None,
                flags=numbers[14] if extra else 0))
            unversioned.append(log.recon[-1])
        elif kind == "CONFIRM" and len(parts) >= 13 and None not in numbers[:2] + numbers[3:12]:
            log.confirms.append(Confirm(
                when=numbers[0], start=numbers[1], kind=parts[3], line=unknown_to_none(numbers[3]),
                from_bpm=numbers[4], to_bpm=numbers[5], rebuilt_x10=numbers[6], old_low=numbers[7],
                old_high=numbers[8], low=numbers[9], high=numbers[10], max_hr=numbers[11]))
        elif kind == "MANUAL" and len(parts) >= 7 and None not in numbers[:2] + numbers[3:6]:
            log.manual.append(Manual(numbers[0], numbers[1], parts[3], numbers[3], numbers[4], numbers[5]))
        elif kind == "COMPLETED" and len(parts) >= 4:
            log.completed.append((numbers[0], unknown_to_none(numbers[1]), unknown_to_none(numbers[2])))
        elif kind == "STEPS" and len(parts) >= 4:
            log.steps.append(StepDay(numbers[0], numbers[1], unknown_to_none(numbers[2])))
        elif kind == "WEEK" and len(parts) >= 13 and None not in numbers[:12]:
            log.weeks.append(Week(numbers[0], numbers[1], numbers[2], numbers[3], numbers[4:11], numbers[11]))
        elif kind == "HEALTH" and len(parts) >= 3 and numbers[0] is not None:
            values = {"when": numbers[0]}
            values.update(zip(HEALTH_FIELDS, numbers[1:]))
            # The version is the last column, after every counter; lines before #046 have none,
            # and lines before dev-channel no build.
            version, build = split_version(parts[-1])
            if app_version.parse(version):
                values["version"] = version
                if version not in log.versions:
                    log.versions.append(version)
                if build:
                    values["build"] = build
                    log.builds.append(build)
                for recon in unversioned:
                    recon.version = version
                unversioned = []
            log.health.append(values)
        elif kind == "JOURNAL" and len(parts) >= 5 and None not in numbers[:4]:
            log.journal.append(Journal(*numbers[:4]))
        elif kind == "ABANDON" and len(parts) >= 4:
            log.abandoned.append((numbers[0], numbers[2] or 0))
        elif kind == "STOREFAIL" and len(parts) >= 3:
            log.store_failures.append((numbers[0], parts[2]))
        elif kind == "KILLED" and len(parts) >= 2:
            log.killed.append(numbers[0])
    return log


def split_version(text):
    """(version, build) from a HEALTH line's last column: ("1.0.1", "dev") from
    1.0.1+dev.3f2a9c1, ("1.0.1", None) from a line from before dev-channel."""
    m = BUILD_SUFFIX_RE.match(text.strip())
    return (m.group("version"), m.group("build")) if m else (text.strip(), None)


def parse_crash_log(lines, files=APPS["glance"]["files"], apps=APPS["glance"]["crash_apps"]):
    """(time, error, first function) for each crash in a CIQ_LOG file that came from the glance
    app: matched by its file name (the field shares the app name PointTally), or by the spike's
    app name."""
    crashes, entry = [], None
    for raw in lines:
        line = raw.strip()
        if line.startswith("Error:"):
            entry = {"error": line[6:].strip().strip("'")}
        elif entry is not None and line.startswith("Time:"):
            entry["time"] = line[5:].strip()
        elif entry is not None and line.startswith("Filename:"):
            entry["file"] = line[9:].strip()
        elif entry is not None and line.startswith("Appname:"):
            entry["app"] = line[8:].strip()
        elif entry is not None and line.startswith("Function:") and "function" not in entry:
            entry["function"] = line[9:].strip()
            if entry.get("file", "").upper() in files or entry.get("app") in apps:
                crashes.append((entry.get("time", "?"), entry["error"], entry["function"]))
    return crashes


def store_name(path):
    """The store install's generated name (GBQA5923) when this is its log as pull_watch.ps1
    saves it (TALLYSTORE_GBQA5923.TXT), else None."""
    name = os.path.basename(path).upper()
    if not name.startswith(STORE_PREFIX):
        return None
    rest = os.path.splitext(name[len(STORE_PREFIX):])[0]
    # Pulls before dev-channel took the API test build for a store install
    # (TALLYSTORE_TallyApi.TXT): a sideloaded app's own name is never a store install's.
    if any(rest.startswith(n) for a in APPS.values() for n in a["files"]):
        return None
    return rest or None


def log_owner(path):
    """The app whose log file this is, by the longest of APPS' names it starts with (so
    TALLYWIDGET.TXT is the widget's, not the glance app's TALLY), or None. A store install's log
    is the glance app's. The watch writes mixed case (ReconSpike.TXT), so the match ignores
    case."""
    if store_name(path):
        return "glance"
    name = os.path.basename(path).upper()
    if name.startswith(STORE_PREFIX):
        name = name[len(STORE_PREFIX):]
    owners = [(len(n), app) for app, a in APPS.items() for n in a["files"] if name.startswith(n)]
    return max(owners)[1] if owners else None


def bak_first(paths):
    """A rotated .BAK before the live .TXT (as check_sessions does)."""
    return sorted(paths, key=lambda f: (not f.upper().endswith(".BAK"), f))


def log_sources(logs, app="glance"):
    """The app's log files per copy of it on the watch: "dev" for the sideloaded build (in each
    folder its names in APPS' order, for the glance app RECONSPIKE, its name on a watch that had
    the spike, before TALLY, each after TALLYDEV_ in a pull since dev-channel) and each store
    install by its name. Within each a .BAK comes before the .TXT. A file given by name is read
    whatever it is called, as the copy its name says."""
    sources = {}
    for p in logs:
        if os.path.isdir(p):
            entries = [e for e in sorted(os.listdir(p)) if log_owner(e) == app]
            for name in APPS[app]["files"]:
                found = [os.path.join(p, e) for e in entries if not store_name(e)
                         and _unprefixed(e).startswith(name)]
                sources.setdefault(DEV, []).extend(bak_first(found))
            for e in entries:
                if store_name(e):
                    sources.setdefault(store_name(e), []).append(os.path.join(p, e))
        elif os.path.exists(p):
            sources.setdefault(store_name(p) or DEV, []).append(p)
    return {k: (v if k == DEV else bak_first(v)) for k, v in sources.items() if v}


def _unprefixed(name):
    """A log's name on the watch: TALLYDEV_RECONSPIKE.TXT is RECONSPIKE.TXT, and an old pull's
    TALLYSTORE_TALLYAPI.TXT (the API build, taken for a store install) is TALLYAPI.TXT."""
    name = name.upper()
    if name.startswith(DEV_PREFIX):
        return name[len(DEV_PREFIX):]
    if name.startswith(STORE_PREFIX) and not store_name(name):
        return name[len(STORE_PREFIX):]
    return name


# ---------------------------------------------------------------- which build wrote each log

BUILDS_FILE = "BUILDS.txt"


def last_health(path):
    """(time, version column) of a log's last HEALTH line, or (None, None) when it has none."""
    found = (None, None)
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            parts = line.strip().split(",")
            if parts[0] == "HEALTH" and len(parts) >= 3 and maybe_int(parts[1]):
                # Lines before #046 end with a counter, not a version.
                version = parts[-1] if app_version.parse(split_version(parts[-1])[0]) else None
                found = (int(parts[1]), version)
    return found


def build_of(name, version_column):
    """Which build wrote a log, in words, from its saved name and its last HEALTH line's version."""
    _, build = split_version(version_column or "")
    owner = log_owner(name)
    if name.upper().startswith("POINTTALLY"):
        return "the data field"
    if store_name(name):
        return f"store {build}" if build in ("beta", "release") else "store (its build not logged yet)"
    if owner == "glance":
        return "dev"
    if owner == "widget":
        return "widget (sideloaded)"
    if owner == "api":
        return "API test build (sideloaded)"
    if version_column:
        # HEALTH lines are the glance app's alone: a store install whose settings are gone.
        return "glance app, install not found"
    return "not matched to an app in this pull"


def builds_table(folder):
    """BUILDS.txt's text: each app log in a pulled logs folder, with the build that wrote it
    (dev-channel), so nothing read from a log is taken for another build's."""
    out = ["Which build wrote each app log in this pull (dev-channel; docs/CHANNELS.md says what each is).",
           "Written by pull_watch.ps1. The store's builds log their build from dev-channel on, the dev build too.",
           "",
           f"{'saved as':<30} {'on the watch':<18} {'build':<34} {'last HEALTH':<17} version"]
    for name in sorted(os.listdir(folder)):
        if not name.upper().endswith(".TXT") or name == BUILDS_FILE:
            continue
        when, version = last_health(os.path.join(folder, name))
        on_watch = name[len(DEV_PREFIX):] if name.upper().startswith(DEV_PREFIX) else (
            name[len(STORE_PREFIX):] if name.upper().startswith(STORE_PREFIX) else name)
        stamp = f"{local(when):%Y-%m-%d %H:%M}" if when else "none"
        out.append(f"{name:<30} {on_watch:<18} {build_of(name, version):<34} {stamp:<17} {version or '-'}")
    if len(out) == 4:
        out.append("No log in this pull.")
    out += ["",
            "'Install not found': a glance app log on the watch whose install this pull didn't find (an old",
            "store install, removed). 'Not matched': another app's log. Never read either as the current build's."]
    return "\n".join(out) + "\n"


def write_builds(folder):
    """Writes BUILDS.txt into a pulled logs folder and returns its text."""
    text = builds_table(folder)
    with open(os.path.join(folder, BUILDS_FILE), "w", encoding="utf-8") as f:
        f.write(text)
    return text


def last_written(paths):
    """The newest time any line of these logs carries (a line's second field), or 0 when they
    hold no line with one, as a freshly made log doesn't."""
    newest = 0
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                parts = line.strip().split(",")
                value = maybe_int(parts[1]) if len(parts) > 1 else None
                if value and value > newest:
                    newest = value
    return newest


def weekly_app_log(paths):
    """Whether these are Weekly Points' logs (weekly-app): it shares the glance app's settings, so a
    pull takes it for a store install, but it logs OPEN lines and no sessions to report on."""
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as f:
            if any(re.match(r"OPEN,\d+,", line) for line in f):
                return True
    return False


def choose_source(sources, wanted=None):
    """Which copy's log the report reads: wanted ("dev", or "kit" as it was called, "store" or a
    store install's name); else a store install's once its log has lines (the store beta is the
    daily driver, dev-channel), else the dev build's. Reading both would count every activity
    twice, since both rebuild it. With several store installs (the beta and the release), the one
    written to last. Weekly Points' log is never picked."""
    wanted = wanted.lower() if wanted else wanted
    if wanted in (DEV, "kit"):
        return DEV
    if wanted and wanted != "store":
        return wanted.upper()
    stores = {k: last_written(v) for k, v in sources.items() if k != DEV and not weekly_app_log(v)}
    pool = {k: t for k, t in stores.items() if t > 0} or (stores if wanted == "store" else {})
    return max(pool, key=lambda k: (pool[k], k)) if pool else DEV


def build_name(source, log=None):
    """Which build a copy is, in words: "the dev build", or "the store install GBQA5923 (beta)"
    with the build its HEALTH lines name, where they name one."""
    if source == DEV:
        return "the dev build"
    built = log.builds[-1] if log is not None and log.builds else None
    return f"the store install {source}" + (f" ({built})" if built in ("beta", "release") else "")


def app_log_files(logs, app="glance", source=None):
    """The log files the report reads: those of the copy choose_source picks, or of source."""
    sources = log_sources(logs, app)
    return sources.get(source or choose_source(sources), [])


def detect_app(logs):
    """Which app's logs these are, from the folders' files and any file given by name: the
    widget's when only its log is there (a vivoactive 4 has no glance app), else the glance
    app's."""
    owners = set()
    for p in logs:
        names = os.listdir(p) if os.path.isdir(p) else [p] if os.path.exists(p) else []
        owners.update(log_owner(n) for n in names)
    return "widget" if "widget" in owners and "glance" not in owners else "glance"


# ---------------------------------------------------------------- the bands, from PointsConfig

def band_percent(app="glance"):
    """The app's AppTraits.BAND_PERCENT: how much wider than PointsConfig's its band is."""
    path = APPS[app]["traits"]
    with open(path, encoding="utf-8") as f:
        m = re.search(r"BAND_PERCENT\s*=\s*(\d+)", f.read())
    if not m:
        raise ValueError(f"BAND_PERCENT not found in {path}")
    return int(m.group(1))


def read_bands(path=POINTS_CONFIG, percent=100):
    """[(from_minutes, band_bpm)], longest first, as Classifier.rebuiltBand looks them up, scaled
    by percent and rounded up as Rebuild.band does. Read from the source, so the report always
    measures the bands the app actually uses."""
    with open(path, encoding="utf-8") as f:
        text = f.read()

    def array(name):
        m = re.search(name + r"\s*=\s*\[([^\]]*)\]", text)
        if not m:
            raise ValueError(f"{name} not found in {path}")
        return [int(v) for v in m.group(1).split(",")]

    pairs = list(zip(array("REBUILT_BAND_FROM_MINUTES"),
                     [(bpm * percent + 99) // 100 for bpm in array("REBUILT_BAND_BPM")]))
    return sorted(pairs, reverse=True)


def band_for(minutes, bands):
    for from_minutes, bpm in bands:
        if minutes >= from_minutes:
            return bpm
    return bands[-1][1]


def bucket_label(from_minutes, bands):
    edges = sorted(f for f, _ in bands)
    i = edges.index(from_minutes)
    if i == len(edges) - 1:
        return f"{from_minutes}+ min"
    if from_minutes == 0:
        return f"under {edges[i + 1]} min"
    return f"{from_minutes}-{edges[i + 1] - 1} min"


def bucket_of(minutes, bands):
    for from_minutes, _ in bands:
        if minutes >= from_minutes:
            return from_minutes
    return bands[-1][0]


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
    """One watch activity, with everything this pull knows about it."""
    fit: object
    recon: "Recon | None" = None
    session: object = None          # the field's SESSION line, where the field ran
    confirm: "Confirm | None" = None  # the user's standing answer (ROADMAP #029)
    latency: "int | None" = None    # seconds from the activity's end to its COMPLETED event
    record_mean: "float | None" = None
    api_avg: "float | None" = None  # Garmin's Personal API average HR (ROADMAP personal-api)

    @property
    def start(self):
        return self.fit.start

    def error(self):
        """The rebuilt average HR minus the FIT file's, in bpm. None if either is missing."""
        if self.recon is None or self.recon.avg_hr is None or self.fit.avg_hr is None:
            return None
        return self.recon.avg_hr - self.fit.avg_hr

    def fit_scores(self):
        """How the FIT file's average would score against the rebuilt estimate: "same", "lower"
        or "higher", from the boundaries the watch logged. None when there's nothing to compare."""
        if self.recon is None or self.recon.avg_hr is None or self.fit.avg_hr is None:
            return None
        lower, upper = self.recon.lower_bpm, self.recon.upper_bpm
        if lower is not None and self.fit.avg_hr <= lower:
            return "lower"
        if upper is not None and self.fit.avg_hr >= upper:
            return "higher"
        return "same"

    def answer_contradicts_fit(self):
        """True when the FIT file's average HR is outside the window the user's answers left: a
        misread of the watch's history, or a band that failed. None when there's nothing to compare."""
        if self.confirm is None or self.fit.avg_hr is None:
            return None
        return not self.confirm.from_bpm <= self.fit.avg_hr <= self.confirm.to_bpm

    def api_error(self):
        """The Personal API's average HR minus the FIT file's, in bpm. None if either is missing."""
        if self.api_avg is None or self.fit.avg_hr is None:
            return None
        return self.api_avg - self.fit.avg_hr


def match(activities, log, sessions, want_records=True, api=()):
    """One Row per FIT activity, oldest first, with its rebuild and field records attached, and
    the Personal API's average HR from api, [(start, avg HR)], matched by start as the field is."""
    rows = []
    for fit in sorted(activities, key=lambda a: a.start):
        row = Row(fit=fit, recon=log.recon_for(fit.start), confirm=log.answer_for(fit.start))
        candidates = [s for s in sessions if abs(s.start - fit.start) <= START_TOLERANCE_S]
        row.session = min(candidates, key=lambda s: abs(s.start - fit.start), default=None)
        near = [a for a in api if abs(a[0] - fit.start) <= START_TOLERANCE_S]
        row.api_avg = min(near, key=lambda a: abs(a[0] - fit.start), default=(None, None))[1]
        completed = [c[0] for c in log.completed if c[0] and fit.end <= c[0] <= fit.end + 3600]
        if completed:
            row.latency = int(min(completed) - fit.end)
        if want_records and row.recon is not None:
            row.record_mean = record_mean_hr(fit.path, fit.start, fit.end)
        rows.append(row)
    return rows


# ---------------------------------------------------------------- the ledger

LEDGER_FIELDS = ["start", "app", "when", "sport", "minutes", "samples", "rebuilt_avg", "fit_avg",
                 "fit_record_mean", "field_avg", "field_points", "error", "band", "inside_band",
                 "low", "points", "high", "reason", "fit_scores", "answer", "first_seen", "last_seen",
                 "version", "api_avg", "channel"]


def ledger_app(entry):
    """The app that rebuilt a ledger entry: rows from before the widget have none, and were all
    the glance app's."""
    return entry.get("app") or "glance"


def app_entries(ledger, app):
    """The ledger entries the app rebuilt, keyed by start as the ledger is."""
    return {k: e for k, e in ledger.items() if ledger_app(e) == app}


def ledger_row(row, bands, today, app="glance", channel=""):
    recon = row.recon
    error = row.error()
    band = band_for(recon.minutes, bands)
    return {
        "start": recon.start,
        "app": app,
        "when": f"{local(row.start):%Y-%m-%d %H:%M}",
        "sport": row.fit.sport,
        "minutes": recon.minutes,
        "samples": recon.samples,
        "rebuilt_avg": fmt(recon.avg_hr, 1, ""),
        "fit_avg": fmt(row.fit.avg_hr, 0, ""),
        "fit_record_mean": fmt(row.record_mean, 2, ""),
        "field_avg": fmt(row.session.avg_hr if row.session else None, 0, ""),
        "field_points": fmt(row.session.points if row.session else None, 0, ""),
        "error": fmt(error, 1, ""),
        "band": band,
        "inside_band": "" if error is None else ("yes" if abs(error) <= band else "no"),
        "low": fmt(recon.low, 0, ""),
        "points": recon.points,
        "high": fmt(recon.high, 0, ""),
        "reason": recon.reason,
        "fit_scores": row.fit_scores() or "",
        "answer": row.confirm.window() if row.confirm else "",
        "first_seen": today,
        "last_seen": today,
        "version": recon.version,
        "api_avg": fmt_bpm(row.api_avg),
        # Which build's log it came from (dev-channel): dev, beta, release, or store when a store
        # install's log names no build. Rows from before it have none.
        "channel": channel,
    }


def fmt_bpm(value):
    """A heart rate as the API gives it (112.0), written as the FIT file's are (112)."""
    if value is None:
        return ""
    return str(int(value)) if float(value).is_integer() else f"{value:.1f}"


def read_ledger(path):
    if not os.path.exists(path):
        return {}
    with open(path, encoding="utf-8", newline="") as f:
        return {int(r["start"]): r for r in csv.DictReader(f) if maybe_int(r.get("start", ""))}


def update_ledger(ledger, rows, bands, today, app="glance", channel=""):
    """Upserts one entry per rebuilt session in this pull, labelled with the app that rebuilt it.
    A pull's newer facts replace older ones, an empty value never overwrites a known one,
    first_seen is kept, and entries that have rotated out of the log stay. Returns the ledger.

    Every build on the watch rebuilds the same activity (dev-channel), under the same start: an
    entry stays the build's that first wrote it, so another build's rebuild never blends into it
    (see same_build)."""
    for row in rows:
        if row.recon is None:
            continue
        new = ledger_row(row, bands, today, app, channel)
        old = ledger.get(new["start"])
        if old is not None and not same_build(old.get("channel", ""), channel):
            continue
        if old is not None:
            for key, value in old.items():
                if key in new and new[key] in ("", None) and value not in ("", None):
                    new[key] = value
            new["first_seen"] = old.get("first_seen") or today
            # The build that first printed it, not one that reprinted it after an upgrade.
            new["version"] = old.get("version") or new["version"]
        ledger[new["start"]] = {k: str(v) for k, v in new.items()}
    return ledger


def same_build(old, new):
    """Whether a ledger entry written from channel `old` may take a pull's facts from channel
    `new`. An empty channel (an entry from before dev-channel, or a caller that names none) and
    "store" (a store install whose log names no build yet, so it may be beta or release) match
    any store build; dev never matches a store build, nor beta release."""
    if not old or not new or old == new:
        return True
    return "store" in (old, new) and DEV not in (old, new)


def fill_api(ledger, api):
    """Gives entries from earlier pulls the Personal API's average HR, matched by start, where
    they have none yet. Returns the ledger."""
    for start, entry in ledger.items():
        if entry.get("api_avg", "") != "":
            continue
        near = [a for a in api if a[1] is not None and abs(a[0] - start) <= START_TOLERANCE_S]
        if near:
            entry["api_avg"] = fmt_bpm(min(near, key=lambda a: abs(a[0] - start))[1])
    return ledger


def write_ledger(path, ledger):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=LEDGER_FIELDS, extrasaction="ignore")
        writer.writeheader()
        for start in sorted(ledger):
            writer.writerow(ledger[start])


# ---------------------------------------------------------------- report

def fmt(value, digits=1, unknown="?"):
    if value is None:
        return unknown
    if isinstance(value, float):
        return f"{value:.{digits}f}"
    return str(value)


def section(title):
    return ["", f"== {title} " + "=" * max(3, 74 - len(title))]


def session_block(row, bands):
    fit, recon = row.fit, row.recon
    out = [f"  {local(row.start):%a %d %b %Y %H:%M}  {fit.sport:<10} {fmt_dur(fit.elapsed):>8}  "
           f"FIT avg HR {fmt(fit.avg_hr)}"
           + (f" (per-second mean {row.record_mean:.1f})" if row.record_mean is not None else "")
           + (f"  rebuilt {row.latency} s after the end" if row.latency is not None else "")
           + (f"  API {fmt_bpm(row.api_avg)} ({row.api_error():+g} vs FIT)"
              if row.api_error() is not None else "")]
    error = row.error()
    band = band_for(recon.minutes, bands)
    inside = "" if error is None else (" inside the band" if abs(error) <= band else "  OUTSIDE THE BAND")
    out.append(f"      rebuilt {fmt(recon.avg_hr)} (n={recon.samples}), error {fmt(error, 1, 'n/a')} bpm, "
               f"band +/-{band}{inside}")
    points = (f"{recon.low}-{recon.high}" if recon.low is not None and recon.high is not None
              and recon.high != recon.low else str(recon.points))
    scores = row.fit_scores()
    verdict = {"same": "the FIT average scores the same",
               "lower": "THE FIT AVERAGE SCORES LOWER", "higher": "the FIT average scores higher",
               None: "no FIT average to compare"}[scores]
    out.append(f"      {points} points [{recon.reason}], {verdict}")
    if row.session is not None:
        out.append(f"      field: avg HR {fmt(row.session.avg_hr)}, {row.session.points} points "
                   f"[{row.session.reason}]")
    if row.confirm is not None:
        c = row.confirm
        out.append(f"      answered: {c.window()}, {c.low}{'' if c.high == c.low else '-' + str(c.high)} points"
                   + ("  FIT AVERAGE OUTSIDE THE ANSWER" if row.answer_contradicts_fit() else ""))
    return out


def calibration_rows(ledger, bands):
    """Per length bucket, over the given ledger entries (one app's, from app_entries):
    (from_minutes, n, mean error, worst |error|, covered, band now, narrowest band that covered
    every session)."""
    out = []
    for from_minutes, band in sorted(bands):
        errors = []
        for entry in ledger.values():
            minutes, error = maybe_int(entry.get("minutes", "")), entry.get("error", "")
            if minutes is None or error == "" or bucket_of(minutes, bands) != from_minutes:
                continue
            errors.append(float(error))
        worst = max((abs(e) for e in errors), default=None)
        out.append((from_minutes, len(errors), sum(errors) / len(errors) if errors else None, worst,
                    sum(1 for e in errors if abs(e) <= band), band,
                    None if worst is None else math.ceil(worst - 1e-9)))
    return out


def calibration_report(ledger, bands, app="glance"):
    own = app_entries(ledger, app)
    out = section(f"Calibration, over the ledger ({len(own)} sessions from {APPS[app]['title']})")
    out.append("  Error is rebuilt minus FIT average HR, in bpm; negative reads low.")
    out.append(f"    {'length':<14}{'n':>4}{'bias':>8}{'worst':>8}{'covered':>10}{'band':>7}{'needed':>8}")
    all_errors = []
    rows = calibration_rows(own, bands)
    for from_minutes, n, bias, worst, covered, band, needed in rows:
        out.append(f"    {bucket_label(from_minutes, bands):<14}{n:>4}{fmt(bias, 1, '-'):>8}"
                   f"{fmt(worst, 1, '-'):>8}{f'{covered}/{n}':>10}{f'+/-{band}':>7}"
                   f"{('+/-' + str(needed)) if needed is not None else '-':>8}")
    for from_minutes, n, bias, worst, covered, band, needed in rows:
        label = bucket_label(from_minutes, bands)
        if covered < n:
            out.append(f"  {label}: {n - covered} session(s) OUTSIDE the +/-{band} band. Review D-036 now.")
        elif n >= EVIDENCE_BAR:
            recommended = needed + BAND_MARGIN_BPM
            change = "keep it" if recommended == band else f"recommend +/-{recommended}"
            out.append(f"  {label}: {n} sessions, enough to revisit D-036: {change} (now +/-{band}).")
        else:
            out.append(f"  {label}: {EVIDENCE_BAR - n} more session(s) before revisiting D-036.")
    for entry in own.values():
        if entry.get("error", "") != "":
            all_errors.append(float(entry["error"]))
    if all_errors:
        low = sum(1 for e in all_errors if e < 0)
        out.append(f"  Overall bias {sum(all_errors) / len(all_errors):+.1f} bpm; {low} of {len(all_errors)} "
                   "read low. Measured, not corrected (#032).")
    return out


def api_report(ledger, rows=()):
    """ROADMAP personal-api: does the Personal API's average HR equal the FIT file's? Over the
    given ledger entries (rebuilt sessions, kept across pulls) and over every FIT file in this
    pull, rebuilt or not; nothing when there's no API average to compare."""
    pairs = [(e.get("when", "?"), float(e["api_avg"]), float(e["fit_avg"])) for e in ledger.values()
             if e.get("api_avg", "") != "" and e.get("fit_avg", "") != ""]
    pulled = [r for r in rows if r.api_error() is not None]
    if not pairs and not pulled:
        return []
    out = section("Personal API against the FIT files (personal-api)")
    exact = sum(1 for _, api, fit in pairs if api == fit)
    out.append(f"  Ledger: {exact} of {len(pairs)} rebuilt sessions match the FIT average HR exactly "
               "(the pass mark is 10 of 10)")
    for when, api, fit in sorted(pairs):
        if api != fit:
            out.append(f"    {when}: API {fmt_bpm(api)}, FIT {fmt_bpm(fit)} ({api - fit:+g})")
    exact = sum(1 for r in pulled if r.api_error() == 0)
    unmatched = sum(1 for r in rows if r.fit.avg_hr is not None and r.api_avg is None)
    out.append(f"  This pull: {exact} of {len(pulled)} FIT files with an average HR match exactly"
               + (f"; {unmatched} not found in the API" if unmatched else ""))
    for row in pulled:
        if row.api_error() != 0:
            out.append(f"    {local(row.start):%Y-%m-%d %H:%M} {row.fit.sport}: API {fmt_bpm(row.api_avg)}, "
                       f"FIT {row.fit.avg_hr} ({row.api_error():+g})")
    return out


def capture_report(rows, log, ledger):
    """Silent loss: every activity since the log begins should have been rebuilt."""
    out = section("Capture")
    first = log.first_seen()
    since = [r for r in rows if first is not None and r.fit.end >= first - START_TOLERANCE_S]
    rebuilt = [r for r in since if r.recon is not None]
    earlier = [r for r in since if r.recon is None and nearest_key(ledger, r.start) is not None]
    missing = [r for r in since if r.recon is None and nearest_key(ledger, r.start) is None]
    summary = f"  Activities since the log begins: {len(since)}; rebuilt in this log {len(rebuilt)}"
    if earlier:
        summary += f", in the ledger from earlier pulls {len(earlier)}"
    out.append(summary + (f", NOT REBUILT {len(missing)}" if missing else ", none missed"))
    for row in missing:
        out.append(f"    NOT REBUILT: {local(row.start):%a %d %b %H:%M} {row.fit.sport}")
    latencies = [r.latency for r in rows if r.latency is not None]
    if latencies:
        out.append(f"  Rebuilt {min(latencies)}-{max(latencies)} s after the activity ended, "
                   f"over {len(latencies)} activities")
    for start, samples in log.abandoned:
        out.append(f"  Given up as unknown: {local(start):%a %d %b %H:%M} after {samples} samples")
    return out


def nearest_key(ledger, start):
    return next((k for k in ledger if abs(k - start) <= START_TOLERANCE_S), None)


def answers_report(rows, log):
    """ROADMAP #029: what the user settled by hand, and whether the FIT files agree with it."""
    entries = log.manual_entries()
    if not log.confirms and not entries:
        return []
    out = section("Answers and manual entries (#029)")
    answered = [r for r in rows if r.confirm is not None]
    contradicted = [r for r in answered if r.answer_contradicts_fit()]
    heals = sum(1 for c in log.confirms if c.kind == "heal")
    out.append(f"  {len(answered)} activity(ies) with a standing answer, {len(contradicted)} contradicted "
               f"by the FIT average; {heals} answer(s) re-applied after a lost write (heal)")
    for row in contradicted:
        out.append(f"    {local(row.start):%a %d %b %H:%M}: answered {row.confirm.window()}, "
                   f"FIT average {fmt(row.fit.avg_hr)}")
    for m in entries:
        out.append(f"  manual: {local(m.day):%a %d %b}  {m.points} points (label {m.label})")
    return out


def weeks_report(log):
    weeks = log.latest_weeks()
    if not weeks:
        return []
    out = section("Stored weeks (compare with the official tally, #008)")
    for w in weeks:
        total = str(w.low) if w.low == w.high else f"{w.low}-{w.high}"
        out.append(f"  {local(w.start):%a %d %b}  {total:>9} of {w.goal}   days "
                   + " ".join(f"{d:>3}" for d in w.days)
                   + (f"   incl. {w.manual} manual" if w.manual else "") + "   official: ______")
    return out


def sane_epoch(value):
    """True for an epoch a local date can be made of. The simulator reports nonsense
    ActivityMonitor.History.startOfDay values (large negatives), and datetime.fromtimestamp
    raises on those, so every step day is screened before it is formatted."""
    return isinstance(value, int) and 0 < value < 4_000_000_000


def step_report(log):
    """The step days the watch reported, grouped into programme weeks (Saturday to Friday)."""
    if not log.steps:
        return []
    out = section("Steps")
    unusable = [d for d in log.steps if not sane_epoch(d.start_of_day)]
    by_day = {}
    for day in log.steps:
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
        out.append(f"  Week from {week:%a %d %b %Y}: "
                   + ", ".join(f"{local(d.start_of_day):%a} {d.steps}"
                               for d in sorted(weeks[week], key=lambda d: d.start_of_day)))
    if unusable:
        out.append(f"  {len(unusable)} history day(s) had an unusable startOfDay "
                   f"(e.g. {unusable[0].start_of_day}) and were skipped")
    return out


def journal_breaks(journal, previous_last=None):
    """Lines the pull can't have: (from seq, to seq, where) for each break in the journal's
    sequence. Consecutive prints should continue it (the next first is the last + 1); a Write log
    reprint starts at or before what was printed, which overlaps and is fine. previous_last is
    the highest sequence number an earlier pull saw, so a log that rotated past lines between
    pulls shows too."""
    breaks = []
    last = previous_last
    for j in journal:
        if j.first < 0:
            continue
        if last is not None and j.first > last + 1:
            breaks.append((last + 1, j.first - 1, j.when))
        last = j.last if last is None else max(last, j.last)
    return breaks


def health_report(log, state):
    out = section("Health")
    if log.versions:
        out.append(f"  Version {', '.join(log.versions)}")
    if log.health:
        h = log.health[-1]
        trigger = h.get("trigger")
        trigger_text = TRIGGERS[trigger] if isinstance(trigger, int) and 0 <= trigger < len(TRIGGERS) else "?"
        if h.get("last_wake"):
            out.append(f"  Last background wake {local(h['last_wake']):%a %d %b %H:%M}, after {trigger_text}; "
                       f"{fmt(h.get('wakes'))} wakes and {fmt(h.get('chunks'))} HR chunks in all")
        problems = [(key, what) for key, what in (("abandons", "given up as unknown"),
                                                  ("store_fails", "Storage failures"),
                                                  ("killed", "killed wakes")) if key in h]
        counts = ", ".join(f"{h[key] or 0} {what}" for key, what in problems)
        out.append(f"  Problems: {'none' if not any(h[key] for key, _ in problems) else 'YES'} ({counts})")
        peaks = [("glance", h.get("glance_peak"), GLANCE_LIMIT_BYTES), ("background", h.get("bg_peak"),
                                                                         BACKGROUND_LIMIT_BYTES)]
        out.append("  Peak memory: " + ", ".join(
            f"{name} {value / 1024:.1f} of {limit // 1024} KB ({100 * value / limit:.0f}%)"
            for name, value, limit in peaks if value)
            + (f", app {h['app_peak'] / 1024:.1f} KB" if h.get("app_peak") else ""))
        if h.get("bg_ms"):
            out.append(f"  Longest wake {h['bg_ms']} ms of {WAKE_LIMIT_MS}")
        if h.get("waiting"):
            out.append(f"  Waiting to be rebuilt: {h['waiting']} activity(ies)")
        history = h.get("history")
        if history and history > MAX_HISTORY_WALK:
            out.append(f"  HISTORY CUT SHORT: over {MAX_HISTORY_WALK} entries, so the newest activities "
                       "are never reached (history-walk-cap)")
        elif history:
            out.append(f"  Activity history: {history} entries")
    else:
        out.append("  No HEALTH line in this pull.")

    breaks = journal_breaks(log.journal, state.get("journal_last"))
    if log.journal:
        evicted = log.journal[-1].evicted
        out.append(f"  Journal: lines {min(j.first for j in log.journal if j.first > 0)}-"
                   f"{max(j.last for j in log.journal)} over {len(log.journal)} prints, "
                   f"{len(breaks)} break(s), {evicted} evicted by the Storage budget")
        for first, last, when in breaks:
            out.append(f"  LOST LOG: lines {first}-{last}, missing before the print at "
                       f"{local(when):%a %d %b %H:%M}. Pull more often, or use Settings > Write log first")
        if evicted > state.get("journal_evicted", 0):
            out.append(f"  EVICTED: {evicted - state.get('journal_evicted', 0)} line(s) since the last pull, "
                       "before they could be printed")
    else:
        out.append("  No JOURNAL line in this pull: the app hasn't printed its journal since the log rotated.")
    if log.crashes:
        out.append(f"  CRASHES in CIQ_LOG: {len(log.crashes)}: "
                   + "; ".join(f"{c[0]} {c[1]} in {c[2]}" for c in log.crashes[:5]))
    else:
        out.append("  No crash from the app in CIQ_LOG.")
    if log.store_failures:
        kinds = {}
        for _, which in log.store_failures:
            kinds[which] = kinds.get(which, 0) + 1
        out.append("  Storage writes that threw: " + ", ".join(f"{k} x{n}" for k, n in sorted(kinds.items())))
    return out


def report(rows, log, ledger, bands, state, app="glance", source=DEV, others=()):
    """others: the copies whose logs were there but not read."""
    rebuilt = [r for r in rows if r.recon is not None]
    own = app_entries(ledger, app)
    # The build first, so nothing read from this report can be taken for another build's
    # (dev-channel, docs/CHANNELS.md).
    out = [f"Quality report (ROADMAP #032), {APPS[app]['title']}: {build_name(source, log)}",
           f"  {len(rows)} watch activities, {len(rebuilt)} rebuilt in this pull's log, "
           f"{len(own)} in the ledger"]
    if others:
        out.append(f"  Not read: {', '.join(build_name(s) for s in others)} (--source picks one)")
    out += section("Sessions in this pull")
    if not rebuilt:
        out.append("  None.")
    for row in rebuilt:
        out += session_block(row, bands)
    out += calibration_report(ledger, bands, app)
    out += api_report(own, rows)
    out += capture_report(rows, log, own)
    out += answers_report(rows, log)
    out += weeks_report(log)
    out += step_report(log)
    out += health_report(log, source_state(state, source))
    return out


# ---------------------------------------------------------------- state between pulls

def read_state(path):
    state = {}
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            for line in f:
                key, _, value = line.strip().partition("=")
                if maybe_int(value) is not None:
                    state[key] = int(value)
    return state


STATE_KEYS = ("journal_last", "journal_evicted")


def state_key(key, source=DEV):
    """A state key for one copy's journal: each copy numbers its own lines, so switching copy
    mustn't read as lost lines. The dev build (the kit copy before dev-channel) keeps the plain
    keys earlier pulls wrote."""
    return key if source in (DEV, "kit") else f"{key}_{source}"


def source_state(state, source=DEV):
    """The state health_report compares one copy's journal against, under the plain keys."""
    return {k: state[state_key(k, source)] for k in STATE_KEYS if state_key(k, source) in state}


def next_state(state, log, source=DEV):
    """What the next pull compares against: the highest journal line this pull saw, and the
    evicted count, for the copy it read. Taken from this pull alone, so a journal that was reset
    (the app reinstalled with its data cleared) starts again from its new numbers."""
    new = dict(state)
    if log.journal:
        new[state_key("journal_last", source)] = max(j.last for j in log.journal)
        new[state_key("journal_evicted", source)] = log.journal[-1].evicted
    return new


def write_state(path, state):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        for key in sorted(state):
            f.write(f"{key}={state[key]}\n")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--data", default=DEFAULT_DATA, help="folder with fit/ and logs/ (default: watch_data)")
    ap.add_argument("--fit", nargs="+", help="FIT files or folders (instead of <data>/fit)")
    ap.add_argument("--log", nargs="+", help="log files or folders (instead of <data>/logs)")
    ap.add_argument("--ledger", help="the ledger CSV (default: <data>/quality/sessions.csv)")
    ap.add_argument("--no-records", action="store_true",
                    help="skip decoding the FIT per-second samples (faster)")
    ap.add_argument("--app", choices=sorted(APPS),
                    help="whose log to read (default: the widget's when only its log is there)")
    ap.add_argument("--api", help="the Personal API summaries personal_api.py fetch stored "
                                  "(default: <data>/personal_api/activities)")
    ap.add_argument("--source", help="which copy's log to read: dev (once called kit), store, or a store "
                                     "install's name (default: a store install's once it has logged, else dev's)")
    ap.add_argument("--builds", metavar="LOGS_FOLDER",
                    help="only write BUILDS.txt (which build wrote each log) into a pulled logs folder, and print it")
    args = ap.parse_args(argv)
    if args.builds:
        print(write_builds(args.builds), end="")
        return 0

    logs = args.log or [os.path.join(args.data, "logs")]
    app = args.app or detect_app(logs)
    sources = log_sources(logs, app)
    source = choose_source(sources, args.source)
    if args.source and source not in sources:
        print(f"No log from {args.source} here. Copies with a log: {', '.join(sorted(sources)) or 'none'}")
        return 1
    field_lines, glance_lines = [], []
    for path in log_files(logs):
        with open(path, encoding="utf-8", errors="replace") as f:
            field_lines += f.readlines()
    for path in sources.get(source, []):
        with open(path, encoding="utf-8", errors="replace") as f:
            glance_lines += f.readlines()
    sessions, _ = parse_log(field_lines)
    log = parse_glance_log(glance_lines)
    # A store install's crashes are taken to name its generated file (assumed: no store crash has
    # been seen yet); its app name, PointTally, is the field's too, so it can't be matched by that.
    crash_files, crash_apps = ((APPS[app]["files"], APPS[app]["crash_apps"]) if source == DEV
                               else ((source,), ()))
    for folder in [p for p in logs if os.path.isdir(p)]:
        for path in sorted(glob.glob(os.path.join(folder, "CIQ_LOG*"))):
            with open(path, encoding="utf-8", errors="replace") as f:
                log.crashes += parse_crash_log(f.readlines(), crash_files, crash_apps)

    activities = []
    for path in fit_files(args.fit or [os.path.join(args.data, "fit")]):
        activity, _ = read_fit(path)
        if activity:
            activities.append(activity)

    quality_dir = os.path.join(args.data, "quality")
    ledger_path = args.ledger or os.path.join(quality_dir, "sessions.csv")
    state_path = os.path.join(os.path.dirname(ledger_path), "state.txt")
    bands = read_bands(percent=band_percent(app))
    api = personal_api.load_api_activities(args.api or os.path.join(args.data, "personal_api", "activities"))
    rows = match(activities, log, sessions, want_records=not args.no_records, api=api)
    channel = DEV if source == DEV else (log.builds[-1] if log.builds and log.builds[-1] != DEV else "store")
    ledger = fill_api(update_ledger(read_ledger(ledger_path), rows, bands, date.today().isoformat(), app, channel),
                      api)
    state = read_state(state_path)
    others = [s for s in sorted(sources) if s != source]
    text = "\n".join(report(rows, log, ledger, bands, state, app, source, others))
    print(text)
    write_ledger(ledger_path, ledger)
    write_state(state_path, next_state(state, log, source))
    if not args.fit and not args.log and os.path.isdir(args.data):
        out_path = os.path.join(args.data, "quality_report.txt")
        with open(out_path, "w", encoding="utf-8") as f:
            f.write(text + "\n")
        print(f"\nSaved to {out_path}; the ledger is {ledger_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
