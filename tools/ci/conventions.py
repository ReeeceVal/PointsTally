"""Commit message, PR title and branch name rules. CONTRIBUTING.md explains them.

    py tools/ci/conventions.py commit-msg <file>        # the commit-msg hook
    py tools/ci/conventions.py pr-title "<title>"       # CI, on every PR title edit
    py tools/ci/conventions.py branch <name>            # CI and the pre-push hook
    py tools/ci/conventions.py commits <rev-list args>  # every non-merge commit, e.g. main..HEAD
    py tools/ci/conventions.py remote-branch <local>    # what to push a worktree branch as

"commits --warn-only" reports but passes: CI uses it for a PR's own commits, because only the
PR title reaches main (squash merge).

"commits --merged" checks commits already on main: the header and brand names only. A body's
layout can't be fixed once merged, so it isn't a gate there (squash merges leave the body blank,
see tools/setup_github.ps1), and a red main with nothing to fix helps no one (ROADMAP #045).

Stdlib only, so the same file runs in Git hooks, PowerShell and GitHub Actions.
Exit code 0 means OK, 1 means a rule was broken (the reasons go to stderr).
"""

import os
import re
import subprocess
import sys

from repo_checks import BRAND_RE

TYPES = {
    "feat": "a user-visible feature on the watch",
    "fix": "a bug fix",
    "perf": "faster, or less memory, with no behaviour change",
    "refactor": "a code change that neither fixes nor adds anything",
    "test": "tests only",
    "docs": "documentation only",
    "build": "manifest, jungle, SDK or build scripts",
    "ci": "GitHub Actions, Git hooks, repo checks",
    "chore": "anything else that doesn't touch what ships",
    "revert": "reverts an earlier commit",
}

# Optional. When a scope is given it must be one of these.
SCOPES = {
    "rules": "PointsConfig and reference/ (the annual rule change)",
    "classifier": "Classifier: tiers, best session per day, preview",
    "field": "PointTallyField: timer callbacks, compute(), session commit",
    "display": "FieldDisplay: layout, fonts, colours",
    "log": "SessionLog, Storage and the SESSION/EVENT log lines",
    "maxhr": "MaxHr: age, birth date, override",
    "settings": "resources/settings and on-watch settings",
    "manifest": "manifest.xml, permissions, products",
    "sim": "Sim.cmd / tools/sim.ps1",
    "deploy": "Deploy-Watch.cmd / tools/deploy_watch.ps1",
    "watch-check": "Check-Watch.cmd, pull_watch, check_sessions, fit_session",
    "glance": "apps/glance: the device app and its glance (D-032)",
    "widget": "apps/widget: PointTally Widget for watches without glances (ROADMAP #052)",
    "weekly": "apps/weekly: Weekly Points, the app fed by the Personal API alone (weekly-app), and apps/weekly-widget",
    "api": "apps/api: PointTally API, the Personal API build (api-watch-spike)",
    "shared": "shared/: the rule code and tests both apps compile",
    "spike": "retired with spikes/ (ROADMAP #027); still accepted so old commits pass",
    "hooks": ".githooks and tools/ci",
    "deps": "dependency bumps (Dependabot)",
    "release": "version bumps and store releases",
}

BRAND_PROBLEM = 'uses a brand name; say "the wellness rewards programme" (AGENTS.md)'
BRANCH_SLUG = r"[a-z0-9]+(?:-[a-z0-9]+)*"
MAX_HEADER = 72
MAX_BODY_LINE = 100
MAX_BRANCH = 60

HEADER_RE = re.compile(
    r"^(?P<type>[a-z]+)(?:\((?P<scope>[^()\s]+)\))?(?P<breaking>!)?: (?P<subject>.+)$"
)
# GitHub appends " (#12)" to a squash-merged PR's title.
PR_NUMBER_RE = re.compile(r" \(#\d+\)$")
BRANCH_RE = re.compile(rf"^(?P<type>{'|'.join(TYPES)})/(?P<slug>{BRANCH_SLUG})$")
# Branches other tools create.
# Release.cmd's branches are release/v<version>, a beta included (release/v1.0.0-b2, #046).
# Claude's project threads work on br/project-thread-<id>, a name the thread can't choose.
OTHER_BRANCH_RE = re.compile(r"^(?:dependabot/\S+|br/project-thread-[a-z0-9]+|release/v\d+\.\d+\.\d+(?:-b\d+)?)$")
# Claude Code's EnterWorktree names its branch "worktree-<name>", and turns "/" into "+".
WORKTREE_BRANCH_RE = re.compile(rf"^worktree-(?P<type>{'|'.join(TYPES)})[-+](?P<slug>{BRANCH_SLUG})$")
# Messages Git writes itself. Squash merging removes them before they reach main.
GIT_GENERATED_RE = re.compile(r'^(?:Merge (?:branch|pull request|remote-tracking branch) |Revert "|fixup! |squash! |amend! )')
# The first word must be imperative ("add", not "added" or "adds").
NOT_IMPERATIVE = re.compile(
    r"^(?:added|adds|adding|fixed|fixes|fixing|updated|updates|updating|changed|changes|changing|"
    r"removed|removes|removing|moved|moves|renamed|renames|improved|improves|refactored|"
    r"refactors|created|creates|deleted|deletes|made|makes|bumped|bumps)\b",
    re.IGNORECASE,
)


