"""Which CI jobs a change needs. CONTRIBUTING.md (Checks) explains the fast paths.

    py tools/ci/changes.py docs-only <base> <head>    # prints "true" or "false"
    py tools/ci/changes.py docs-only --paths a.md b   # the same, for a list of paths
    py tools/ci/changes.py affected <base> <head>     # prints the apps to test, as JSON
    py tools/ci/changes.py affected --paths a b       # the same, for a list of paths

A change is docs-only when every changed path is Markdown or under docs/. CI then skips the
simulator and PowerShell jobs; the repo checks (brand names, private files) always run.

"affected" names the apps whose simulator job a change needs (ROADMAP #041): ["field"],
["glance"], both, or [] for a docs-only change. A path under one app's folder runs that app;
shared/, tools/ci/, the workflow and any path this list doesn't know run both.

Stdlib only, like the other CI scripts.
"""

import json
import subprocess
import sys

DOCS_DIRS = ("docs/",)
DOCS_SUFFIXES = (".md",)
APPS = ("field", "glance")
# Paths that only one app builds. Everything else (shared/, tools/ci/, the workflow, a new
# folder) is assumed to reach both.
APP_PATHS = {
    "field": ("apps/field/",),
    "glance": ("apps/glance/", "tools/glance_demo/", "tools/gen_shared.py"),
}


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
    for app, prefixes in APP_PATHS.items():
        if path.startswith(prefixes):
            return {app}
    return set(APPS)


def affected_apps(paths):
    """The apps a change needs tested, in a fixed order. No paths at all runs both, like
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


def main(argv):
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
