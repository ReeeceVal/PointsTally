"""Run the screens tour on each other screen type of the launch list (store-screens).

    bash tools/ci/screen_sets.sh     inside the simulator image, as CI's Screens tour job runs it

The glance job tours the VA5 and compares it with tools/screens/approved/. This does the same for
every other set in tools/screens/compare.py's SETS, one watch per screen type, each against its
own tools/screens/approved/<watch>/: it builds their screens builds side by side, then captures
each into tools/screens/bin/new/<watch>/ and compares it.

With SCREENS_RESULT=<file> (CI) the outcome goes to that file, first line pass or fail, then the
capture's and compare's lines, and a screens change alone exits 0: the Screens job reports it,
as for the VA5. A build that fails, or a capture that didn't finish (an INCOMPLETE line, and
compare.INCOMPLETE left in its captures for approve.py to refuse), exits 1 either way, so it
never reads as a change to approve. Stdlib only, like the other CI scripts.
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
    """Captures and compares one set. Returns (whether it was captured completely, whether it
    matched, the lines to report). An incomplete capture is the job's failure, never a change to
    approve: it gets an INCOMPLETE line and leaves compare.INCOMPLETE in its captures, which
    approve.py refuses (a partial screens.csv would otherwise delete approved images)."""
    new, approved = cmp.set_dirs(device)
    lines = []
    print(f"::group::Screens: capture ({device})", flush=True)
    out = io.StringIO()
    try:
        with contextlib.redirect_stdout(out):
            captured = cap.main([prg, "--device", device, "--out", new]) == 0
    except Exception as error:  # any failure leaves the set incomplete; the other sets go on
        captured = False
        out.write(f"PROBLEM,the simulator run failed: {error}\n")
    # capture.py's PROBLEM lines are reported below, with the watch's name.
    print("".join(line + "\n" for line in out.getvalue().splitlines() if not line.startswith("PROBLEM,")),
          end="", flush=True)
    print("::endgroup::", flush=True)
    lines += [f"PROBLEM,{device}," + line[len("PROBLEM,"):] for line in out.getvalue().splitlines()
              if line.startswith("PROBLEM,")]
    try:
        problems, warnings, summary = cmp.compare(new, approved, cmp.SETS[device]["folder"])
    except (OSError, ValueError) as error:
        captured, problems, warnings, summary = False, [], [], None
        lines.append(f"PROBLEM,{device},nothing to compare: {error}")
    if not captured:
        reason = lines[0].split(",", 2)[2] if lines else "the capture failed"
        lines.insert(0, f"INCOMPLETE,{device},{reason}")
        os.makedirs(new, exist_ok=True)
        with open(os.path.join(new, cmp.INCOMPLETE), "w", encoding="utf-8", newline="\n") as f:
            f.write(reason + "\n")
    lines += problems + warnings + ([summary] if summary else [])
    for line in lines:
        print(line, flush=True)
    for warning in warnings:
        print(f"::warning title=Memory near its budget ({device})::{warning}", flush=True)
    if not captured:
        print(f"::error title=Screens not captured ({device})::{reason}. Not a change to approve: see this job's log.",
              flush=True)
    return captured, captured and not problems, lines


def finish(results, result_path):
    """Writes the result file, when there is one, and returns the exit code. results are check()'s
    tuples. The file's first line is pass or fail, then every set's lines. The exit code is 1 when
    a set's capture was incomplete, whatever the file says; with a result file a screens change
    alone exits 0, for the Screens job to report, and without one it exits 1."""
    complete = all(captured for captured, _, _ in results)
    matched = complete and all(ok for _, ok, _ in results)
    if result_path:
        os.makedirs(os.path.dirname(os.path.abspath(result_path)), exist_ok=True)
        with open(result_path, "w", encoding="utf-8", newline="\n") as f:
            f.write("".join(line + "\n" for line in ["pass" if matched else "fail"]
                            + [line for _, _, lines in results for line in lines]))
        return 0 if complete else 1
    return 0 if matched else 1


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
    return finish([check(device, builds[device].result()[0]) for device in sets], os.environ.get("SCREENS_RESULT"))


if __name__ == "__main__":
    sys.exit(main())
