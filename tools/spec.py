"""Spec viewer (ROADMAP #050): show a feature spec as a read-only page in the browser.

    py tools/spec.py                 # this worktree's spec, else pick from the open ones
    py tools/spec.py 048             # one spec by its ID: a legacy number or a name (#053)
    py tools/spec.py install-cutoff  #   such as this one
    py tools/spec.py 048 --no-open   # write the page and print its path (agents, tests)
    py tools/spec.py --list          # the open specs across every worktree

Spec.cmd in the repo root is the double-click wrapper.

It reads docs/features/<id>.md and the older NNN-*.md in every checkout of the repo (git worktree list), so a spec
being built in a worktree is found from the main folder too. A spec in the new shape
(000-TEMPLATE.md) shows its summary as cards and folds "For the builder" away; an older spec is
shown whole. The page is written to <temp>/pointtally-specs/<id>.html and loads nothing from the
network. Summary lines that break the template's rules are listed on the page and printed here.

Stdlib only, like the other tools.
"""

import argparse
import html
import os
import re
import subprocess
import sys
import tempfile
import webbrowser
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FEATURES = os.path.join("docs", "features")
BUILDER = "for the builder"
STAGES = ("Idea", "Draft", "Agreed", "Building", "Shipped")
# Status word -> index in STAGES. Only older specs have a Status line: "built", "in progress" and
# "closed" are what the oldest say.
STAGE_OF = {"draft": 1, "agreed": 2, "building": 3, "built": 3, "in progress": 3, "shipped": 4, "closed": 4}
# A spec with an Issue line takes its item's Status from the board instead (lighter-process).
BOARD_STAGES = ("Idea", "Planned", "Next", "Now", "Done")
BOARD_STAGE_OF = {"idea": 0, "planned": 1, "next": 2, "now": 3, "done": 4}
OPEN = ("draft", "agreed", "building", "built", "in progress", "idea", "planned", "next", "now", "")
WIDE = ("your call", "done when")
MAX_WORDS = 14
MAX_SUMMARY_LINES = 35
# Roadmap IDs (#053): items up to LAST_NUMBER keep their numbers; every later one is a name of
# two to four lowercase words, never changed once given.
LAST_NUMBER = 53
NAME_ID = r"[a-z][a-z0-9]*(?:-[a-z0-9]+){1,3}"
MAX_NAME_ID = 24
SPEC_FILE_RE = re.compile(rf"(\d{{3}})-.+\.md|({NAME_ID})\.md")


def id_problem(item_id):
    """Why a roadmap ID breaks the rule, or None. Numbers above LAST_NUMBER are never issued."""
    if re.fullmatch(r"\d{3}", item_id):
        return None if int(item_id) <= LAST_NUMBER else f"new items get a name, not a number ({item_id})"
    if not re.fullmatch(NAME_ID, item_id):
        return f"{item_id} isn't two to four lowercase words joined by hyphens"
    if len(item_id) > MAX_NAME_ID:
        return f"{item_id} is {len(item_id)} characters; keep a name to {MAX_NAME_ID}"
    return None


def spec_id(file_name):
    """The roadmap ID a spec file is named for, or None for anything else (the template, README)."""
    match = SPEC_FILE_RE.fullmatch(file_name)
    if not match or file_name.startswith("000"):
        return None
    return match.group(1) or match.group(2)


@dataclass
class Checkout:
    path: str
    branch: str  # "" when detached
    main: bool


@dataclass
class Spec:
    id: str  # a legacy number such as "048", or a name such as "install-cutoff"
    title: str
    status: str  # the first word of the Status line, lower case; else the board's, once looked up
    issue: int  # the **Issue:** line's number, 0 for a legacy spec
    branches: list
    path: str
    checkout: Checkout
    mtime: float
    text: str


# ---------------------------------------------------------------- finding specs

def find_checkouts(root=ROOT):
    """Every checkout of the repo, the main one first, from `git worktree list --porcelain`."""
    try:
        out = subprocess.run(["git", "worktree", "list", "--porcelain"], cwd=root, check=True,
                             capture_output=True, text=True, encoding="utf-8").stdout
    except (OSError, subprocess.CalledProcessError):
        return [Checkout(root, current_branch(root), True)]
    return parse_worktrees(out)


