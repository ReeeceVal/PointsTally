"""Which CI jobs a change needs. CONTRIBUTING.md (Checks) explains the docs fast path.

    py tools/ci/changes.py docs-only <base> <head>    # prints "true" or "false"
    py tools/ci/changes.py docs-only --paths a.md b   # the same, for a list of paths

A change is docs-only when every changed path is Markdown or under docs/. CI then skips the
simulator and PowerShell jobs; the repo checks (brand names, private files) always run.
Anything else, including a path this list doesn't know, runs everything.

Stdlib only, like the other CI scripts.
"""

import subprocess
import sys

DOCS_DIRS = ("docs/",)
DOCS_SUFFIXES = (".md",)


def is_docs_path(path):
    path = path.replace("\\", "/")
    return path.startswith(DOCS_DIRS) or path.lower().endswith(DOCS_SUFFIXES)


def is_docs_only(paths):
    """True when there is at least one path and every one is documentation."""
    paths = [p for p in paths if p.strip()]
    return bool(paths) and all(is_docs_path(p) for p in paths)


def changed_paths(base, head):
    # Three dots: what the PR changes since it left base, not what base gained meanwhile.
    # Renames count as both the old and the new path.
    out = subprocess.run(
        ["git", "diff", "--name-only", "--no-renames", f"{base}...{head}"],
        check=True, capture_output=True, text=True, encoding="utf-8",
    ).stdout
    return out.splitlines()


def main(argv):
    if not argv or argv[0] != "docs-only" or len(argv) < 2:
        print(__doc__, file=sys.stderr)
        return 2
    if argv[1] == "--paths":
        paths = argv[2:]
    elif len(argv) == 3:
        paths = changed_paths(argv[1], argv[2])
    else:
        print(__doc__, file=sys.stderr)
        return 2
    print("true" if is_docs_only(paths) else "false")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
