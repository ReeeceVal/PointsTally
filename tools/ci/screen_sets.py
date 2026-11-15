"""Run the screens tour on each other screen type of the launch list (store-screens).

    bash tools/ci/screen_sets.sh     inside the simulator image, as CI's Screens tour job runs it

The glance job tours the VA5 and compares it with tools/screens/approved/. This does the same for
every other set in tools/screens/compare.py's SETS, one watch per screen type, each against its
own tools/screens/approved/<watch>/: it builds their screens builds side by side, then captures
each into tools/screens/bin/new/<watch>/ and compares it.

With SCREENS_RESULT=<file> (CI) the outcome goes to that file, first line pass or fail, then the
capture's and compare's lines, and a screens change alone exits 0: the Screens job reports it,
as for the VA5. A build or capture that fails exits 1 either way, so it never reads as a change
to approve. Stdlib only, like the other CI scripts.
"""

import concurrent.futures
import contextlib
import io
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "screens"))
import capture as cap  # noqa: E402
import compare as cmp  # noqa: E402
import watch_checks as wc  # noqa: E402


def devices():
    """The sets this job checks: every one but the glance job's."""
    return [device for device in cmp.SETS if device != cmp.DEFAULT_DEVICE]


def check(device, prg):
    """Captures and compares one set. Returns (whether it was captured, whether it matched, the
    lines to report). A capture that fails is the job's failure, not a change to approve."""
    new, approved = cmp.set_dirs(device)
    lines = []
    print(f"::group::Screens: capture ({device})", flush=True)
    out = io.StringIO()
    try:
        with contextlib.redirect_stdout(out):
            captured = cap.main([prg, "--device", device, "--out", new]) == 0
    except (OSError, RuntimeError, ValueError) as error:
        captured = False
        out.write(f"PROBLEM,the simulator run failed: {error}\n")
    # capture.py's PROBLEM lines are reported below, with the watch's name.
    print("".join(line + "\n" for line in out.getvalue().splitlines() if not line.startswith("PROBLEM,")),
          end="", flush=True)
    print("::endgroup::", flush=True)
    lines += [f"PROBLEM,{device}," + line[len("PROBLEM,"):] for line in out.getvalue().splitlines()
              if line.startswith("PROBLEM,")]
    if not captured and not lines:
        lines.append(f"PROBLEM,{device},the capture failed")
    try:
        problems, warnings, summary = cmp.compare(new, approved, cmp.SETS[device]["folder"])
    except FileNotFoundError as error:
        captured, problems, warnings, summary = False, [f"PROBLEM,{device},nothing to compare: {error}"], [], None
    lines += problems + warnings + ([summary] if summary else [])
    for line in lines:
        print(line, flush=True)
    for warning in warnings:
        print(f"::warning title=Memory near its budget ({device})::{warning}", flush=True)
    if not captured:
        print(f"::error title=Screens not captured ({device})::{lines[0]}", flush=True)
    return captured, captured and not problems, lines


def main():
    sets = devices()
    with concurrent.futures.ThreadPoolExecutor(wc.PARALLEL) as pool:
        builds = {device: pool.submit(wc.build, device, "screens") for device in sets}
    failed_builds = []
    for device in sets:
        _, output = builds[device].result()
        if output:
            print(f"::group::Screens build failed: {device}\n{output}\n::endgroup::", flush=True)
            print(f"::error title=Screens build failed ({device})::see the build log", flush=True)
            failed_builds.append(device)
    if failed_builds:
        return 1
    ok, all_captured, report = True, True, []
    for device in sets:
        captured, matched, lines = check(device, builds[device].result()[0])
        ok, all_captured = ok and matched, all_captured and captured
        report += lines
    result = os.environ.get("SCREENS_RESULT")
    if result:
        os.makedirs(os.path.dirname(os.path.abspath(result)), exist_ok=True)
        with open(result, "w", encoding="utf-8", newline="\n") as f:
            f.write("".join(line + "\n" for line in ["pass" if ok else "fail"] + report))
        return 0
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
