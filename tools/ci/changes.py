"""Which CI jobs a change needs. CONTRIBUTING.md (Checks) explains the fast paths.

    py tools/ci/changes.py docs-only <base> <head>    # prints "true" or "false"
    py tools/ci/changes.py docs-only --paths a.md b   # the same, for a list of paths
    py tools/ci/changes.py affected <base> <head>     # prints the apps to test, as JSON
    py tools/ci/changes.py affected --paths a b       # the same, for a list of paths (a workflow
                                                      # path counts as every app: it can't look inside)
    py tools/ci/changes.py ci [field|glance|widget|api|weekly|weekly-widget]   # all of it, as GitHub step outputs
    py tools/ci/changes.py release                    # whether the watch checks run, likewise

"release" prints "run=true" for a PR that changes the version, which every release does, and for
a manual run that asks with the watches input (ci-watch-checks). Anything else is "run=false".

A change is docs-only when every changed path is Markdown or under docs/. CI then skips the
simulator and PowerShell jobs; the repo checks (brand names, private files) always run.

"affected" names the apps whose simulator job a change needs (ROADMAP #041, ci-path-filter):
some of APPS, such as ["field", "glance"]. Each app runs only for the paths it is built or
tested from (APP_INPUTS); the widget (#052) and the API build (api-watch-spike) compile the glance
app's source, so a glance change runs them too. Any other path, a Python tool, a store image or a PowerShell script, runs no app: the
repo checks and the PowerShell job cover those. The workflow runs every app only when the
simulator job or its image changed. A release (watch_checks_needed) runs every app and the store
export whatever it changed, so a gap in APP_INPUTS is caught before anything ships. test_ci.py fails if a monkey.jungle builds from a folder its
app's inputs leave out, so a new source folder can't lose its tests unnoticed.

"ci" reads the GitHub event and prints, for $GITHUB_OUTPUT:
    docs-only=...   every path is documentation
    apps=[...]      the apps whose simulator job runs
    powershell=...  whether the PowerShell job runs: a .ps1/.psm1/.psd1, tools/kit/ or the workflow
    store=...       whether the glance job builds the store upload file: a release, or a change to
                    what packaging reads (STORE_INPUTS)
    tested=...      for a push to main, the PR whose squash merge it is when CI passed on a head
                    with the same tree; the push then runs no app and no PowerShell job
A PR compares its base and head, a push to main its before and after commits. A manual run, or a
push with no earlier commit to compare (a new branch, or one rewritten away), runs everything.
A manual run with the weekly-watches input runs only the weekly app's job beside that check (#022).
Given an app, it adds "run=true" or "run=false" for that app's simulator job.

Stdlib only, like the other CI scripts.
"""

import json
import os
import posixpath
import re
import subprocess
import sys
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DOCS_DIRS = ("docs/",)
DOCS_SUFFIXES = (".md",)
APPS = ("field", "glance", "widget", "api", "weekly", "weekly-widget")
# Release.cmd changes this in every release, whichever PR carries it.
RELEASE_FILE = "shared/source/Version.mc"
WORKFLOW = ".github/workflows/ci.yml"
# What each app's simulator job builds or runs, as path prefixes. The widget compiles the glance
# app's source, generated rules and demo (ROADMAP #052), but not its screens tour; the glance job
# also runs the screens tour and the store export.
_GLANCE_SOURCE = ("apps/glance/", "shared/", "tools/glance_demo/", "tools/gen_shared.py")
_WEEKLY_SOURCE = ("apps/weekly/", "apps/glance/source/Marks.mc", "apps/glance/source/Palette.mc", "apps/glance/palette/",
                  "apps/glance/resources/", "apps/glance/channel/beta/", "apps/glance/gen/", "shared/", "tools/gen_shared.py")
