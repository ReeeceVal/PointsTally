"""Run the simulator checks in GitHub's CI for this branch's HEAD, and report back (fast-test-loop).

    py tools/ci/ci_test.py              push, then find or start the CI run for HEAD and wait
    py tools/ci/ci_test.py --no-push    the same for a HEAD that's already pushed
    py tools/ci/ci_test.py --new        start a fresh manual run, even if HEAD has one
    py tools/ci/ci_test.py --watches    the same, also checking every listed watch and its screens
    py tools/ci/ci_test.py --run <id>   only summarise a given run

CI-Test.cmd is the double-click wrapper. The Windows simulator on the dev PC takes 25+ min for
the glance app's unit tests, which CI's Linux simulator runs in about 7 s (#139), so this is the
normal way to run them. Sim.cmd test stays as the slow offline fallback.

A branch with an open PR gets a CI run from the push itself, and that run is used. Otherwise it
starts a manual one (ci.yml's workflow_dispatch, which builds and tests every app), and so it does
when the PR gets no run (GitHub skips a PR with merge conflicts). It never starts a second run for
a commit that has a usable one (one that wasn't cancelled or timed out), unless --new asks. The
full log goes to bin/ci/<run>.log.

Exit codes: 0 all passed, 1 a build, test or check failed (or this script couldn't run), 2 only
the screens changed: look, then Approve-Screens.cmd, which finds the same run.

Stdlib only, like the other CI scripts. Needs git and gh (logged in).
"""

import argparse
import json
import os
import re
import subprocess
import sys
import time

from conventions import remote_branch_for

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKFLOW = "ci.yml"
#: How a many-watches run's title starts (ci.yml's run-name).
MANY_WATCHES = "Many watches"
LOG_DIR = os.path.join(ROOT, "bin", "ci")
# A manual run takes a few seconds to show in the run list.
FIND_TIMEOUT_S = 90
WAIT_TIMEOUT_S = 25 * 60
POLL_S = 10

PASSED, FAILED, SCREENS_ONLY = 0, 1, 2
# Jobs whose failure is only the screens (ci.yml): everything else red is a real failure. "CI
# passed" goes red with them, so it counts as screens-only when nothing else failed.
SCREENS_JOBS = {"Screens", "CI passed"}
# Roll-ups that only repeat other jobs' results: never shown on their own.
ROLLUP_JOBS = {"CI passed", "Build and unit tests (vivoactive5)"}
# Conclusions that say nothing about the code, so a run that ended so is never reused.
UNUSABLE = {"cancelled", "timed_out", "startup_failure", "stale"}
APP_JOB_RE = re.compile(r"^Build and unit tests \((?P<app>field|glance|widget|api|weekly|weekly-widget)\)$")
# `gh run view --log` lines: "<job>\t<step>\t<timestamp> <text>".
LOG_LINE_RE = re.compile(r"^(?P<job>[^\t]*)\t[^\t]*\t(?:\S+Z )?(?P<text>.*)$")
TEST_RESULT_RE = re.compile(r"^(?P<name>\w+)\s+(?P<result>FAIL|ERROR)\s*$")
TOTALS_RE = re.compile(r"^(?:PASSED|FAILED) \(passed=\d+, failed=\d+, errors=\d+\)")
COMPILER_ERROR_RE = re.compile(r"^ERROR: ")
ANNOTATION_RE = re.compile(r"^##\[error\](?P<text>.*)$")


def gh(*args, retries=3):
    """gh's stdout, or exits with its error. A failure is retried: one TLS timeout ended a
    20-minute wait on the first try (4 Nov). Starting a run is the one call that isn't."""
    for attempt in range(retries + 1):
        result = subprocess.run(["gh", *args], capture_output=True, text=True, encoding="utf-8", errors="replace")
        if result.returncode == 0:
            return result.stdout
        if attempt < retries:
            print(f"ci-test: gh {' '.join(args[:2])} failed, retrying: {result.stderr.strip()}", file=sys.stderr)
            time.sleep(5)
    sys.exit(f"ci-test: gh {' '.join(args[:3])} failed: {result.stderr.strip()}")


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True, check=True, cwd=ROOT).stdout.strip()


def parse_log(log):
    """What a run's log says, per job: {job: {"tests": [...], "failed": [...], "errors": [...],
    "screens": [...]}}. Only the lines worth showing are kept."""
    jobs = {}
    for line in log.splitlines():
        match = LOG_LINE_RE.match(line)
        if not match:
            continue
        job, text = match.group("job"), match.group("text").rstrip()
        entry = jobs.setdefault(job, {"tests": [], "failed": [], "errors": [], "screens": []})
        if TOTALS_RE.match(text):
            entry["tests"].append(text)
        elif result := TEST_RESULT_RE.match(text):
            entry["failed"].append(f"{result.group('name')} {result.group('result')}")
        elif COMPILER_ERROR_RE.match(text):
            entry["errors"].append(text)
        elif annotation := ANNOTATION_RE.match(text):
            # Skip the annotations that only repeat the totals or a step's exit code.
            message = annotation.group("text")
            if not TOTALS_RE.match(message) and not message.startswith("Process completed with exit code"):
                entry["errors"].append(message)
        elif text.startswith(("SCREENS,", "CHANGED,", "NEW,", "MISSING,", "NEAR BUDGET,", "INCOMPLETE,")):
            if text not in entry["screens"]:
                entry["screens"].append(text)
    return jobs


