"""Repo hygiene and rule checks over the tracked files:  py tools/ci/repo_checks.py

- brand: the programme's brand names appear nowhere
- private files: signing keys, builds, watch data, logs and settings copied off the watch
- secrets: private key blocks and API tokens in any tracked file
- size: nothing over 512 KB
- line endings: no CRLF in the index; .cmd/.bat are checked out as CRLF, shell scripts and hooks as LF
- xml: manifests and resources parse, and every app's manifest targets the Vivoactive 5 (the
  widget's, the vivoactive 4)
- rules: the tiers in PointsConfig.mc match the reference CSV
- demo: the simulator's fake-session patch never lands in apps/field/source/
- readme hero: docs/images/readme-hero.png matches the approved screens (tools/screens/hero.py)
- readme images: every image README.md shows is a tracked file (a renamed screen breaks the gallery)
- readme watches: the README's Supported watches table matches the products in each app's manifest
- specs: each spec is named for its roadmap ID, and a named item's spec links its issue
- roadmap history: docs/ROADMAP.md is gone and docs/ROADMAP-HISTORY.md is unchanged (the board
  holds the roadmap, github-projects)
- settings preview: docs/phone-settings-preview.html matches the glance app's phone settings
- version: shared/source/Version.mc holds a valid version, a beta until the store (#046), and
  the README's Current release line says the same

Stdlib only. Exit code 0 means clean, 1 lists every problem.
"""

import csv
import fnmatch
import hashlib
import os
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools", "screens"))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import hero  # noqa: E402
import spec  # noqa: E402  (the roadmap ID rule, shared with the spec viewer)
import settings_preview  # noqa: E402  (the phone settings page, phone-settings-preview)
import version  # noqa: E402  (the version's format and rules, #046)

# The programme's brand names, which must appear in no tracked file, commit message or PR title.
# They're split so that this file doesn't contain them either.
BRAND_WORDS = ["Disc" + "overy", "Vita" + "lity"]
BRAND_RE = re.compile(r"\b(?:" + "|".join(BRAND_WORDS) + r")\b", re.IGNORECASE)

PRIVATE_PATTERNS = [
    "*.der", "*.pem", "*.p12", "*.pfx", "*.key",   # signing keys
    "*personal_api_key*", "token.json",            # the Personal API key and its cached token
    "*.prg", "*.iq", "*.prg.debug.xml",            # build output
    "*.fit", "*.set", "*.dat",                     # copied off the watch (matched case-insensitively)
    "pointtally*.txt", "tally*.txt",               # on-watch logs: the field's, the glance app's,
    "reconspike*.txt",                             # and the glance app's from when it was the spike
    "ciq_log.*",
    "bin/*", "gen/*", "*/gen/*",                   # build output, including the spike's generated
    "watch_data/*", ".claude/worktrees/*",         # copies of the shared rule files
]
SECRET_PATTERNS = [
    ("private key", re.compile("-----BEGIN [A-Z ]*" + "PRIVATE KEY-----")),
    ("GitHub token", re.compile(r"\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,})\b")),
    ("Anthropic API key", re.compile(r"\bsk-ant-[A-Za-z0-9_-]{20,}")),
    ("AWS access key", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
]
MAX_BYTES = 512 * 1024
# The rules table, shared by the field and the reconstruction spike (D-029).
CONFIG_REL = "shared/source/PointsConfig.mc"
CRLF_FILES = ("*.cmd", "*.bat")
LF_FILES = ("*.sh", ".githooks/*")
DEVICE = "vivoactive5"
# The widget is for watches without glances, so its manifest targets the vivoactive 4 instead
# (ROADMAP #052).
MANIFEST_DEVICE = {"apps/widget/manifest.xml": "vivoactive4", "apps/weekly-widget/manifest.xml": "vivoactive4"}
# Written by tools/sim.ps1 -Demo into a %TEMP% copy only: the field's and the glance app's.
DEMO_MARKERS = ("DEMO: fake live session", "DEMO: seeded week")


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True,
                          encoding="utf-8").stdout