APP_INPUTS = {
    "field": ("apps/field/", "shared/"),
    "glance": _GLANCE_SOURCE + ("tools/screens/", "tools/ci/store_export.py"),
    "widget": ("apps/widget/",) + _GLANCE_SOURCE,
    "api": ("apps/api/",) + _GLANCE_SOURCE,
    # Weekly Points (weekly-app) takes the rules, two source files and the resources of the glance app.
    "weekly": _WEEKLY_SOURCE,
    # The same app for older watches (weekly-widget) compiles Weekly Points' own source.
    "weekly-widget": ("apps/weekly-widget/", "apps/glance/icons/", "tools/gen_weekly_light.py") + _WEEKLY_SOURCE,
}
# The simulator jobs' own machinery, which every app runs through.
EVERY_APP = ("tools/ci/monkeyc.sh", "tools/ci/simrun.py")
# The jungles each app's job builds (the glance job's screens build included).
JUNGLES = {
    "field": ("apps/field/monkey.jungle",),
    "glance": ("apps/glance/monkey.jungle", "tools/screens/screens.jungle", "tools/screens/catalogue.jungle"),
    "widget": ("apps/widget/monkey.jungle",),
    "api": ("apps/api/monkey.jungle",),
    "weekly": ("apps/weekly/monkey.jungle",),
    "weekly-widget": ("apps/weekly-widget/monkey.jungle",),
}
# What the store export reads beyond the shared source: a packaging error or a scaled launcher
# icon shows up when one of these changes, so the export runs then, as well as for a release.
# palette/ and layout/ hold the code only some watches build, and the export is CI's only build
# of every watch outside a release (compile_check.py builds them before a push, where there's an SDK).
# channel/ holds the dev build's name and badged icons (dev-channel): the export builds the repo's
# own jungle, so a badge drawn at the wrong size fails it there.
STORE_INPUTS = ("apps/glance/manifest.xml", "apps/glance/monkey.jungle", "apps/glance/icons/", "apps/glance/channel/",
                "apps/glance/resources/drawables/", "apps/glance/palette/", "apps/glance/layout/",
                "tools/ci/store_export.py")
POWERSHELL_SUFFIXES = (".ps1", ".psm1", ".psd1")
POWERSHELL_PATHS = ("tools/kit/", WORKFLOW)
API = "https://api.github.com"


def _normal(path):
    return path.replace("\\", "/")


def is_docs_path(path):
    path = _normal(path)
    return path.startswith(DOCS_DIRS) or path.lower().endswith(DOCS_SUFFIXES)


def is_docs_only(paths):
    """True when there is at least one path and every one is documentation."""
    paths = [p for p in paths if p.strip()]
    return bool(paths) and all(is_docs_path(p) for p in paths)


def apps_for_path(path, workflow_reaches_apps=True):
    """The apps one changed path needs tested. workflow_reaches_apps=False when the workflow's
    change leaves the simulator job alone (simulator_job_changed)."""
    path = _normal(path)
    if is_docs_path(path):
        return set()
    if path.startswith(EVERY_APP) or (path == WORKFLOW and workflow_reaches_apps):
        return set(APPS)
    return {app for app, inputs in APP_INPUTS.items() if path.startswith(inputs)}


def affected_apps(paths, workflow_reaches_apps=True):
    """The apps a change needs tested, in a fixed order. No paths at all runs every app: an empty
    diff is more likely a mistake than a change."""
    paths = [p for p in paths if p.strip()]
    if not paths:
        return list(APPS)
    needed = set()
    for path in paths:
        needed |= apps_for_path(path, workflow_reaches_apps)
    return [app for app in APPS if app in needed]


def powershell_needed(paths):
    return any(_normal(p).endswith(POWERSHELL_SUFFIXES) or _normal(p).startswith(POWERSHELL_PATHS)
               for p in paths)


def store_inputs_changed(paths):
    return any(_normal(p).startswith(STORE_INPUTS) for p in paths)