def screens_compared(parsed):
    """Whether the Screens job got as far as comparing: its log has a SCREENS line."""
    return any(line.startswith("SCREENS,") for line in parsed.get("Screens", {}).get("screens", []))


def outcome(jobs, parsed):
    """PASSED, FAILED or SCREENS_ONLY from {job name: conclusion} and parse_log's result. A red
    Screens job with no SCREENS line, or any INCOMPLETE line, is a capture that failed, not a
    change to approve."""
    red = {name for name, conclusion in jobs.items() if conclusion not in ("success", "skipped")}
    if not red:
        return PASSED
    # A tour that didn't finish (screen_sets.py) is a failure even if its job's red was missed.
    if any(line.startswith("INCOMPLETE,") for details in parsed.values() for line in details["screens"]):
        return FAILED
    if red <= SCREENS_JOBS and "Screens" in red and screens_compared(parsed):
        return SCREENS_ONLY
    return FAILED


def summary(run_id, url, jobs, parsed, log_path):
    """The lines to print: one per app job, the failures under it, then the screens and the verdict."""
    lines = [f"CI run {run_id}: {url}"]
    verdict = outcome(jobs, parsed)
    # The apps first, always in the same order, then any other job that failed.
    for name, conclusion in sorted(jobs.items(), key=lambda job: (not APP_JOB_RE.match(job[0]), job[0])):
        app = APP_JOB_RE.match(name)
        details = parsed.get(name, {})
        if app:
            totals = details.get("tests", [])
            if totals:
                result = totals[-1]
            elif conclusion == "success":
                # A green app job with no tests is one the change doesn't touch (changes.py).
                result = "not touched by this change"
            elif conclusion == "cancelled":
                result = "cancelled (by a newer push, or by hand)"
            else:
                result = "no test results"
            lines.append(f"  {app.group('app'):7} {conclusion:8} {result}")
        elif conclusion in ("success", "skipped") or name in ROLLUP_JOBS:
            continue
        elif name == "Screens" and verdict == SCREENS_ONLY:
            continue  # the screens lines and the verdict say it
        elif name == "Screens" and not screens_compared(parsed):
            lines.append(f"  Screens: {conclusion}, and nothing was compared (the capture failed?)")
            continue
        else:
            lines.append(f"  {name}: {conclusion}")
        for failed in details.get("failed", []):
            lines.append(f"      {failed}")
        if conclusion not in ("success", "skipped"):
            for error in details.get("errors", [])[:5]:
                lines.append(f"      {error}")
    # The Screens job's lines cover every screen set; an app job's only its own.
    screens = parsed.get("Screens", {}).get("screens") or next((d["screens"] for d in parsed.values() if d["screens"]), [])
    for line in screens:
        lines.append(f"  {line}")
    if verdict == PASSED:
        lines.append("All passed.")
    elif verdict == SCREENS_ONLY:
        lines.append("Only the screens changed. Look, then approve: ./Approve-Screens.cmd")
    else:
        lines.append("FAILED (above).")
    lines.append(f"Full log: {log_path}")
    return lines


def runs_for(branch, head, event):
    """This commit's CI runs on this branch for one event, newest first, as gh lists them. A
    many-watches run tests only Weekly Points, so it's left out."""
    args = ["run", "list", "--workflow", WORKFLOW, "--branch", branch, "--event", event, "--limit", "20",
            "--json", "databaseId,headSha,status,conclusion,event,displayTitle"]
    return [r for r in json.loads(gh(*args))
            if r["headSha"] == head and not r.get("displayTitle", "").startswith(MANY_WATCHES)]


def usable(run):
    """Still going, or finished with a result that says something about the code."""
    return run["status"] != "completed" or run["conclusion"] not in UNUSABLE


def find_run(branch, head, event, exclude=()):
    """The newest usable run for this commit, leaving out the ids in exclude, or None."""
    return next((r for r in runs_for(branch, head, event) if usable(r) and r["databaseId"] not in exclude), None)


def open_pr(branch):
    """Whether the branch has an open PR. `gh pr list` exits 0 with [] when it hasn't, so a gh
    failure is retried rather than read as "no PR" (which would start a second run)."""
    return bool(json.loads(gh("pr", "list", "--head", branch, "--state", "open", "--json", "number")))