def tracked_files():
    """Tracked files plus new ones that aren't gitignored, so a local run covers uncommitted work."""
    listed = git("ls-files", "-z", "--cached", "--others", "--exclude-standard").split("\0")
    return sorted({p for p in listed if p and os.path.isfile(os.path.join(ROOT, p))})


def read_text(path):
    """The file's text, or None for binaries."""
    with open(os.path.join(ROOT, path), "rb") as f:
        data = f.read()
    if b"\0" in data:
        return None
    return data.decode("utf-8", errors="replace")


def check_brand(files, texts):
    problems = []
    for path in files:
        if BRAND_RE.search(path):
            problems.append(f"{path}: the file name uses a brand name")
        for n, line in enumerate((texts[path] or "").splitlines(), start=1):
            if BRAND_RE.search(line):
                problems.append(f"{path}:{n}: uses a brand name; say \"the wellness rewards programme\"")
    return problems


def check_private(files):
    return [f"{p}: private or generated file is tracked; git rm --cached it and gitignore it"
            for p in files if any(fnmatch.fnmatch(p.lower(), pat) for pat in PRIVATE_PATTERNS)]


def check_secrets(files, texts):
    problems = []
    for path in files:
        for n, line in enumerate((texts[path] or "").splitlines(), start=1):
            for name, pattern in SECRET_PATTERNS:
                if pattern.search(line):
                    problems.append(f"{path}:{n}: looks like a {name}")
    return problems


def check_size(files):
    return [f"{p}: {os.path.getsize(os.path.join(ROOT, p)) // 1024} KB; keep files under {MAX_BYTES // 1024} KB"
            for p in files if os.path.getsize(os.path.join(ROOT, p)) > MAX_BYTES]


def check_line_endings():
    problems = []
    # Each line: "i/<index eol> w/<worktree eol> attr/<attributes>\t<path>"
    for line in git("ls-files", "--eol").splitlines():
        info, path = line.split("\t", 1)
        index_eol, _, *attrs = info.split()
        attrs = " ".join(attrs)
        if index_eol in ("i/crlf", "i/mixed"):
            problems.append(f"{path}: committed with CRLF line endings; run git add --renormalize {path}")
        if any(fnmatch.fnmatch(path, pat) for pat in CRLF_FILES) and "eol=crlf" not in attrs:
            problems.append(f"{path}: batch files need CRLF; add it to .gitattributes (text eol=crlf)")
        if any(fnmatch.fnmatch(path, pat) for pat in LF_FILES) and "eol=lf" not in attrs:
            problems.append(f"{path}: shell scripts break with CRLF; add it to .gitattributes (text eol=lf)")
    return problems


def check_xml(files):
    problems = []
    for path in files:
        if not path.endswith(".xml"):
            continue
        try:
            tree = ET.parse(os.path.join(ROOT, path))
        except ET.ParseError as e:
            problems.append(f"{path}: invalid XML ({e})")
            continue
        if path.endswith("/manifest.xml"):
            products = [el.get("id") for el in tree.iter() if el.tag.endswith("product")]
            device = MANIFEST_DEVICE.get(path, DEVICE)
            if device not in products:
                problems.append(f"{path}: {device} is missing from the products")
    return problems


def csv_tiers(path):
    with open(path, newline="", encoding="utf-8") as f:
        return {(int(r["min_hr_pct"]), int(r["min_minutes"]), int(r["points"]))
                for r in csv.DictReader(f) if r["category"] == "heart_rate"}


def config_tiers(text):
    return {tuple(int(x) for x in m) for m in re.findall(r"new Tier\((\d+),\s*(\d+),\s*(\d+)\)", text)}