def parse_worktrees(porcelain):
    checkouts = []
    path, branch = None, ""
    for line in porcelain.splitlines() + [""]:
        if line.startswith("worktree "):
            path, branch = line[len("worktree "):], ""
        elif line.startswith("branch "):
            branch = line[len("branch "):].removeprefix("refs/heads/")
        elif not line.strip() and path:
            if os.path.isdir(path):
                checkouts.append(Checkout(os.path.normpath(path), branch, not checkouts))
            path = None
    return checkouts


def current_branch(cwd):
    try:
        return subprocess.run(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=cwd, check=True,
                              capture_output=True, text=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return ""


def parse_spec(path, checkout):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    name = os.path.basename(path)
    title_match = re.search(rf"^# +(?:(?:\d{{3}}|{NAME_ID})\s*[—–-]\s*)?(.+)$", text, re.M)
    status_match = re.search(r"^\*\*Status:\*\*\s*(in progress|[A-Za-z]+)", text, re.M | re.I)
    branch_match = re.search(r"\*\*Branch:\*\*(.*)$", text, re.M)
    issue_match = re.search(r"^\*\*Issue:\*\*\s*#(\d+)", text, re.M)
    item_id = spec_id(name) or name[:-3]
    return Spec(
        id=item_id,
        title=title_match.group(1).strip() if title_match else name[:-3].removeprefix(item_id + "-"),
        status=status_match.group(1).lower() if status_match else "",
        issue=int(issue_match.group(1)) if issue_match else 0,
        branches=re.findall(r"`([^`]+)`", branch_match.group(1)) if branch_match else [],
        path=path,
        checkout=checkout,
        mtime=os.path.getmtime(path),
        text=text,
    )


def load_specs(checkouts):
    specs = []
    for checkout in checkouts:
        folder = os.path.join(checkout.path, FEATURES)
        if not os.path.isdir(folder):
            continue
        for name in sorted(os.listdir(folder)):
            if spec_id(name):
                specs.append(parse_spec(os.path.join(folder, name), checkout))
    return specs


def normal_branch(branch):
    """worktree-feat-x, feat/x and feat-x all become feat-x."""
    branch = branch.removeprefix("refs/heads/").removeprefix("worktree-")
    return branch.replace("/", "-").lower()


def builds(spec):
    """True when this copy's checkout builds the spec: its branch, or a worktree folder named
    after the branch (an agent's worktree may have been renamed, as feat-friends-kit was)."""
    if spec.checkout.main:
        names = [spec.checkout.branch]
    else:
        names = [spec.checkout.branch, os.path.basename(spec.checkout.path)]
    wanted = {normal_branch(b) for b in spec.branches}
    return any(name and normal_branch(name) in wanted for name in names)


def spec_for_branch(specs, checkout):
    """The spec this checkout's branch is building, from that checkout's own copy."""
    return next((s for s in specs if s.checkout.path == checkout.path and builds(s)), None)


def best_copy(copies):
    """The copy worth reading: the worktree building it holds the live one, then the main
    folder's. File times only break ties, since a new worktree's files are all brand new."""
    return max(copies, key=lambda s: (builds(s), s.checkout.main, s.mtime))


def best_copies(specs):
    ids = sorted({s.id for s in specs})
    return [best_copy([s for s in specs if s.id == i]) for i in ids]


def apply_board(specs, statuses):
    """Give each spec with an Issue line its item's Status from the board ({issue: status}),
    which wins over any Status line it still has: the board is the only place state lives."""
    for spec in specs:
        if spec.issue and spec.issue in statuses:
            spec.status = (statuses[spec.issue] or "").lower()


def board_statuses():
    """{issue number: board Status}, or {} when the board can't be reached (no gh, offline)."""
    try:
        import roadmap
        return {n: f["status"] for n, f in roadmap.Board().items().items() if f.get("status")}
    except Exception:  # the viewer still works without the board; the track is just left out
        return {}


def open_specs(specs):
    return [s for s in best_copies(specs) if s.status in OPEN]


def pick_copy(specs, item_id, here):
    """A spec by ID ("48", "048" or a name): this checkout's copy when it has one, else the best."""
    item_id = item_id.strip().lower()
    item_id = item_id.zfill(3) if item_id.isdigit() else item_id
    copies = [s for s in specs if s.id == item_id]
    for spec in copies:
        if here and spec.checkout.path == here.path:
            return spec
    return best_copy(copies) if copies else None


def checkout_for(cwd, checkouts):
    cwd = os.path.normcase(os.path.abspath(cwd))
    matches = [c for c in checkouts
               if cwd == os.path.normcase(c.path) or cwd.startswith(os.path.normcase(c.path) + os.sep)]
    return max(matches, key=lambda c: len(c.path)) if matches else None


def where(checkout):
    if checkout.main:
        return "main folder"
    return f"worktree {os.path.basename(checkout.path)}"


# ---------------------------------------------------------------- reading the shape

def strip_comments(text):
    return re.sub(r"<!--.*?-->", "", text, flags=re.S)


def split_sections(text):
    """(preamble, [(heading, body)]) at the level-2 headings."""
    parts = re.split(r"^## +(.+?)\s*$", text, flags=re.M)
    return parts[0], [(parts[i].strip(), parts[i + 1]) for i in range(1, len(parts), 2)]


def split_shape(text):
    """(summary sections, builder markdown), or None for a spec in the old shape."""
    text = strip_comments(text)
    match = re.search(r"^## +For the builder\s*$", text, re.M | re.I)
    if not match:
        return None
    _, sections = split_sections(text[:match.start()])
    builder = text[match.end():]
    return sections, builder


def your_calls(body):
    """[(question, answer, decided)] from the numbered items under Your call."""
    items = []
    for item in re.split(r"^\s*\d+\.\s+", body, flags=re.M)[1:]:
        item = " ".join(item.split())
        match = re.search(r"\*\*(Default|Decided[^*]*?):\*\*\s*", item)
        if match:
            question, answer = item[:match.start()].strip(), item[match.end():].strip()
            items.append((question, answer, match.group(1).startswith("Decided"), match.group(1)))
        else:
            items.append((item.strip(), "", False, ""))
    return items


def open_calls(text):
    shape = split_shape(text)
    if not shape:
        return 0
    body = next((b for h, b in shape[0] if h.lower() == "your call"), "")
    return sum(1 for _, _, decided, _ in your_calls(body) if not decided)


PATH_RE = re.compile(r"\b[\w.-]+/[\w.-]+\.\w+|\b[\w-]+/[\w-]+/|\b[\w-]+\.(?:mc|py|md|ps1|cmd|xml|json|jungle|prg)\b")


def summary_warnings(text):
    """Lines in the summary that break the template's rules, as readable strings."""
    shape = split_shape(text)
    if not shape:
        return []
    warnings, lines = [], 0
    for heading, body in shape[0]:
        bullets = []
        for line in body.splitlines():
            if not line.strip() or line.strip() == "---":
                continue
            lines += 1
            if re.match(r"\s*(?:[-*]|\d+\.)\s+", line):
                bullets.append(line.strip())
            elif line.startswith((" ", "\t")) and bullets:
                bullets[-1] += " " + line.strip()
            else:
                warnings.append(f"{heading}: not a bullet: {line.strip()[:60]}")
        for bullet in bullets:
            short = bullet[:60]
            words = re.sub(r"\*\*(?:Default|Decided[^*]*?):\*\*", "", bullet).split()
            if len(words) - 1 > MAX_WORDS:
                warnings.append(f"{heading}: {len(words) - 1} words: {short}")
            if "`" in bullet:
                warnings.append(f"{heading}: code: {short}")
            if re.search(r"\bD-\d{3}\b|#\d{3}\b|\bprinciple \d", bullet):
                warnings.append(f"{heading}: rule or item number: {short}")
            if PATH_RE.search(bullet.replace("`", "")):
                warnings.append(f"{heading}: file name: {short}")
    if lines > MAX_SUMMARY_LINES:
        warnings.append(f"the summary is {lines} lines; aim for one screen ({MAX_SUMMARY_LINES})")
    return warnings


def criteria_count(markdown):
    done = len(re.findall(r"^\s*[-*]\s+\[[xX]\]", markdown, re.M))
    total = done + len(re.findall(r"^\s*[-*]\s+\[ \]", markdown, re.M))
    return done, total


# ---------------------------------------------------------------- Markdown subset

def inline(text, base=None):
    """Escape, then code spans, links, bold and italic."""
    codes = []

    def keep_code(match):
        codes.append(f"<code>{html.escape(match.group(1))}</code>")
        return f"\0{len(codes) - 1}\0"

    text = re.sub(r"`([^`]+)`", keep_code, text)
    text = html.escape(text, quote=False)

    def link(match):
        label, url = match.group(1), match.group(2)
        return f'<a href="{html.escape(link_target(url, base))}">{label}</a>'

    text = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", link, text)
    text = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", text)
    text = re.sub(r"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])", r"<i>\1</i>", text)
    return re.sub(r"\0(\d+)\0", lambda m: codes[int(m.group(1))], text)


def link_target(url, base):
    if re.match(r"[a-z]+:|#", url) or not base:
        return url
    target, _, anchor = url.partition("#")
    try:
        path = Path(base, target).resolve()
        return path.as_uri() + (f"#{anchor}" if anchor else "") if path.exists() else url
    except (OSError, ValueError):
        return url


LIST_RE = re.compile(r"^(\s*)([-*]|\d+\.)\s+(.*)$")


def checkbox(text):
    match = re.match(r"\[([ xX])\]\s+(.*)", text)
    if not match:
        return None, text
    return match.group(1) != " ", match.group(2)


def render_list(items, base):
    """items: [(indent, ordered, text)] -> nested <ul>/<ol>."""
    out, i = [], 0
    while i < len(items):
        indent, ordered = items[i][0], items[i][1]
        tag = "ol" if ordered else "ul"
        out.append(f"<{tag}>")
        while i < len(items) and items[i][0] == indent:
            text = items[i][2]
            j = i + 1
            while j < len(items) and items[j][0] > indent:
                j += 1
            ticked, text = checkbox(text)
            box = "" if ticked is None else f'<span class="box{" on" if ticked else ""}"></span>'
            cls = "" if ticked is None else ' class="task"'
            out.append(f"<li{cls}>{box}{inline(text, base)}{render_list(items[i + 1:j], base)}</li>")
            i = j
        out.append(f"</{tag}>")
    return "".join(out)


def table_cells(line):
    return [c.strip() for c in line.strip().strip("|").split("|")]


def markdown(text, base=None):
    """The subset the specs use. Anything else becomes a paragraph; it never raises."""
    try:
        return _markdown(strip_comments(text), base)
    except Exception:  # a renderer gap must not hide the spec
        return f"<pre>{html.escape(text)}</pre>"


def _markdown(text, base):
    lines = text.splitlines()
    out, para, i = [], [], 0

    def flush():
        if para:
            out.append(f"<p>{inline(' '.join(para), base)}</p>")
            para.clear()

    while i < len(lines):
        line = lines[i]
        stripped = line.strip()
        if stripped.startswith("```"):
            flush()
            j = i + 1
            while j < len(lines) and not lines[j].strip().startswith("```"):
                j += 1
            out.append(f"<pre><code>{html.escape(chr(10).join(lines[i + 1:j]))}</code></pre>")
            i = j + 1
        elif not stripped:
            flush()
            i += 1
        elif re.match(r"#{1,6} ", stripped):
            flush()
            level = len(stripped) - len(stripped.lstrip("#"))
            out.append(f"<h{level}>{inline(stripped.lstrip('#').strip(), base)}</h{level}>")
            i += 1
        elif re.fullmatch(r"-{3,}|\*{3,}", stripped):
            flush()
            out.append("<hr>")
            i += 1
        elif stripped.startswith("|") and i + 1 < len(lines) and re.fullmatch(r"\|?[\s:|-]+\|?", lines[i + 1].strip()):
            flush()
            head = "".join(f"<th>{inline(c, base)}</th>" for c in table_cells(line))
            rows, j = [], i + 2
            while j < len(lines) and lines[j].strip().startswith("|"):
                rows.append("<tr>" + "".join(f"<td>{inline(c, base)}</td>" for c in table_cells(lines[j])) + "</tr>")
                j += 1
            out.append(f'<div class="scroll"><table><tr>{head}</tr>{"".join(rows)}</table></div>')
            i = j
        elif LIST_RE.match(line):
            flush()
            items, j = [], i
            while j < len(lines):
                match = LIST_RE.match(lines[j])
                if match:
                    items.append([len(match.group(1).expandtabs(4)), match.group(2)[0].isdigit(), match.group(3)])
                elif lines[j].strip() and lines[j][:1] in (" ", "\t"):
                    items[-1][2] += " " + lines[j].strip()
                elif not lines[j].strip() and j + 1 < len(lines) and (
                        LIST_RE.match(lines[j + 1]) or lines[j + 1][:1] in (" ", "\t")) and lines[j + 1].strip():
                    pass
                else:
                    break
                j += 1
            base_indent = min(item[0] for item in items)
            out.append(render_list([(n - base_indent, o, t) for n, o, t in items], base))
            i = j
        else:
            para.append(stripped)
            i += 1
    flush()
    return "\n".join(out)


# ---------------------------------------------------------------- the page

CSS = """
:root { --bg:#f6f6f3; --card:#fff; --text:#1d1d1b; --muted:#74736d; --line:#e2e1db;
  --accent:#2f6fdb; --accent-bg:#e8f0fd; --warn:#9a5400; --warn-bg:#fff2dc;
  --ok:#1f7a4a; --ok-bg:#e3f3ea; --code:#efeee9; }
@media (prefers-color-scheme: dark) { :root { --bg:#141413; --card:#1e1e1c; --text:#ecebe6;
  --muted:#9c9b94; --line:#33322e; --accent:#7aa7f5; --accent-bg:#1c2940; --warn:#f0b35c;
  --warn-bg:#382a14; --ok:#6fcf98; --ok-bg:#16311f; --code:#2a2a27; } }
* { box-sizing:border-box; }
body { margin:0; background:var(--bg); color:var(--text);
  font:15px/1.45 "Segoe UI", system-ui, -apple-system, sans-serif; }
main { max-width:860px; margin:0 auto; padding:28px 16px 48px; }
.top { display:flex; align-items:baseline; gap:12px; flex-wrap:wrap; }
.num { color:var(--muted); font-weight:600; }
h1 { font-size:26px; margin:0; }
.short { font-size:17px; margin:6px 0 18px; }
.short p, .short ul { margin:0; } .short ul { list-style:none; padding:0; }
.track { display:flex; gap:4px; margin-bottom:16px; }
.track span { flex:1; text-align:center; padding:6px 4px; font-size:13px; font-weight:600;
  background:var(--card); color:var(--muted); border:1px solid var(--line); }
.track span:first-child { border-radius:8px 0 0 8px; } .track span:last-child { border-radius:0 8px 8px 0; }
.track .done { background:var(--ok-bg); color:var(--ok); border-color:transparent; }
.track .now { background:var(--accent); color:#fff; border-color:transparent; }
.grid { display:grid; grid-template-columns:repeat(auto-fit, minmax(300px, 1fr)); gap:12px; }
.card { background:var(--card); border:1px solid var(--line); border-radius:10px; padding:12px 14px; min-width:0; }
.card.wide { grid-column:1 / -1; }
.card h2 { font-size:12px; text-transform:uppercase; letter-spacing:.06em; color:var(--muted); margin:0 0 8px; }
.card p { margin:4px 0; }
ul, ol { margin:4px 0; padding-left:20px; } li { margin:3px 0; }
.card.you.waiting { border-color:var(--warn); } .card.you.waiting h2 { color:var(--warn); }
.badge { display:inline-block; margin-left:6px; padding:0 8px; border-radius:999px; background:var(--warn-bg);
  color:var(--warn); font-size:12px; letter-spacing:0; text-transform:none; }
.badge.ok { background:var(--ok-bg); color:var(--ok); }
.call { display:grid; grid-template-columns:1fr auto; gap:4px 12px; padding:7px 0; border-top:1px solid var(--line); }
.call:first-of-type { border-top:0; }
.def { justify-self:end; padding:1px 10px; border-radius:6px; background:var(--accent-bg); color:var(--accent);
  font-size:14px; max-width:420px; }
.def.decided { background:var(--ok-bg); color:var(--ok); }
.def small { opacity:.75; margin-right:6px; }
@media (max-width:560px) { .call { grid-template-columns:1fr; } .def { justify-self:start; } }
.warnings { background:var(--warn-bg); color:var(--warn); border-radius:10px; padding:10px 14px; margin-bottom:12px; font-size:14px; }
.warnings ul { margin:4px 0 0; }
.note { color:var(--muted); margin:0 0 12px; }
details { margin-top:12px; background:var(--card); border:1px solid var(--line); border-radius:10px; }
summary { cursor:pointer; padding:10px 14px; color:var(--muted); font-weight:600; }
.body { padding:0 16px 16px; overflow-wrap:anywhere; }
.body h2 { font-size:19px; margin:26px 0 8px; padding-bottom:4px; border-bottom:1px solid var(--line); }
.body h3 { font-size:16px; margin:20px 0 6px; } .body h4 { font-size:15px; margin:14px 0 4px; }
.old { background:var(--card); border:1px solid var(--line); border-radius:10px; }
li.task { list-style:none; margin-left:-20px; display:flex; gap:8px; }
li.task > ul, li.task > ol { flex-basis:100%; }
.box { flex:none; width:14px; height:14px; margin-top:3px; border:1.5px solid var(--muted); border-radius:3px; }
.box.on { background:var(--ok); border-color:var(--ok); }
code { background:var(--code); padding:1px 4px; border-radius:4px; font-size:13px; }
pre { background:var(--code); padding:10px; border-radius:6px; overflow-x:auto; }
pre code { background:none; padding:0; }
.scroll { overflow-x:auto; } table { border-collapse:collapse; font-size:14px; margin:8px 0; overflow-wrap:normal; }
th, td { border:1px solid var(--line); padding:4px 8px; text-align:left; vertical-align:top; min-width:8em; }
a { color:var(--accent); }
.foot { margin-top:14px; color:var(--muted); font-size:12px; }
"""


def esc(text):
    return html.escape(text, quote=True)


def track(status):
    stages, stage = STAGES, STAGE_OF.get(status)
    if stage is None:
        stages, stage = BOARD_STAGES, BOARD_STAGE_OF.get(status)
    if stage is None:
        return ""
    cells = []
    for n, name in enumerate(stages):
        cls = "now" if n == stage else "done" if n < stage else ""
        cells.append(f'<span class="{cls}">{name}</span>')
    return f'<div class="track">{"".join(cells)}</div>'


def calls_card(body, base):
    rows, waiting = [], 0
    for question, answer, decided, label in your_calls(body):
        waiting += not decided
        if answer:
            tag = "decided" if decided else ""
            when = re.search(r"\((.+)\)", label)
            small = f"<small>{esc(when.group(1)) if decided and when else 'decided' if decided else 'default'}</small>"
            chip = f'<span class="def {tag}">{small}{inline(answer, base)}</span>'
        else:
            chip = ""
        rows.append(f'<div class="call"><span>{inline(question, base)}</span>{chip}</div>')
    badge = f'<span class="badge">{waiting} open</span>' if waiting else '<span class="badge ok">all decided</span>'
    cls = " waiting" if waiting else ""
    return f'<div class="card you wide{cls}"><h2>Your call {badge}</h2>{"".join(rows)}</div>'


def render_page(spec):
    base = os.path.dirname(spec.path)
    shape = split_shape(spec.text)
    warnings = summary_warnings(spec.text)
    parts = []
    if shape:
        sections, builder = shape
        named = {h.lower(): b for h, b in sections}
        short = named.get("in short", "")
        cards = []
        if "your call" in named:
            cards.append(calls_card(named["your call"], base))
        for heading, body in sections:
            key = heading.lower()
            if key in ("in short", "your call") or not body.strip():
                continue
            wide = " wide" if key in WIDE else ""
            cards.append(f'<div class="card{wide}"><h2>{esc(heading)}</h2>{markdown(body, base)}</div>')
        done, total = criteria_count(builder)
        label = f"For the builder ({done} of {total} criteria ticked)" if total else "For the builder"
        parts.append(f'<div class="short">{markdown(short, base)}</div>' if short.strip() else "")
        parts.append(track(spec.status))
        if warnings:
            items = "".join(f"<li>{esc(w)}</li>" for w in warnings)
            parts.append(f'<div class="warnings">The summary breaks the template\'s rules:<ul>{items}</ul></div>')
        parts.append(f'<div class="grid">{"".join(cards)}</div>')
        parts.append(f'<details><summary>{esc(label)}</summary><div class="body">{markdown(builder, base)}</div></details>')
    else:
        _, sections = split_sections(strip_comments(spec.text))
        body = "".join(f"## {h}\n{b}" for h, b in sections)
        parts.append(track(spec.status))
        parts.append('<p class="note">Written before the summary template, so it is shown in full.</p>')
        parts.append(f'<div class="old body">{markdown(body, base)}</div>')
    changed = datetime.fromtimestamp(spec.mtime).strftime("%d %b %H:%M").lstrip("0")
    rel = os.path.relpath(spec.path, spec.checkout.path).replace(os.sep, "/")
    return f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(spec.id)} {esc(spec.title)}</title><style>{CSS}</style></head>
