"""Build the glance app's store upload file and check it (ci-store-export).

    python3 tools/ci/store_export.py [--key <key.der>] [--out <dir>/Tally.iq]

CI runs it inside the simulator image, after the glance job's tests, with that job's throwaway
key and generated rules (tools/gen_shared.py must have run). It builds every watch in the
manifest, so a packaging error fails the PR rather than the day of a release.

Besides a failed build it fails on a launcher icon scaling warning: each listed watch has an icon
of its own size (monkey.jungle), and the compiler picks it by preferring the later resource path
for a duplicate ID, so a compiler change could bring the scaling back with no other sign.

Exit code 0 means the file was built and clean. Stdlib only, like the other CI scripts.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
JUNGLE = "apps/glance/monkey.jungle"
OUT = "apps/glance/bin/store/Tally.iq"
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


def export(key, out):
    """Runs the export. Returns (exit status, its output)."""
    monkeyc = shutil.which("monkeyc") or "monkeyc"
    os.makedirs(os.path.dirname(out), exist_ok=True)
    try:
        done = subprocess.run([monkeyc, "-e", "-r", "-w", "-l", "3", "-f", JUNGLE, "-y", key, "-o", out], cwd=REPO,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace",
                              check=False)
    except OSError as error:
        return 127, f"couldn't run the compiler: {error}"
    return done.returncode, done.stdout


def main():
    parser = argparse.ArgumentParser(description="Build the glance app's store upload file.")
    parser.add_argument("--key", default=os.environ.get("KEY", "/key.der"))
    parser.add_argument("--out", default=OUT)
    args = parser.parse_args()
    out = os.path.join(REPO, args.out)
    if os.path.exists(out):
        os.remove(out)
    status, output = export(args.key, out)
    print("::group::Store export", flush=True)
    print(output, flush=True)
    print("::endgroup::", flush=True)
    built = os.path.exists(out)
    problems = problems_with(status, output, built)
    for problem in problems:
        print(f"::error title=Store upload file::{problem}", flush=True)
    size = f"{os.path.getsize(out) // 1024} KB" if built else "not built"
    print(f"STORE,{'FAILED' if problems else 'ok'},{size}", flush=True)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