def check_rules():
    config_path = os.path.join(ROOT, *CONFIG_REL.split("/"))
    with open(config_path, encoding="utf-8") as f:
        config = f.read()
    m = re.search(r'DEFAULT_SCHEMA_ID\s*=\s*"(\d{4})-(\d+-\d+)"', config)
    if not m:
        return [f"{CONFIG_REL}: DEFAULT_SCHEMA_ID isn't \"<year>-<ages>\""]
    csv_rel = f"reference/fitness_points_{m[1]}_{m[2]}.csv"
    if not os.path.isfile(os.path.join(ROOT, csv_rel)):
        return [f"{csv_rel}: missing; every schema needs its reference table"]
    if config.count("function ") > 2:  # getSchema + one schema; see the message below
        return [f"{CONFIG_REL}: more than one schema; teach tools/ci/repo_checks.py "
                "check_rules() which tiers belong to which CSV"]
    expected, actual = csv_tiers(os.path.join(ROOT, csv_rel)), config_tiers(config)
    problems = [f"PointsConfig.mc is missing Tier{t} from {csv_rel}" for t in sorted(expected - actual)]
    problems += [f"PointsConfig.mc has Tier{t}, which isn't in {csv_rel}" for t in sorted(actual - expected)]
    return problems


def check_demo(files, texts):
    return [f"{p}: contains the simulator demo patch; build the demo with Sim.cmd open -Demo, don't commit it"
            for p in files if p.startswith("apps/") and "/source/" in p
            and any(marker in (texts[p] or "") for marker in DEMO_MARKERS)]


# AppBase methods every process runs: the app, the glance and the background (docs/PLATFORM.md).
EVERY_PROCESS_RE = re.compile(r"\bfunction\s+(onStart|onStop)\s*\(")


def check_every_process(files, texts):
    """No typecheck escape on onStart / onStop: it hid a call into foreground-only code that
    crashed every glance and background start on 29 Oct (PR #81)."""
    problems = []
    for path in files:
        if not (path.startswith("apps/") and path.endswith(".mc")):
            continue
        lines = (texts[path] or "").splitlines()
        for n, line in enumerate(lines):
            match = EVERY_PROCESS_RE.search(line)
            if not match:
                continue
            # The annotations and doc comments just above the function.
            above = n - 1
            while above >= 0 and lines[above].strip().startswith(("(:", "//")):
                if "typecheck" in lines[above] and lines[above].strip().startswith("(:"):
                    problems.append(f"{path}:{above + 1}: {match.group(1)} runs in the glance and "
                                    "background too, so keep their type checks on")
                above -= 1
    return problems


README_IMAGE_RE = re.compile(r'<img src="([^"]+)"|!\[[^\]]*\]\(([^)\s]+)\)')


def check_readme_images(files, texts):
    tracked = set(files)
    links = [a or b for a, b in README_IMAGE_RE.findall(texts.get("README.md") or "")]
    return [f"README.md: shows {link}, which isn't a tracked file" for link in links
            if not link.startswith(("http://", "https://")) and link not in tracked]


# The README's Supported watches table: which column says each app runs on a watch.
README_WATCH_APPS = {"PointTally app": "apps/glance/manifest.xml",
                     "PointTally Widget": "apps/widget/manifest.xml",
                     "Workout data field": "apps/field/manifest.xml"}
README_WATCH_ID = "Model ID"


def readme_watches(text):
    """{manifest path: set of model IDs} from the README's Supported watches table."""
    section = text.split("## Supported watches", 1)[1] if "## Supported watches" in text else ""
    rows = [line for line in section.split("\n## ", 1)[0].splitlines() if line.startswith("|")]
    if len(rows) < 2:
        return None
    header = [cell.strip() for cell in rows[0].strip("|").split("|")]
    watches = {path: set() for path in README_WATCH_APPS.values()}
    for row in rows[2:]:
        cells = dict(zip(header, (cell.strip() for cell in row.strip("|").split("|"))))
        model = cells.get(README_WATCH_ID, "").strip("`")
        for column, path in README_WATCH_APPS.items():
            if cells.get(column) == "✓":
                watches[path].add(model)
    return watches


def check_readme_watches(texts):
    listed = readme_watches(texts.get("README.md") or "")
    if listed is None:
        return ["README.md: no Supported watches table"]
    problems = []
    for path, models in listed.items():
        tree = ET.parse(os.path.join(ROOT, path))
        built = {el.get("id") for el in tree.iter() if el.tag.endswith("product")}
        problems += [f"README.md: Supported watches lists {m}, which {path} doesn't build"
                     for m in sorted(models - built)]
        problems += [f"README.md: Supported watches is missing {m}, which {path} builds"
                     for m in sorted(built - models)]
    return problems


