"""Build the glance app's store upload file and check it (ci-store-export).

    python3 tools/ci/store_export.py [--key <key.der>] [--out <dir>/Tally.iq] [--jungle <file>] [--local]

CI runs it inside the simulator image, after the glance job's tests, with that job's throwaway
key and generated rules (tools/gen_shared.py must have run), for a release's PR, a manual run,
or a change to what packaging reads (changes.py STORE_INPUTS, ci-path-filter). It builds every
watch in the manifest, so a packaging error fails that PR rather than the day of a release.

Build-Store.cmd (tools/store/build_store.py, build-store) runs it on this PC with --local: the
SDK's Java with a smaller heap in place of monkeyc, crash files in the temp folder, and plain
output instead of GitHub's annotations. monkeyc.bat asks Java for a fixed 1 GB heap, which ran
this PC's JVM out of native memory during an export on 9 Nov; 768 MB built all eight. --jungle
points it at a copy of the app elsewhere (the release tag's).

Besides a failed build it fails on a launcher icon scaling warning: each listed watch has an icon
of its own size (monkey.jungle), and the compiler picks it by preferring the later resource path
for a duplicate ID, so a compiler change could bring the scaling back with no other sign.

Exit code 0 means the file was built and clean. Stdlib only, like the other CI scripts.
"""

import argparse
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
JUNGLE = "apps/glance/monkey.jungle"
OUT = "apps/glance/bin/store/Tally.iq"
# --local's JVM: 768 MB for an export of every watch (384 MB, compile_check's, is for one watch).
LOCAL_JVM = ["-Xms32m", "-Xmx768m", "-XX:+UseSerialGC", "-XX:TieredStopAtLevel=1", "-Dfile.encoding=UTF-8"]
MONKEYBRAINS = "com.garmin.monkeybrains.Monkeybrains"
# --local's JVM crash files: <temp>/pointtally_jvm_<pid>_hs_err.log and _replay.log.
CRASH_PREFIX = "pointtally_jvm_"
# SDK 9.2: "WARNING: fr165: The launcher icon (56x56) isn't compatible with the specified launcher
# icon size of the device 'fr165' (54x54). The image will be scaled to the target size."
# This matches those words, so when the SDK version changes, check they are still what it prints.
ICON_WARNING_RE = re.compile(r"launcher icon.*scaled", re.IGNORECASE)


def icon_warnings(output):
    """The compiler output's lines that say a launcher icon will be scaled."""
    return [line.strip() for line in output.splitlines() if ICON_WARNING_RE.search(line)]


def problems_with(status, output, built):
    """What's wrong with an export: its exit status, its output, and whether the file exists."""
    if status != 0:
        return [f"the export failed (exit {status})"]
    if not built:
        return ["the export reported success but wrote no file"]
    return icon_warnings(output)


def sdk_jar():
    """The SDK's monkeybrains.jar: the current SDK as Sim.cmd finds it, else next to monkeyc."""
    appdata = os.environ.get("APPDATA")
    cfg = os.path.join(appdata, "Garmin", "ConnectIQ", "current-sdk.cfg") if appdata else ""
    folders = []
    if cfg and os.path.isfile(cfg):
        with open(cfg, encoding="utf-8") as f:
            folders.append(os.path.join(f.read().strip(), "bin"))
    monkeyc = shutil.which("monkeyc")
    if monkeyc:
        folders.append(os.path.dirname(os.path.realpath(monkeyc)))
    for folder in folders:
        jar = os.path.join(folder, "monkeybrains.jar")
        if os.path.isfile(jar):
            return jar
    return None


def compiler(local):
    """The command that runs the compiler: monkeyc in CI, the SDK's Java with LOCAL_JVM for --local."""
    if not local:
        return [shutil.which("monkeyc") or "monkeyc"]
    jar = sdk_jar()
    if jar is None:
        return None
    # A crashed JVM writes hs_err and replay files to its working folder unless told otherwise.
    crash = os.path.join(tempfile.gettempdir(), CRASH_PREFIX + "%p")
    return ["java", *LOCAL_JVM, f"-XX:ErrorFile={crash}_hs_err.log", f"-XX:ReplayDataFile={crash}_replay.log",
            "-cp", jar, MONKEYBRAINS]


def crash_files(since, folder=None):
    """The JVM crash files (--local's) written in the temp folder since a time.time() value."""
    folder = folder or tempfile.gettempdir()
    found = []
    for pattern in ("*_hs_err.log", "*_replay.log"):
        for path in glob.glob(os.path.join(folder, CRASH_PREFIX + pattern)):
            try:
                if os.path.getmtime(path) >= since - 1:
                    found.append(path)
            except OSError:
                pass
    return sorted(found)


def export(key, out, jungle=JUNGLE, command=None):
    """Runs the export. Returns (exit status, its output)."""
    command = command or compiler(False)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    try:
        done = subprocess.run([*command, "-e", "-r", "-w", "-l", "3", "-f", jungle, "-y", key, "-o", out], cwd=REPO,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace",
                              check=False)
    except OSError as error:
        return 127, f"couldn't run the compiler: {error}"
    return done.returncode, done.stdout


def run(key, out, jungle=JUNGLE, local=False):
    """Builds `out` and reports on it. Returns the problems: [] when the file was built and clean.

    A failed export's partial file is deleted, so nothing half-built can be uploaded."""
    if os.path.exists(out):
        os.remove(out)
    started = time.time()
    command = compiler(local)
    if command is None:
        status, output = 127, "couldn't find the Connect IQ SDK's monkeybrains.jar (current-sdk.cfg or monkeyc on PATH)"
    else:
        status, output = export(key, out, jungle, command)
    crashes = crash_files(started) if local else []
    if local:
        print(output, flush=True)
    else:
        print("::group::Store export", flush=True)
        print(output, flush=True)
        print("::endgroup::", flush=True)
    built = os.path.exists(out)
    problems = problems_with(status, output, built)
    if status != 0 and built:
        os.remove(out)
        built = False
    # A crash file is kept and named when the export failed, and tidied away when it didn't.
    if problems:
        problems += [f"the JVM left a crash file: {path}" for path in crashes]
    else:
        for path in crashes:
            try:
                os.remove(path)
            except OSError:
                pass
    for problem in problems:
        print(f"Store export: {problem}" if local else f"::error title=Store upload file::{problem}", flush=True)
    size = f"{os.path.getsize(out) // 1024} KB" if built else "not built"
    print(f"STORE,{'FAILED' if problems else 'ok'},{size}", flush=True)
    return problems


def main(argv=None):
    parser = argparse.ArgumentParser(description="Build the glance app's store upload file.")
    parser.add_argument("--key", default=os.environ.get("KEY", "/key.der"))
    parser.add_argument("--out", default=OUT)
    parser.add_argument("--jungle", default=JUNGLE)
    parser.add_argument("--local", action="store_true",
                        help="on this PC: the SDK's Java with a smaller heap, and plain output")
    args = parser.parse_args(argv)
    out = os.path.join(REPO, args.out)
    return 1 if run(args.key, out, args.jungle, args.local) else 0


if __name__ == "__main__":
    sys.exit(main())