def wait_for(find):
    """find()'s first run within FIND_TIMEOUT_S, or None."""
    deadline = time.monotonic() + FIND_TIMEOUT_S
    while (run := find()) is None:
        if time.monotonic() > deadline:
            return None
        time.sleep(3)
    return run


def run_for_head(branch, head, new=False, watches=False):
    """The run that tests HEAD: the PR's, an earlier manual one, or a new manual one. watches
    always starts a new manual one that also checks every listed watch (store-screens)."""
    new = new or watches
    if not new and open_pr(branch):
        print("ci-test: the branch has an open PR, so its CI run is used.")
        run = wait_for(lambda: find_run(branch, head, "pull_request"))
        if run:
            return run
        print(f"ci-test: the PR got no usable run in {FIND_TIMEOUT_S} s (merge conflicts, or it was "
              "cancelled), so a manual one is started.")
    elif not new and (run := find_run(branch, head, "workflow_dispatch")):
        print(f"ci-test: run {run['databaseId']} already tests this commit (--new starts another).")
        return run
    # The runs already there, so the new one isn't mistaken for one of them.
    earlier = {r["databaseId"] for r in runs_for(branch, head, "workflow_dispatch")}
    gh("workflow", "run", WORKFLOW, "--ref", branch, *(["-f", "watches=true"] if watches else []), retries=0)
    print(f"ci-test: started a manual CI run{' with every listed watch' if watches else ''}.")
    run = wait_for(lambda: find_run(branch, head, "workflow_dispatch", earlier))
    if not run:
        sys.exit(f"ci-test: the manual run didn't show after {FIND_TIMEOUT_S} s. See: gh run list --workflow {WORKFLOW}")
    return run


def wait_until_done(run_id):
    started = time.monotonic()
    shown = None
    while True:
        view = json.loads(gh("run", "view", str(run_id), "--json", "status,jobs"))
        done = sum(1 for j in view["jobs"] if j["status"] == "completed")
        progress = f"{done}/{len(view['jobs'])} jobs done"
        if view["status"] == "completed":
            if shown:
                print(f"ci-test: finished in {time.monotonic() - started:.0f} s.")
            return
        if progress != shown:
            print(f"ci-test: {view['status']}, {progress} ({time.monotonic() - started:.0f} s)", flush=True)
            shown = progress
        if time.monotonic() - started > WAIT_TIMEOUT_S:
            sys.exit(f"ci-test: run {run_id} still not done after {WAIT_TIMEOUT_S // 60} min.")
        time.sleep(POLL_S)


def report(run_id):
    view = json.loads(gh("run", "view", str(run_id), "--json", "url,jobs"))
    jobs = {j["name"]: j["conclusion"] for j in view["jobs"]}
    log = gh("run", "view", str(run_id), "--log")
    os.makedirs(LOG_DIR, exist_ok=True)
    log_path = os.path.join(LOG_DIR, f"{run_id}.log")
    with open(log_path, "w", encoding="utf-8") as f:
        f.write(log)
    parsed = parse_log(log)
    print("\n".join(summary(run_id, view["url"], jobs, parsed, os.path.relpath(log_path, ROOT))))
    return outcome(jobs, parsed)


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--no-push", action="store_true", help="HEAD is already pushed")
    parser.add_argument("--new", action="store_true", help="start a fresh manual run, even if HEAD has one")
    parser.add_argument("--watches", action="store_true",
                        help="start a manual run that also checks every listed watch and its screens, as a release does")
    parser.add_argument("--run", type=int, help="only summarise this run")
    args = parser.parse_args(argv)
    if args.run is not None:
        wait_until_done(args.run)
        return report(args.run)

    local = git("rev-parse", "--abbrev-ref", "HEAD")
    if local == "main":
        sys.exit("ci-test: on main. Run this on a branch.")
    # Untracked files count too: a new source file that was never added would be left out of CI.
    if git("status", "--porcelain"):
        sys.exit("ci-test: there are uncommitted or untracked files, and CI only tests what's pushed. "
                 "Commit them (or gitignore them) first.")
    branch = remote_branch_for(local)
    head = git("rev-parse", "HEAD")
    if args.no_push:
        remote = git("ls-remote", "origin", f"refs/heads/{branch}").split("\t")[0]
        if remote != head:
            sys.exit(f"ci-test: origin/{branch} isn't at HEAD ({head[:7]}). Push it, or drop --no-push.")
    else:
        print(f"ci-test: pushing {head[:7]} to {branch} ...", flush=True)
        if subprocess.run(["git", "push", "-u", "origin", f"HEAD:{branch}"], cwd=ROOT).returncode != 0:
            sys.exit("ci-test: the push failed (above).")
    run = run_for_head(branch, head, args.new, args.watches)
    run_id = run["databaseId"]
    print(f"ci-test: waiting for run {run_id} (gh run watch {run_id} shows it live) ...", flush=True)
    wait_until_done(run_id)
    return report(run_id)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