<body><main>
<div class="top"><span class="num">{esc(spec.id)}</span><h1>{esc(spec.title)}</h1></div>
{"".join(parts)}
<p class="foot">{esc(where(spec.checkout))} · changed {esc(changed)} · {esc(rel)} · read-only: ask the agent to change it</p>
</main></body></html>
"""


def write_page(spec, out_dir=None):
    out_dir = out_dir or os.path.join(tempfile.gettempdir(), "pointtally-specs")
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, f"{spec.id}.html")
    with open(path, "w", encoding="utf-8") as f:
        f.write(render_page(spec))
    return path


# ---------------------------------------------------------------- command line

def list_rows(specs):
    rows = []
    width = max([3] + [len(s.id) for s in specs])
    for spec in specs:
        waiting = open_calls(spec.text)
        calls = f"{waiting} for you" if waiting else ""
        rows.append(f"  {spec.id:<{width}}  {spec.title[:40]:<40}  {spec.status:<11} {calls:<10} {where(spec.checkout)}")
    return rows


def choose(specs):
    """Ask for an ID; None when nothing was picked or there's no one to ask."""
    print("Specs in progress:" if specs else "No specs in progress.")
    print("\n".join(list_rows(specs)))
    try:
        answer = input("\nID to open (Enter to quit): ").strip()
    except EOFError:
        return None
    spec = pick_copy(specs, answer, None) if answer else None
    if answer and not spec:
        print(f"{answer} isn't in the list.")
    return spec