FEATURES = "docs/features/"
# The roadmap lives on the GitHub Project board (github-projects). The file it replaced is kept,
# frozen, for the history it holds: this is the SHA-256 of its text with LF line endings.
OLD_ROADMAP = "docs/ROADMAP.md"
ROADMAP_HISTORY = "docs/ROADMAP-HISTORY.md"
ROADMAP_HISTORY_SHA256 = "2b43589e8f7e4efb92609269166135974c64026036edc448c951d1aa2e93bfbb"
SPEC_ISSUE_RE = re.compile(r"^\*\*Issue:\*\* #\d+\b", re.MULTILINE)


def check_specs(files, texts):
    """Spec files (#053, github-projects): named for their item's ID, and a named item's spec
    links its issue. Legacy numbered specs predate the board and need no link."""
    problems = []
    for path in files:
        name = path.removeprefix(FEATURES)
        if not path.startswith(FEATURES) or "/" in name or not name.endswith(".md") \
                or name in ("000-TEMPLATE.md", "README.md"):
            continue
        item_id = spec.spec_id(name)
        if not item_id:
            problems.append(f"{path}: name a spec <id>.md after its roadmap ID")
        elif not item_id.isdigit() and not SPEC_ISSUE_RE.search(texts.get(path) or ""):
            problems.append(f"{path}: add an '**Issue:** #<n>' line for its issue on the board "
                            f"(py tools/roadmap.py show {item_id})")
    return problems


def history_sha256(text):
    return hashlib.sha256(text.replace("\r\n", "\n").encode("utf-8")).hexdigest()


def check_roadmap_history(files, texts):
    """The old roadmap file is frozen: the board holds the roadmap now."""
    problems = []
    if OLD_ROADMAP in files:
        problems.append(f"{OLD_ROADMAP}: the roadmap is on the board now; raise items with "
                        "py tools/roadmap.py (docs/MAINTAINING.md, Roadmap)")
    if ROADMAP_HISTORY not in files:
        problems.append(f"{ROADMAP_HISTORY}: missing; it keeps the roadmap's history")
    elif history_sha256(texts.get(ROADMAP_HISTORY) or "") != ROADMAP_HISTORY_SHA256:
        problems.append(f"{ROADMAP_HISTORY}: frozen, but it has changed; change the item on the "
                        "board instead (py tools/roadmap.py)")
    return problems


def check_version(texts):
    try:
        current = version.read()
    except (OSError, ValueError) as e:
        return [str(e)]
    problems = [f"{os.path.relpath(version.VERSION_MC, ROOT)}: {p}"
                for p in version.problems(current)]
    shown = version.readme_version(texts.get("README.md") or "")
    if shown is None:
        problems.append(f"README.md: no 'Current release: `{current}`' line")
    elif shown != current:
        problems.append(f"README.md: Current release says {shown}, but the version is {current}")
    return problems


def check_hero():
    problem = hero.stale()
    return [problem] if problem else []


def check_settings_preview():
    problem = settings_preview.stale()
    return [problem] if problem else []


def main():
    files = tracked_files()
    texts = {p: read_text(p) for p in files}
    checks = {
        "brand": check_brand(files, texts),
        "private files": check_private(files),
        "secrets": check_secrets(files, texts),
        "size": check_size(files),
        "line endings": check_line_endings(),
        "xml": check_xml(files),
        "rules": check_rules(),
        "demo": check_demo(files, texts),
        "every-process code": check_every_process(files, texts),
        "readme hero": check_hero(),
        "readme images": check_readme_images(files, texts),
        "readme watches": check_readme_watches(texts),
        "specs": check_specs(files, texts),
        "roadmap history": check_roadmap_history(files, texts),
        "settings preview": check_settings_preview(),
        "version": check_version(texts),
    }
    failed = 0
    for name, problems in checks.items():
        print(f"{'FAIL' if problems else 'ok  '} {name}")
        for p in problems:
            print(f"     {p}")
        failed += bool(problems)
    print(f"{len(files)} tracked files, {failed} check(s) failed.")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