def jungle_paths(jungle):
    """The repo paths a jungle builds from (every *sourcePath and *resourcePath, and the
    manifest), relative to the repo root, with its own $(variables) filled in."""
    with open(os.path.join(ROOT, jungle), encoding="utf-8") as f:
        text = f.read()
    values = {}
    for line in text.splitlines():
        match = re.match(r"\s*([\w.]+)\s*=\s*(.*?)\s*$", line)
        if match and not line.lstrip().startswith("#"):
            values[match.group(1)] = match.group(2)

    def expand(value):
        return re.sub(r"\$\(([\w.]+)\)", lambda m: values.get(m.group(1), ""), value)

    base = posixpath.dirname(jungle)
    found = set()
    for key, value in values.items():
        if not (key.endswith(("sourcePath", "resourcePath")) or key == "project.manifest"):
            continue
        for part in expand(value).split(";"):
            if part.strip():
                found.add(posixpath.normpath(posixpath.join(base, part.strip())))
    return sorted(found)


def uncovered_jungle_paths():
    """(app, jungle, path) for each folder a jungle builds from that its app's inputs leave out."""
    missing = []
    for app, jungles in JUNGLES.items():
        for jungle in jungles:
            for path in jungle_paths(jungle):
                if not (path + "/").startswith(APP_INPUTS[app]):
                    missing.append((app, jungle, path))
    return missing


def _git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True,
                          encoding="utf-8").stdout


def changed_paths(base, head):
    # Three dots: what the PR changes since it left base, not what base gained meanwhile. For
    # a push, base is the commit main was at before it, so this is the push's own change.
    # Renames count as both the old and the new path.
    return _git("diff", "--name-only", "--no-renames", f"{base}...{head}").splitlines()


def commit_exists(sha):
    return subprocess.run(
        ["git", "cat-file", "-e", f"{sha}^{{commit}}"], cwd=ROOT, capture_output=True,
    ).returncode == 0


def simulator_job(text):
    """The workflow's lines that decide what the app jobs run: the image pin and the simulator
    job, from its "  simulator:" line to the next job."""
    lines = text.splitlines()
    kept = [line for line in lines if line.strip().startswith("TESTER_IMAGE:")]
    inside = False
    for line in lines:
        if re.match(r"^  [\w-]+:\s*$", line):
            inside = line.strip() == "simulator:"
        if inside:
            kept.append(line)
    return kept


def simulator_job_changed(base, head):
    """Whether the workflow's change between two commits reaches the app jobs. Anything that
    can't be read counts as a change. Like changed_paths, it compares head with where it left
    base, so a simulator change main made since then doesn't count."""
    try:
        fork = _git("merge-base", base, head).strip()
        before = _git("show", f"{fork}:{WORKFLOW}")
        after = _git("show", f"{head}:{WORKFLOW}")
    except subprocess.CalledProcessError:
        return True
    return simulator_job(before) != simulator_job(after) or not simulator_job(after)


