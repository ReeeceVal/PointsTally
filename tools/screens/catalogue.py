"""Builds the screen catalogue's page from a CI capture, and opens it (screen-catalogue).

    py tools/screens/catalogue.py                push, capture HEAD in CI (or reuse a capture of it), build the page
    py tools/screens/catalogue.py --new          capture again, even if HEAD has one
    py tools/screens/catalogue.py --run <id>     the page from a given CI run
    py tools/screens/catalogue.py --from <dir>   the page from a capture already on this PC
    --no-open                                    don't open the page

Catalogue.cmd is the double-click wrapper. The capture is CI's Catalogue workflow, which runs only
when this starts it. The page goes to tools/screens/bin/catalogue/index.html.

Stdlib only, like the other CI scripts. Needs git and gh (logged in).
"""

import argparse
import json
import os
import pathlib
import shutil
import subprocess
import sys
import webbrowser

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "catalogue"))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "ci"))
import ci_test  # noqa: E402
import page  # noqa: E402
from conventions import remote_branch_for  # noqa: E402

WORKFLOW = "catalogue.yml"
DEFAULT_DIR = os.path.join(HERE, "bin", "catalogue")
ARTIFACT = "catalogue"


def runs_for(branch, head):
    """This commit's catalogue runs, newest first."""
    args = ["run", "list", "--workflow", WORKFLOW, "--branch", branch, "--limit", "20",
            "--json", "databaseId,headSha,status,conclusion"]
    return [r for r in json.loads(ci_test.gh(*args)) if r["headSha"] == head]


def run_for_head(branch, head, new=False):
    """A usable capture of HEAD, or a new one."""
    runs = runs_for(branch, head)
    earlier = {r["databaseId"] for r in runs}
    if not new:
        # Only a run still going or finished well: a failed one may have nothing to download.
        reusable = next((r for r in runs if r["status"] != "completed" or r["conclusion"] == "success"), None)
        if reusable:
            print(f"catalogue: run {reusable['databaseId']} already captures this commit (--new starts another).")
            return reusable
    ci_test.gh("workflow", "run", WORKFLOW, "--ref", branch, retries=0)
    print("catalogue: started a capture in CI.")
    run = ci_test.wait_for(lambda: next((r for r in runs_for(branch, head) if r["databaseId"] not in earlier), None))
    if not run:
        sys.exit(f"catalogue: the run didn't show. See: gh run list --workflow {WORKFLOW}")
    return run


def push_head():
    """Makes sure CI can see HEAD. Returns (branch on origin, commit)."""
    if ci_test.git("status", "--porcelain"):
        sys.exit("catalogue: there are uncommitted or untracked files, and CI only sees what's pushed. Commit them first.")
    local = ci_test.git("rev-parse", "--abbrev-ref", "HEAD")
    head = ci_test.git("rev-parse", "HEAD")
    if local == "main":
        if ci_test.git("ls-remote", "origin", "refs/heads/main").split("\t")[0] != head:
            sys.exit("catalogue: this main isn't what's on GitHub. Pull it first.")
        return "main", head
    branch = remote_branch_for(local)
    print(f"catalogue: pushing {head[:7]} to {branch} ...", flush=True)
    if subprocess.run(["git", "push", "-u", "origin", f"HEAD:{branch}"], cwd=ci_test.ROOT).returncode != 0:
        sys.exit("catalogue: the push failed (above).")
    return branch, head


def download(run_id, folder):
    """Replaces folder with the run's capture, keeping the old one if the download fails."""
    incoming = folder + ".new"
    shutil.rmtree(incoming, ignore_errors=True)
    os.makedirs(incoming)
    ci_test.gh("run", "download", str(run_id), "-n", ARTIFACT, "-D", incoming)
    shutil.rmtree(folder, ignore_errors=True)
    os.replace(incoming, folder)


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--new", action="store_true", help="capture again, even if HEAD has a capture")
    parser.add_argument("--run", type=int, help="build the page from this CI run")
    parser.add_argument("--from", dest="source", help="build the page from a capture in this folder")
    parser.add_argument("--no-open", action="store_true", help="don't open the page")
    args = parser.parse_args(argv)

    folder = DEFAULT_DIR
    if args.source:
        folder = os.path.abspath(args.source)
        label = f"from {folder}"
    else:
        if args.run is not None:
            run_id = args.run
            label = f"CI run {run_id}"
        else:
            branch, head = push_head()
            run_id = run_for_head(branch, head, args.new)["databaseId"]
            label = f"{branch} at {head[:7]}"
        print(f"catalogue: waiting for run {run_id} (gh run watch {run_id} shows it live) ...", flush=True)
        ci_test.wait_until_done(run_id)
        download(run_id, folder)

    path = page.build(folder, label)
    print(f"catalogue: {path}")
    if not args.no_open:
        webbrowser.open(pathlib.Path(path).as_uri())
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
