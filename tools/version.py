"""The apps' version (ROADMAP #046): read it, check it, and work out the next one.

    py tools/version.py                  # print the version, from shared/source/Version.mc
    py tools/version.py next --beta      # the next beta: 1.0.0-b2 -> 1.0.0-b3
    py tools/version.py next --beta --minor   # from a plain 1.0.0: 1.1.0-b1
    py tools/version.py next --final     # 1.0.0-b3 -> 1.0.0
    py tools/version.py set 1.0.0-b2     # write it (Release.cmd does this on its branch)
    py tools/version.py check            # exit 1 if it breaks the rules below

The only copy of the number is shared/source/Version.mc, which all three apps compile. It is
MAJOR.MINOR.PATCH with an optional -bN for a beta (1.0.0-b3). Every release before the store
(#021) is a beta of 1.0.0, so a plain version is refused until the roadmap's 021 row is done.

Stdlib only, like the other tools.
"""

import argparse
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VERSION_MC = os.path.join(REPO_ROOT, "shared", "source", "Version.mc")
ROADMAP = os.path.join(REPO_ROOT, "docs", "ROADMAP.md")

VERSION_RE = re.compile(r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-b([1-9]\d*))?")
CONST_RE = re.compile(r'(const\s+VERSION\s*=\s*")([^"]*)(")')
# The README's line under the badges, kept equal to Version.mc by the repo checks.
# Spaces and a CR only at the end: \s would eat the newline and the blank line after it.
README_RE = re.compile(r"^Current release: `?([^`\s]+)`?([ \t\r]*)$", re.MULTILINE)
STORE_ROW_RE = re.compile(r"^\|\s*021\s*\|\s*(\w+)\s*\|", re.MULTILINE)


def parse(text):
    """(major, minor, patch, beta) with beta None for a plain version, or None if malformed."""
    m = VERSION_RE.fullmatch(text or "")
    if not m:
        return None
    major, minor, patch, beta = m.groups()
    return int(major), int(minor), int(patch), int(beta) if beta else None


def text(parts):
    major, minor, patch, beta = parts
    return f"{major}.{minor}.{patch}" + (f"-b{beta}" if beta else "")


def sort_key(version):
    """For ordering: 1.0.0-b9 < 1.0.0-b10 < 1.0.0 (the beta number compares as a number)."""
    major, minor, patch, beta = parse(version)
    return major, minor, patch, beta is None, beta or 0


def read(path=VERSION_MC):
    with open(path, encoding="utf-8") as f:
        m = CONST_RE.search(f.read())
    if not m:
        raise ValueError(f"{path}: no VERSION constant")
    return m.group(2)


def write(version, path=VERSION_MC):
    with open(path, encoding="utf-8", newline="") as f:
        source = f.read()
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(CONST_RE.sub(lambda m: m.group(1) + version + m.group(3), source, count=1))


def store_released(roadmap_text):
    """Whether the store release (#021) is done, by its roadmap row's status."""
    m = STORE_ROW_RE.search(roadmap_text or "")
    return bool(m) and m.group(1) == "done"


def problems(version, roadmap_text):
    """What's wrong with the version as Version.mc holds it: [] when it's fine."""
    parts = parse(version)
    if parts is None:
        return [f"version {version!r} isn't MAJOR.MINOR.PATCH with an optional -bN (1.0.0-b3)"]
    if parts[3] is None and not store_released(roadmap_text):
        return [f"version {version} is a plain release, but every release before the store "
                f"(021) is a beta: 1.0.0-bN"]
    return []


def next_version(current, beta=False, part=None, final=False):
    """The version a release after `current` gets. `part` is "major", "minor" or "patch"."""
    major, minor, patch, number = parse(current)
    if final:
        if number is None:
            raise ValueError(f"{current} is already a plain release")
        return text((major, minor, patch, None))
    if not beta:
        raise ValueError("a release is a beta (--beta) or the final release of one (--final)")
    if part is None:
        if number is None:
            raise ValueError(f"{current} is a plain release: say which part its betas raise "
                             f"(--patch, --minor or --major)")
        return text((major, minor, patch, number + 1))
    if number is not None:
        raise ValueError(f"{current} is still a beta: finish it (--final) or release another "
                         f"beta of it (--beta alone)")
    bumped = {"major": (major + 1, 0, 0), "minor": (major, minor + 1, 0),
              "patch": (major, minor, patch + 1)}[part]
    return text(bumped + (1,))


def readme_version(readme_text):
    m = README_RE.search(readme_text or "")
    return m.group(1) if m else None


def set_readme(readme_text, version):
    """Rewrites the line with the version in backticks; its ending and the lines around it stay."""
    return README_RE.sub(lambda m: f"Current release: `{version}`" + m.group(2), readme_text,
                         count=1)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="command")
    nxt = sub.add_parser("next", help="print the version the next release gets")
    nxt.add_argument("--beta", action="store_true")
    nxt.add_argument("--final", action="store_true")
    group = nxt.add_mutually_exclusive_group()
    for part in ("major", "minor", "patch"):
        group.add_argument(f"--{part}", dest="part", action="store_const", const=part)
    put = sub.add_parser("set", help="write a version to Version.mc and the README")
    put.add_argument("version")
    sub.add_parser("check", help="exit 1 if Version.mc's version breaks the rules")
    args = ap.parse_args(argv)

    if args.command == "check":
        with open(ROADMAP, encoding="utf-8") as f:
            found = problems(read(), f.read())
        for p in found:
            print(p, file=sys.stderr)
        return 1 if found else 0
    if args.command == "next":
        try:
            print(next_version(read(), args.beta, args.part, args.final))
        except ValueError as e:
            print(e, file=sys.stderr)
            return 1
        return 0
    if args.command == "set":
        if parse(args.version) is None:
            print(f"{args.version!r} isn't a version (1.0.0-b3)", file=sys.stderr)
            return 1
        readme = os.path.join(REPO_ROOT, "README.md")
        with open(readme, encoding="utf-8", newline="") as f:
            body = f.read()
        if readme_version(body) is None:
            print("README.md has no 'Current release: `X`' line to update", file=sys.stderr)
            return 1
        write(args.version)
        with open(readme, "w", encoding="utf-8", newline="") as f:
            f.write(set_readme(body, args.version))
        print(args.version)
        return 0
    print(read())
    return 0


if __name__ == "__main__":
    sys.exit(main())