def check_header(header, allow_pr_number=True):
    """Returns the problems with a commit header or PR title (an empty list means OK)."""
    if allow_pr_number:
        header = PR_NUMBER_RE.sub("", header)
    m = HEADER_RE.match(header)
    if not m:
        return [f'"{header}" isn\'t "<type>(<scope>): <subject>", e.g. "fix(field): commit the session on reset"']
    problems = []
    if m["type"] not in TYPES:
        problems.append(f'unknown type "{m["type"]}". Use one of: {", ".join(TYPES)}')
    if m["scope"] is not None and m["scope"] not in SCOPES:
        problems.append(f'unknown scope "{m["scope"]}". Use one of: {", ".join(SCOPES)}, or leave it out')
    subject = m["subject"]
    if subject != subject.strip():
        problems.append("the subject has leading or trailing spaces")
    if re.match(r"^[A-Z][a-z]", subject):
        problems.append(f'start the subject in lower case ("{subject[0].lower()}{subject[1:]}"); acronyms like FIT are fine')
    if NOT_IMPERATIVE.match(subject):
        problems.append(f'use the imperative: "add ...", not "{subject.split()[0]} ..."')
    if subject.endswith("."):
        problems.append("drop the full stop at the end of the subject")
    if len(header) > MAX_HEADER:
        problems.append(f"the header is {len(header)} characters; keep it to {MAX_HEADER}")
    if BRAND_RE.search(header):
        problems.append(BRAND_PROBLEM)
    return problems


def check_message(message, merged=False):
    """Checks a whole commit message: header, blank line, body line lengths. merged=True (a
    commit already on main) keeps the header and brand checks and skips the body's layout."""
    lines = [line for line in message.splitlines() if not line.startswith("#")]
    while lines and not lines[-1].strip():
        lines.pop()
    if not lines or not lines[0].strip():
        return ["the commit message is empty"]
    if GIT_GENERATED_RE.match(lines[0]):
        return []
    # Only a merged commit has GitHub's " (#NN)". Before that, every character counts, as in the
    # PR title check: a subject ending "(#045)" passed here at 74 characters (ROADMAP #045).
    problems = check_header(lines[0], allow_pr_number=merged)
    if len(lines) > 1 and lines[1].strip() and not merged:
        problems.append("leave a blank line between the header and the body")
    for n, line in enumerate(lines[2:], start=3):
        if len(line) > MAX_BODY_LINE and "://" not in line and not merged:
            problems.append(f"body line {n} is {len(line)} characters; wrap at {MAX_BODY_LINE}")
        if BRAND_RE.search(line):
            problems.append(f"body line {n}: {BRAND_PROBLEM}")
    return problems


def check_branch(name):
    name = name.removeprefix("refs/heads/")
    if name == "main" or OTHER_BRANCH_RE.match(name):
        return []
    problems = []
    if not BRANCH_RE.match(name):
        suggestion = remote_branch_for(name)
        hint = f' Push it as "{suggestion}".' if suggestion != name else ""
        problems.append(f'"{name}" isn\'t "<type>/<kebab-case-slug>", e.g. "feat/on-watch-settings".{hint}')
    if len(name) > MAX_BRANCH:
        problems.append(f"the branch name is {len(name)} characters; keep it to {MAX_BRANCH}")
    return problems


def remote_branch_for(local):
    """Maps a Claude Code worktree branch (worktree-feat-x or worktree-feat+x) to feat/x."""
    m = WORKTREE_BRANCH_RE.match(local)
    return f"{m['type']}/{m['slug']}" if m else local


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True, encoding="utf-8").stdout


def check_range(rev_args, merged=False):
    """Checks every non-merge commit git rev-list selects (e.g. ["main..HEAD"]).
    Returns [(sha, subject, problems)]."""
    shas = git("rev-list", "--no-merges", "--reverse", *rev_args).split()
    failures = []
    for sha in shas:
        message = git("log", "-1", "--format=%B", sha)
        problems = check_message(message, merged)
        if problems:
            failures.append((sha[:7], message.splitlines()[0], problems))
    return failures


def report(what, problems):
    if not problems:
        return 0
    print(f"{what}:", file=sys.stderr)
    for p in problems:
        print(f"  - {p}", file=sys.stderr)
    print("  See CONTRIBUTING.md (Commit messages / Branches).", file=sys.stderr)
    return 1


def main(argv):
    if len(argv) < 2 or argv[0] not in {"commit-msg", "pr-title", "branch", "commits", "remote-branch"}:
        print(__doc__, file=sys.stderr)
        return 2
    command, arg = argv[0], argv[1]
    if command == "commit-msg":
        with open(arg, encoding="utf-8") as f:
            return report("Commit message rejected", check_message(f.read()))
    if command == "pr-title":
        # GitHub adds " (#NN)" only when it merges, so a PR title never has it yet. Count every
        # character: a title that ends in a roadmap number, like "(#038)", would otherwise lose
        # that number from the count, and the commit on main would be too long.
        problems = check_header(arg, allow_pr_number=False)
        return report("PR title rejected (it becomes the squash commit on main)", problems)
    if command == "branch":
        return report("Branch name rejected", check_branch(arg))
    if command == "remote-branch":
        print(remote_branch_for(arg))
        return 0
    warn_only = "--warn-only" in argv
    merged = "--merged" in argv
    failures = check_range([a for a in argv[1:] if a not in {"--warn-only", "--merged"}], merged)
    for sha, subject, problems in failures:
        if warn_only and "GITHUB_ACTIONS" in os.environ:
            print(f"::warning title=Commit {sha} breaks the message convention::{subject}: {'; '.join(problems)}")
        else:
            report(f"Commit {sha} ({subject})", problems)
    if failures and warn_only:
        print(f"{len(failures)} commit(s) break the convention. Only the PR title reaches main (squash merge).")
        return 0
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
