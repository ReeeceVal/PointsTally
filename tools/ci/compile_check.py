"""Compile the Monkey C a change touches, without the simulator (ROADMAP #045).

    py tools/ci/compile_check.py commits <rev-list args>   # what those commits touched
    py tools/ci/compile_check.py local [base]              # the branch since base, uncommitted too
    py tools/ci/compile_check.py paths a.mc b.xml          # what these paths touch
    py tools/ci/compile_check.py all                       # every app

The pre-push hook and Check-Repo.cmd run it, so a type error fails in seconds on this PC rather
than minutes later in CI (#40's DayListTest.mc reached CI that way). Each affected app gets its
unit-test build, which compiles everything the release build does plus the tests, with the same
strict type checking as CI (-l 3); the glance app also gets the screens and catalogue builds, and a release
and a screens build for each other watch model in its manifest (the friends' kit models, ROADMAP
#042), so a model can't silently stop building. The widget (#052) builds its tests for the
vivoactive 4 and a release build for each other model, and the API build (api-watch-spike) its
tests for the Vivoactive 5 and a release build for each other model. They run a few at a time, into a temporary
folder, so nothing the simulator remembers is touched.

It finds the SDK the way Sim.cmd does (current-sdk.cfg on Windows), or monkeyc on PATH. Without
an SDK or the developer key it warns and passes: cloud sessions build in Docker instead, and CI
still runs every build.

Stdlib only, like the other CI scripts. Exit code 0 means it built (or had nothing to build).
"""

import os
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

from changes import APPS, affected_apps

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEVICE = "vivoactive5"
# Each app's .prg name, and the watch its tests build for when it isn't DEVICE: the widget is
# only for watches without glances (ROADMAP #052).
PRG = {"field": "PointTally.prg", "glance": "Tally.prg", "widget": "TallyWidget.prg", "api": "TallyApi.prg",
       "weekly": "Weekly.prg", "weekly-widget": "WeeklyWidget.prg"}
TEST_DEVICE = {"widget": "vivoactive4", "weekly-widget": "vivoactive4"}
# A watch of each other kind in apps/weekly-widget/monkey.jungle, which compiles other files.
KINDS = {"weekly-widget": ["fr945", "fenix5plus"]}
KEY = os.path.join(os.path.expanduser("~"), ".garmin", "developer_key.der")
# Paths whose change can break a build. Python tools, docs and images under tools/ can't.
BUILD_PREFIXES = ("apps/", "shared/", "tools/glance_demo/", "tools/gen_shared.py", "tools/gen_weekly_light.py")
SCREENS_BUILD = ("tools/screens/",)
SCREENS_SUFFIXES = (".mc", ".jungle", ".json")  # .json: the catalogue's generated tables
# The same small JVM as Sim.cmd: monkeyc.bat's fixed 1 GB heap fails when memory is short.
JVM = ["-Xms32m", "-Xmx384m", "-XX:+UseSerialGC", "-XX:TieredStopAtLevel=1", "-Dfile.encoding=UTF-8"]
# Builds at once: each is a JVM of up to 384 MB, and this PC is often short of memory.
PARALLEL = 3


def builds_needed(paths):
    """The apps whose builds these changed paths could break, as a sorted list."""
    relevant = []
    for path in paths:
        path = path.replace("\\", "/")
        if path.startswith(BUILD_PREFIXES) or (
            path.startswith(SCREENS_BUILD) and path.endswith(SCREENS_SUFFIXES)
        ):
            relevant.append(path)
    return affected_apps(relevant) if relevant else []


def changed_paths(rev_args):
    out = subprocess.run(
        ["git", "log", "--name-only", "--format=", *rev_args],
        cwd=ROOT, check=True, capture_output=True, text=True, encoding="utf-8",
    ).stdout
    return sorted({line for line in out.splitlines() if line.strip()})


def local_paths(base):
    """Everything changed since the branch left base, committed or not, untracked files too."""
    def git(*args):
        return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True,
                              encoding="utf-8").stdout.splitlines()
    fork = git("merge-base", base, "HEAD")[0]
    return sorted(set(git("diff", "--name-only", fork)) | set(git("ls-files", "--others", "--exclude-standard")))


def compiler():
    """The command that runs monkeyc, or None when there's no SDK here."""
    cfg = os.path.join(os.environ.get("APPDATA", ""), "Garmin", "ConnectIQ", "current-sdk.cfg")
    if os.path.isfile(cfg) and shutil.which("java"):
        with open(cfg, encoding="utf-8") as f:
            jar = os.path.join(f.read().strip(), "bin", "monkeybrains.jar")
        if os.path.isfile(jar):
            return ["java", *JVM, "-cp", jar, "com.garmin.monkeybrains.Monkeybrains"]
    monkeyc = shutil.which("monkeyc")
    return [monkeyc] if monkeyc else None


def products(app):
    """The product IDs in an app's manifest, in order."""
    tree = ET.parse(os.path.join(ROOT, "apps", app, "manifest.xml"))
    return [el.get("id") for el in tree.iter() if el.tag.endswith("product")]