def _api(path):
    request = urllib.request.Request(f"{API}/repos/{os.environ['GITHUB_REPOSITORY']}/{path}", headers={
        "Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    })
    with urllib.request.urlopen(request, timeout=20) as response:
        return json.load(response)


def tested_as_pr(sha):
    """The number of the PR whose squash merge made this commit, when CI passed on that PR's
    head and the head has the same tree, so the push holds nothing CI hasn't tested. None when
    it isn't one, or when anything can't be read (the push then runs as usual)."""
    if not (os.environ.get("GITHUB_TOKEN") and os.environ.get("GITHUB_REPOSITORY")):
        return None
    try:
        tree = _git("rev-parse", f"{sha}^{{tree}}").strip()
        for pr in _api(f"commits/{sha}/pulls"):
            if pr.get("merge_commit_sha") != sha:
                continue
            head = pr["head"]["sha"]
            if _api(f"git/commits/{head}")["tree"]["sha"] != tree:
                return None
            name = urllib.parse.quote("CI passed")
            runs = _api(f"commits/{head}/check-runs?check_name={name}")["check_runs"]
            if any(run.get("conclusion") == "success" for run in runs):
                return pr["number"]
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError):
        return None
    return None


def event_range(event_name, event):
    """The (base, head) a GitHub event changed, or None to run everything."""
    if event_name == "pull_request":
        pr = event["pull_request"]
        return pr["base"]["sha"], pr["head"]["sha"]
    if event_name == "push":
        before, after = event.get("before", ""), event.get("after", "")
        # A new branch has an all-zero "before", which no commit matches.
        if before and after and commit_exists(before):
            return before, after
    return None


def ci_outputs(event_name, event, app=None):
    """The step outputs for one GitHub event, as "key=value" lines."""
    commits = event_range(event_name, event)
    tested = None
    if commits is None:
        paths = None
        docs_only, apps, powershell, store = False, list(APPS), True, True
    else:
        paths = changed_paths(*commits)
        workflow = WORKFLOW not in [_normal(p) for p in paths] or simulator_job_changed(*commits)
        docs_only, apps = is_docs_only(paths), affected_apps(paths, workflow)
        powershell, store = powershell_needed(paths), store_inputs_changed(paths)
        if event_name == "push" and (apps or powershell):
            tested = tested_as_pr(commits[1])
            if tested:
                apps, powershell, store = [], False, False
    # A run asked to check Weekly Points on many watches does only that, and its tests (#022).
    asked = (event.get("inputs") or {}).get("weekly-watches") if event_name == "workflow_dispatch" else None
    if asked:
        apps, powershell, store = ["weekly-widget" if asked.startswith("older:") else "weekly"], False, False
    # The release sweep: a release runs every app and the store export whatever it changed, so
    # a gap in APP_INPUTS is caught before anything ships.
    if watch_checks_needed(event_name, event, paths):
        apps, store = list(APPS), True
    lines = [f"docs-only={'true' if docs_only else 'false'}",
             f"apps={json.dumps(apps, separators=(',', ':'))}",
             f"powershell={'true' if powershell else 'false'}",
             f"store={'true' if store else 'false'}",
             f"tested={tested or ''}"]
    if app is not None:
        lines.append(f"run={'true' if app in apps else 'false'}")
    return lines


def watch_checks_needed(event_name, event, paths=None):
    """Whether this GitHub event runs the watch checks. The push that merges a release isn't
    one: its PR already ran them. paths: the PR's changed paths, when already known."""
    if event_name == "workflow_dispatch":
        return str((event.get("inputs") or {}).get("watches", "")).lower() == "true"
    if event_name == "pull_request":
        if paths is None:
            paths = changed_paths(*event_range(event_name, event))
        return RELEASE_FILE in [_normal(path) for path in paths]
    return False


def main(argv):
    if argv == ["release"]:
        with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as f:
            event = json.load(f)
        print(f"run={'true' if watch_checks_needed(os.environ['GITHUB_EVENT_NAME'], event) else 'false'}")
        return 0
    if argv[:1] == ["ci"] and len(argv) <= 2 and set(argv[1:]) <= set(APPS):
        with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as f:
            event = json.load(f)
        app = argv[1] if len(argv) == 2 else None
        print("\n".join(ci_outputs(os.environ["GITHUB_EVENT_NAME"], event, app)))
        return 0
    if len(argv) < 2 or argv[0] not in ("docs-only", "affected"):
        print(__doc__, file=sys.stderr)
        return 2
    if argv[1] == "--paths":
        paths = argv[2:]
        workflow = True
    elif len(argv) == 3:
        paths = changed_paths(argv[1], argv[2])
        workflow = simulator_job_changed(argv[1], argv[2])
    else:
        print(__doc__, file=sys.stderr)
        return 2
    if argv[0] == "docs-only":
        print("true" if is_docs_only(paths) else "false")
    else:
        print(json.dumps(affected_apps(paths, workflow), separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
