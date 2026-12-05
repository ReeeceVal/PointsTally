"""Which CI jobs a change needs. CONTRIBUTING.md (Checks) explains the fast paths.

    py tools/ci/changes.py docs-only <base> <head>    # prints "true" or "false"
    py tools/ci/changes.py docs-only --paths a.md b   # the same, for a list of paths
    py tools/ci/changes.py affected <base> <head>     # prints the apps to test, as JSON
    py tools/ci/changes.py affected --paths a b       # the same, for a list of paths
    py tools/ci/changes.py ci [field|glance|widget|api]   # both, as GitHub step outputs
    py tools/ci/changes.py release                    # whether the watch checks run, likewise

"release" prints "run=true" for a PR that changes the version, which every release does, and for
a manual run that asks with the watches input (ci-watch-checks). Anything else is "run=false".

A change is docs-only when every changed path is Markdown or under docs/. CI then skips the
simulator and PowerShell jobs; the repo checks (brand names, private files) always run.

"affected" names the apps whose simulator job a change needs (ROADMAP #041): some of
["field", "glance", "widget", "api"], or [] for a docs-only change. A path under one app's folder
runs that app, and the glance app's folder runs the widget (#052) and the API build
(api-watch-spike) too, which compile it; shared/,
tools/ci/, the workflow and any path this list doesn't know run every app.

"ci" reads the GitHub event and prints "docs-only=..." and "apps=..." for $GITHUB_OUTPUT. A PR
compares its base and head, a push to main its before and after commits. A manual run, or a
push with no earlier commit to compare (a new branch, or one rewritten away), runs everything.
Given an app, it adds "run=true" or "run=false" for that app's simulator job.

Stdlib only, like the other CI scripts.
"""

import json
import os
import subprocess
import sys

DOCS_DIRS = ("docs/",)
DOCS_SUFFIXES = (".md",)
APPS = ("field", "glance", "widget", "api")
# Release.cmd changes this in every release, whichever PR carries it.
RELEASE_FILE = "shared/source/Version.mc"
# Paths that only some apps build, first match wins. The widget compiles the glance app's
# source, generated rules and demo (ROADMAP #052), and so does the API build (api-watch-spike),
# but neither its screens tour. Everything else
# (shared/, tools/ci/, the workflow, a new folder) is assumed to reach every app.
APP_PATHS = (
    (("apps/field/",), {"field"}),
    (("apps/widget/",), {"widget"}),
    (("apps/api/",), {"api"}),
    (("tools/screens/",), {"glance"}),
    (("apps/glance/", "tools/glance_demo/", "tools/gen_shared.py"), {"glance", "widget", "api"}),
)


def _normal(path):
    return path.replace("\\", "/")


def is_docs_path(path):
    path = _normal(path)
    return path.startswith(DOCS_DIRS) or path.lower().endswith(DOCS_SUFFIXES)


def is_docs_only(paths):
    """True when there is at least one path and every one is documentation."""
    paths = [p for p in paths if p.strip()]
    return bool(paths) and all(is_docs_path(p) for p in paths)


def apps_for_path(path):
    """The apps one changed path needs tested."""
    path = _normal(path)
    if is_docs_path(path):
        return set()
    for prefixes, apps in APP_PATHS:
        if path.startswith(prefixes):
            return set(apps)
    return set(APPS)


def affected_apps(paths):
    """The apps a change needs tested, in a fixed order. No paths at all runs every app, like
    docs-only does: an empty diff is more likely a mistake than a change."""
    paths = [p for p in paths if p.strip()]
    if not paths:
        return list(APPS)
    needed = set()
    for path in paths:
        needed |= apps_for_path(path)
    return [app for app in APPS if app in needed]


def changed_paths(base, head):
    # Three dots: what the PR changes since it left base, not what base gained meanwhile. For
    # a push, base is the commit main was at before it, so this is the push's own change.
    # Renames count as both the old and the new path.
    out = subprocess.run(
        ["git", "diff", "--name-only", "--no-renames", f"{base}...{head}"],
        check=True, capture_output=True, text=True, encoding="utf-8",
    ).stdout
    return out.splitlines()


def commit_exists(sha):
    return subprocess.run(
        ["git", "cat-file", "-e", f"{sha}^{{commit}}"], capture_output=True,
    ).returncode == 0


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
    if commits is None:
        docs_only, apps = False, list(APPS)
    else:
        paths = changed_paths(*commits)
        docs_only, apps = is_docs_only(paths), affected_apps(paths)
    lines = [f"docs-only={'true' if docs_only else 'false'}",
             f"apps={json.dumps(apps, separators=(',', ':'))}"]
    if app is not None:
        lines.append(f"run={'true' if app in apps else 'false'}")
    return lines


def watch_checks_needed(event_name, event):
    """Whether this GitHub event runs the watch checks. The push that merges a release isn't
    one: its PR already ran them."""
    if event_name == "workflow_dispatch":
        return str((event.get("inputs") or {}).get("watches", "")).lower() == "true"
    if event_name == "pull_request":
        return RELEASE_FILE in [_normal(path) for path in changed_paths(*event_range(event_name, event))]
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
    elif len(argv) == 3:
        paths = changed_paths(argv[1], argv[2])
    else:
        print(__doc__, file=sys.stderr)
        return 2
    if argv[0] == "docs-only":
        print("true" if is_docs_only(paths) else "false")
    else:
        print(json.dumps(affected_apps(paths), separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