def build_list(apps, out_dir):
    """(name, jungle, output, extra flags, device) for each build the apps need."""
    builds = []
    for app in apps:
        prg = PRG[app]
        main_device = TEST_DEVICE.get(app, DEVICE)
        builds.append((f"{app} tests", f"apps/{app}/monkey.jungle", os.path.join(out_dir, app, prg), ["--unit-test"],
                       main_device))
        if app in ("widget", "api") or app in KINDS:
            for device in KINDS.get(app) or products(app):
                if device != main_device:
                    builds.append((f"{app} {device}", f"apps/{app}/monkey.jungle",
                                   os.path.join(out_dir, device, prg), [], device))
        if app == "glance":
            builds.append(("glance screens", "tools/screens/screens.jungle", os.path.join(out_dir, "screens", prg), [],
                           DEVICE))
            # One watch is enough: the catalogue runs only on request, so this is what catches
            # a change that breaks it (screen-catalogue).
            builds.append(("glance catalogue", "tools/screens/catalogue.jungle",
                           os.path.join(out_dir, "catalogue", prg), [], DEVICE))
            # The screens build too, since a model's own lines in screens.jungle (the fenix 7X's
            # palette) are built nowhere else; Sim.cmd screens -Device runs it by hand.
            for device in products(app):
                if device != DEVICE:
                    builds.append((f"glance {device}", f"apps/{app}/monkey.jungle",
                                   os.path.join(out_dir, device, prg), [], device))
                    builds.append((f"glance screens {device}", "tools/screens/screens.jungle",
                                   os.path.join(out_dir, "screens", device, prg), [], device))
    return builds


def prepare(apps):
    """The generated sources the glance, widget, API and both weekly builds compile, as tools/ci/monkeyc.sh makes them."""
    if not {"glance", "widget", "api", "weekly", "weekly-widget"} & set(apps):
        return
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gen_shared.py")], cwd=ROOT, check=True,
                   stdout=subprocess.DEVNULL)
    if "weekly-widget" in apps:
        subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gen_weekly_light.py")], cwd=ROOT, check=True)
    if "glance" not in apps:
        return
    with open(os.path.join(ROOT, "apps", "glance", "manifest.xml"), encoding="utf-8") as f:
        manifest = f.read().replace('entry="TallyApp"', 'entry="ScreensApp"')
    os.makedirs(os.path.join(ROOT, "tools", "screens", "gen"), exist_ok=True)
    with open(os.path.join(ROOT, "tools", "screens", "gen", "manifest.xml"), "w", encoding="utf-8", newline="\n") as f:
        f.write(manifest)
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "screens", "catalogue", "gen.py")], cwd=ROOT, check=True)


def run(apps):
    if not apps:
        return 0
    command = compiler()
    if command is None or not os.path.isfile(KEY):
        missing = "the Connect IQ SDK" if command is None else KEY
        print(f"compile check: skipped, {missing} not found here (CI still builds {', '.join(apps)}).", file=sys.stderr)
        return 0
    prepare(apps)
    out_dir = tempfile.mkdtemp(prefix="pointtally_compile_")
    started = time.monotonic()
    builds = build_list(apps, out_dir)
    failed = []
    waiting = list(builds)
    running = []
    # PARALLEL at a time, the next starting as soon as any one ends.
    while waiting or running:
        while waiting and len(running) < PARALLEL:
            name, jungle, out, extra, device = waiting.pop(0)
            os.makedirs(os.path.dirname(out), exist_ok=True)
            log = open(os.path.join(out_dir, name.replace(" ", "_") + ".log"), "w+", encoding="utf-8")
            proc = subprocess.Popen([*command, "-f", jungle, "-d", device, "-y", KEY, "-l", "3", *extra, "-o", out],
                                    cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
            running.append((name, proc, log))
        done = [build for build in running if build[1].poll() is not None]
        if not done:
            time.sleep(0.2)
            continue
        for name, proc, log in done:
            running.remove((name, proc, log))
            log.seek(0)
            text = log.read()
            log.close()
            if proc.returncode != 0:
                failed.append(name)
                errors = [line for line in text.splitlines() if line.startswith("ERROR")] or text.splitlines()[-15:]
                print(f"compile check: the {name} build failed:", file=sys.stderr)
                for line in errors:
                    print(f"  {line}", file=sys.stderr)
    seconds = time.monotonic() - started
    if failed:
        print(f"compile check: {len(failed)} of {len(builds)} builds failed ({seconds:.0f} s).", file=sys.stderr)
        return 1
    shutil.rmtree(out_dir, ignore_errors=True)
    print(f"compile check: {', '.join(build[0] for build in builds)} built ({seconds:.0f} s).")
    return 0


def main(argv):
    if not argv or argv[0] not in {"commits", "local", "paths", "all"}:
        print(__doc__, file=sys.stderr)
        return 2
    if argv[0] == "all":
        return run(list(APPS))
    if argv[0] == "local":
        paths = local_paths(argv[1] if len(argv) > 1 else "origin/main")
    else:
        paths = changed_paths(argv[1:]) if argv[0] == "commits" else argv[1:]
    return run(builds_needed(paths))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