def main(argv=None):
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass
    parser = argparse.ArgumentParser(description="Show a feature spec as a read-only page.")
    parser.add_argument("id", nargs="?", help="spec ID: a number such as 048, or a name")
    parser.add_argument("--list", action="store_true", help="list the open specs and stop")
    parser.add_argument("--no-open", action="store_true", help="write the page and print its path")
    args = parser.parse_args(argv)

    checkouts = find_checkouts()
    specs = load_specs(checkouts)
    if any(s.issue for s in specs):
        apply_board(specs, board_statuses())
    here = checkout_for(os.getcwd(), checkouts)

    if args.list:
        print("\n".join(list_rows(open_specs(specs))) or "No specs in progress.")
        return 0
    if args.id:
        spec = pick_copy(specs, args.id, here)
        if not spec:
            print(f"No spec {args.id} in docs/features.", file=sys.stderr)
            return 1
    else:
        spec = spec_for_branch(specs, here) if here else None
        if not spec:
            spec = choose(open_specs(specs))
            if not spec:
                return 0

    path = write_page(spec)
    print(f"{spec.id} {spec.title} ({where(spec.checkout)}): {path}")
    for warning in summary_warnings(spec.text):
        print(f"  summary: {warning}")
    if not args.no_open:
        webbrowser.open(Path(path).as_uri())
    return 0


if __name__ == "__main__":
    sys.exit(main())
