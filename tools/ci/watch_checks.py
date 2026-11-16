"""Check the glance app on every listed watch other than the VA5 (ci-watch-checks).

    bash tools/ci/watch_checks.sh     inside the simulator image, as CI's Watches job runs it

The store offers the app to every watch in its manifest, so each must do more than compile. For
each one this builds the release and screens builds, launches the release build as an app, then
runs the screens tour and holds the memory it reports to compare.py's budgets. The VA5 isn't
here: the glance job already does all this for it. It runs only for a release or when asked
(changes.py, "release"). The tour's images aren't compared with
anything here: tools/ci/screen_sets.py compares one watch per screen type (store-screens).

A background wake's memory isn't measured: a launch doesn't run a real one, so the background
peak is reported as the launch left it.

Each watch prints a WATCH line and a failure an error annotation. Exit code 0 means every watch
passed. Stdlib only, like the other CI scripts.
"""

import concurrent.futures
import csv
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "screens"))
import capture as cap  # noqa: E402
import compare as cmp  # noqa: E402
import simrun  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MANIFEST = os.path.join(REPO, "apps", "glance", "manifest.xml")
OUT = os.path.join(REPO, "apps", "glance", "bin", "watches")
KEY = os.environ.get("KEY", "/key.der")
# The glance job covers this one.
COVERED = {"vivoactive5"}
# Builds at once, on CI's 4-core runner.
PARALLEL = 4
# How long the app must keep running to count as launched. An app never ends by itself, so
# simrun's timeout is the good outcome here.
LAUNCH_S = 5
ATTEMPTS = 3
CRASH_RE = re.compile(r"Out Of Memory|Unhandled Exception|Failed (?:invoking|loading)|^Error:")
# In a HEALTH line: "HEALTH", the time, then Health's counters, H_BG_PEAK being the ninth.
HEALTH_BG_COLUMN = 10


def listed_watches(manifest=MANIFEST):
    """The manifest's watches that the glance job doesn't cover, in manifest order."""
    products = [e.get("id") for e in ET.parse(manifest).getroot().iter() if e.tag.endswith("product")]
    return [p for p in products if p not in COVERED]


def build(device, kind):
    """Builds "release" or "screens" for a watch. Returns (the PRG's path, compiler output or None)."""
    jungle = "apps/glance/monkey.jungle" if kind == "release" else "tools/screens/screens.jungle"
    prg = os.path.join(OUT, device, kind, "Tally.prg")
    os.makedirs(os.path.dirname(prg), exist_ok=True)
    result = subprocess.run(["monkeyc", "-f", jungle, "-d", device, "-y", KEY, "-l", "3", "-o", prg],
                            cwd=REPO, capture_output=True, text=True, encoding="utf-8", errors="replace", check=False)
    return prg, None if result.returncode == 0 else result.stdout + result.stderr


def launch_problem(status, lines):
    """Why a launch failed, from simrun's status and the app's output, or None if it's running."""
    # An app's print can hold several lines, and an error annotation shows only its first.
    crash = next((part.strip() for line in lines for part in line.splitlines() if CRASH_RE.search(part)), None)
    if crash:
        return f"crashed at launch: {crash}"
    if status == simrun.NOT_STARTED:
        return "the app didn't start"
    if status == 0:
        return f"the app ended within {LAUNCH_S} s of launching"
    return None


def launch(prg, device):
    """Launches the release build as an app. Returns (a problem or None, background peak or None)."""
    lines = []

    def on_text(text):
        lines.append(text)
        print(text, flush=True)
        return False

    for _ in range(ATTEMPTS):
        cap.start_simulator(False)
        status = simrun.run(prg, device, simrun.app_id(MANIFEST), timeout=LAUNCH_S, on_text=on_text, start_timeout=3)
        if status != simrun.NOT_STARTED:
            break
    return launch_problem(status, lines), background_peak(lines)


def background_peak(lines):
    """The background peak in bytes from the last HEALTH line, or None when no wake has run."""
    for line in reversed(lines):
        if line.startswith("HEALTH,"):
            columns = line.split(",")
            if len(columns) > HEALTH_BG_COLUMN and columns[HEALTH_BG_COLUMN].isdigit():
                return int(columns[HEALTH_BG_COLUMN]) or None
    return None


def tour(prg, device):
    """Runs the screens tour. Returns (problems, warnings, peak per kind). The memory counts
    even when the tour reports a problem: the screens it did show still have their numbers."""
    out = os.path.join(OUT, device, "tour")
    failed = cap.main([prg, "--device", device, "--out", out]) != 0
    with open(os.path.join(out, "screens.csv"), newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    over, near, peaks = cmp.check_memory(rows)
    problems = [f"over its memory budget: {line}" for line in over]
    if failed:
        problems.insert(0, "the screens tour reported problems (above)")
    elif not rows:
        problems.append("the screens tour showed no screens")
    return problems, near, peaks


def report_line(device, problems, peaks, background, launch_s, tour_s):
    """The WATCH line for one watch."""
    parts = ["WATCH", device, "FAILED" if problems else "ok", f"launch {launch_s:.0f} s", f"tour {tour_s:.0f} s"]
    for kind in ("glance", "app"):
        if kind in peaks:
            budget = cmp.BUDGETS.get(kind)
            parts.append(f"{kind} peak {peaks[kind] / 1024:.1f} KB" + (f" of {budget // 1024}" if budget else ""))
    parts.append("background: no wake ran" if background is None else f"background peak {background / 1024:.1f} KB")
    return ",".join(parts)


def check_watch(device, release, screens):
    """Launches and tours one watch. Returns its problems. A simulator that fails on one watch
    is that watch's problem: the others still get checked."""
    started = launched = time.monotonic()
    problems, warnings, peaks, background = [], [], {}, None
    try:
        problem, background = launch(release, device)
        launched = time.monotonic()
        if problem:
            problems.append(problem)
        else:
            problems, warnings, peaks = tour(screens, device)
    except (OSError, RuntimeError, ValueError) as error:
        problems.append(f"the simulator run failed: {error}")
    print(report_line(device, problems, peaks, background, launched - started, time.monotonic() - launched), flush=True)
    for warning in warnings:
        print(f"::warning title=Memory near its budget ({device})::{warning}", flush=True)
    return problems


def main():
    started = time.monotonic()
    devices = listed_watches()
    with concurrent.futures.ThreadPoolExecutor(PARALLEL) as pool:
        builds = {(d, k): pool.submit(build, d, k) for d in devices for k in ("release", "screens")}
    print(f"watches: {len(builds)} builds in {time.monotonic() - started:.0f} s", flush=True)
    failed = 0
    for device in devices:
        print(f"::group::Watch: {device}", flush=True)
        results = {k: builds[device, k].result() for k in ("release", "screens")}
        problems = [f"{k} build failed" for k, (_, output) in results.items() if output]
        for _, output in results.values():
            if output:
                print(output, flush=True)
        if problems:
            print(report_line(device, problems, {}, None, 0, 0), flush=True)
        else:
            problems = check_watch(device, results["release"][0], results["screens"][0])
        print("::endgroup::", flush=True)
        if problems:
            failed += 1
            print(f"::error title=Watch check failed ({device})::{'; '.join(problems)}", flush=True)
    print(f"WATCHES,{len(devices)} checked,{failed} failed,{time.monotonic() - started:.0f} s", flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
