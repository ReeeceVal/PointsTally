"""Builds the screen catalogue's page (screen-catalogue) from a capture.

Reads <dir>/<device>/ as tools/ci/catalogue.sh left it (the screenshots, figures.txt and any
FAILED.txt) and writes <dir>/index.html. Each situation shows its inputs in words, the numbers
it should show, and every screen on every watch. What the app worked out is compared with the
hand-written numbers in states.json, and a difference is marked red.

Stdlib only, like the other CI scripts.
"""

import html
import os
import re

import gen

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
SOURCE_DIR = os.path.join(ROOT, "apps", "glance", "source")
# In the order they appear; a device not listed still shows, after these.
WATCHES = {"vivoactive5": "vívoactive 5", "fr165": "Forerunner 165", "fr165m": "Forerunner 165 Music",
           "fenix7x": "fēnix 7X", "vivoactive6": "vívoactive 6"}
SCREEN_NAMES = {"glance": "Glance", "week": "Week", "days": "Day list", "day": "Today", "past": "Last week",
                "question": "Question", "check": "To check", "manual": "Manual entries", "settings": "Settings",
                "health": "Health"}
TOAST_RE = re.compile(r"\btoast\((.*)\);")
LITERAL_RE = re.compile(r'"([^"]*)"')
# Number formats aren't words the user reads.
FORMAT_RE = re.compile(r'\.format\("[^"]*"\)')


def parse_figures(text):
    """{state: what the app worked out} from a figures.txt. `days` are [low, high, unknown]."""
    figures = {}
    for line in text.splitlines():
        kind, state, rest = line.split(",", 2)
        entry = figures.setdefault(state, {"past": None, "notify": []})
        if kind == "DAYS":
            goal, low, high, unknown, days = rest.split(",")
            entry.update(goal=int(goal), low=int(low), high=int(high), unknown=unknown == "1",
                         days=[[int(n) for n in day.split(":")] for day in days.split(";") if day])
        elif kind == "PAST":
            goal, low, high = rest.split(",")
            entry["past"] = {"goal": int(goal), "low": int(low), "high": int(high)}
        elif kind == "NOTIFY":
            entry["notify"].append(rest.split("|", 1))
    return figures


def differences(expected, real):
    """[(what, expected, real)] for each number the app got differently. No figures at all is one
    difference: a state that never printed any can't be called right."""
    if real is None or "low" not in real:
        return [("the figures", "printed by the catalogue build", "nothing")]
    found = []
    for key, label in (("goal", "goal"), ("low", "week, firm"), ("high", "week, at most"), ("unknown", "week has +?")):
        if expected[key] != real[key]:
            found.append((label, expected[key], real[key]))
    for i in range(max(len(expected["days"]), len(real["days"]))):
        want = expected["days"][i] if i < len(expected["days"]) else None
        got = real["days"][i] if i < len(real["days"]) else None
        if want != got:
            found.append((f"{day_name(i)} [low, high, unknown]", want, got))
    if "past" in expected and expected["past"] != real["past"]:
        found.append(("last week", expected["past"], real["past"]))
    if expected["notify"] != real["notify"]:
        found.append(("notification", expected["notify"], real["notify"]))
    return found


def day_name(index):
    return ["Sat", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri"][index]


def scan_toasts(source_dir=SOURCE_DIR):
    """[(text, file)] for every toast() in the app: each literal of a choice, or the literals of
    a built-up message with … where the app fills something in."""
    found = []
    for name in sorted(os.listdir(source_dir)):
        if not name.endswith(".mc"):
            continue
        with open(os.path.join(source_dir, name), encoding="utf-8") as f:
            for line in f:
                match = TOAST_RE.search(line)
                if match:
                    found += [(text, name) for text in toast_texts(match.group(1))]
    unique, seen = [], set()
    for text, name in found:
        if text not in seen:
            seen.add(text)
            unique.append((text, name))
    return unique


def toast_texts(argument):
    argument = FORMAT_RE.sub("", argument)
    literals = [literal.strip() for literal in LITERAL_RE.findall(argument)]
    if "?" in argument:
        return literals
    literals = [literal for literal in literals if literal]
    if not literals:
        return ["…"]
    text = " … ".join(literals)
    if not argument.lstrip().startswith('"'):
        text = "… " + text
    if not argument.rstrip().endswith('"'):
        text += " …"
    return [text]


def devices_in(folder):
    """The capture's watches, the known ones first and in their order."""
    found = [d for d in sorted(os.listdir(folder)) if os.path.isdir(os.path.join(folder, d))]
    return [d for d in WATCHES if d in found] + [d for d in found if d not in WATCHES]


def read_text(path):
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8") as f:
        return f.read()


def esc(value):
    return html.escape(str(value))


def expected_table(expected):
    rows = "".join(
        f"<tr><th>{day_name(i)}</th><td>{points(day)}</td></tr>" for i, day in enumerate(expected["days"]))
    week = points([expected["low"], expected["high"], 1 if expected["unknown"] else 0])
    past = ""
    if "past" in expected:
        p = expected["past"]
        past = f"<tr><th>Last week</th><td>{points([p['low'], p['high'], 0])} of {p['goal']}</td></tr>"
    alerts = "; ".join(" / ".join(n) for n in expected["notify"]) or "none"
    return (f'<table class="numbers">{rows}<tr class="total"><th>Week</th><td>{week} of {expected["goal"]}</td></tr>'
            f"{past}<tr><th>Alert</th><td>{esc(alerts)}</td></tr></table>")


def points(day):
    low, high, unknown = day
    text = f"{low}" if low == high else f"{low} to {high}"
    return text + " +?" if unknown else text


def differences_html(by_watch):
    """The differences, each with the watches it was on."""
    grouped = {}
    for device, found in by_watch.items():
        for what, want, got in found:
            grouped.setdefault((what, str(want), str(got)), []).append(WATCHES.get(device, device))
    if not grouped:
        return ""
    items = "".join(f"<li><b>{esc(what)}</b>: should be <code>{esc(want)}</code>, the app says "
                    f"<code>{esc(got)}</code> <span class=watches>({esc(', '.join(watches))})</span></li>"
                    for (what, want, got), watches in grouped.items())
    return f'<ul class="diffs">{items}</ul>'


def screen_block(state_id, screen, devices, folder):
    cells = []
    for device in devices:
        name = f"{state_id}-{screen}"
        ident = f"{name}@{device}"
        if os.path.exists(os.path.join(folder, device, name + ".png")):
            picture = f'<img src="{device}/{name}.png" alt="{esc(ident)}" loading="lazy">'
        else:
            picture = '<div class="missing">not captured</div>'
        cells.append(f'<figure data-device="{device}">{picture}<figcaption>{esc(ident)}</figcaption></figure>')
    return f'<div class="screen"><h4>{SCREEN_NAMES.get(screen, screen)}</h4><div class="row">{"".join(cells)}</div></div>'


def state_section(state, devices, figures, folder):
    by_watch = {}
    for device in devices:
        found = differences(state["expected"], figures.get(device, {}).get(state["id"]))
        if found:
            by_watch[device] = found
    wrong = bool(by_watch)
    badge = '<span class="badge bad">differs</span>' if wrong else '<span class="badge ok">matches</span>'
    screens = "".join(screen_block(state["id"], screen, devices, folder)
                      for screen in ["glance"] + gen.screen_list(state))
    return (f'<section class="state{" wrong" if wrong else ""}" id="{state["id"]}">'
            f'<h2>{state["id"]} {badge}</h2><div class="inputs"><p>{esc(state["words"])}</p>'
            f'{expected_table(state["expected"])}</div>{differences_html(by_watch)}{screens}</section>')


def notifications_section(data, devices, figures):
    rows = "".join(f"<tr><td>{esc(n['text'])}</td><td>{esc(n['when'])}</td></tr>" for n in data["notifications"])
    sent = []
    first = next((figures[d] for d in devices if d in figures), {})
    for state in data["states"]:
        for line1, line2 in first.get(state["id"], {}).get("notify", []):
            sent.append(f'<tr><td><a href="#{state["id"]}">{state["id"]}</a></td><td>{esc(line1)}</td>'
                        f"<td>{esc(line2)}</td></tr>")
    toasts = "".join(f"<tr><td>{esc(text)}</td><td>{esc(name)}</td></tr>" for text, name in scan_toasts())
    return (f'<section id="notifications"><h2>Notifications and messages</h2><p>{esc(data["notificationRules"])}</p>'
            f'<h3>Every notification</h3><table class="list"><tr><th>Text</th><th>When</th></tr>{rows}</table>'
            f'<h3>What each situation sends</h3><table class="list"><tr><th>Situation</th><th>First line</th><th>Second line</th></tr>'
            f'{"".join(sent)}</table><h3>Short messages on screen</h3><p>Shown for a moment after an action. '
            f'… is filled in by the app.</p><table class="list"><tr><th>Text</th><th>From</th></tr>{toasts}</table></section>')


STYLE = """
:root{--bg:#101214;--panel:#1a1d21;--text:#e8eaed;--muted:#9aa0a6;--line:#2c3137;--good:#4caf7d;--bad:#ef5350;--link:#7ab7ff}
@media (prefers-color-scheme:light){:root{--bg:#f6f7f8;--panel:#fff;--text:#1a1d21;--muted:#5f6670;--line:#dfe3e8;--good:#1e8e4f;--bad:#c62828;--link:#0b63c5}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font:15px/1.5 system-ui,sans-serif}
header{position:sticky;top:0;z-index:2;background:var(--bg);border-bottom:1px solid var(--line);padding:12px 16px}
h1{margin:0;font-size:20px}header p{margin:2px 0 8px;color:var(--muted);font-size:13px}
.controls{display:flex;flex-wrap:wrap;gap:6px}button{background:var(--panel);color:var(--text);border:1px solid var(--line);border-radius:6px;padding:4px 10px;font:inherit;font-size:13px;cursor:pointer}
button[aria-pressed=true]{border-color:var(--link);color:var(--link)}
main{padding:0 16px 40px;max-width:1400px;margin:0 auto}a{color:var(--link)}
.problems{border:1px solid var(--bad);border-radius:8px;padding:8px 12px;margin-top:16px}
.note{color:var(--muted);font-size:13px}nav{margin:16px 0;font-size:13px;line-height:2}nav a{margin-right:10px;white-space:nowrap}nav a.wrong{color:var(--bad);font-weight:600}
section{background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:14px 16px;margin:16px 0;scroll-margin-top:110px}
section.wrong{border-color:var(--bad)}h2{margin:0 0 8px;font-size:18px}h3{font-size:15px;margin:16px 0 6px}h4{margin:12px 0 6px;font-size:13px;color:var(--muted)}
.badge{font-size:11px;font-weight:600;border-radius:10px;padding:2px 8px;vertical-align:middle;margin-left:6px}.ok{color:var(--good);border:1px solid var(--good)}.bad{color:#fff;background:var(--bad)}
.inputs{display:grid;grid-template-columns:minmax(0,1fr) 260px;gap:16px}.inputs p{margin:0}@media (max-width:640px){.inputs{grid-template-columns:1fr}}
table{border-collapse:collapse;font-size:13px}.numbers th{text-align:left;font-weight:500;color:var(--muted);padding:1px 12px 1px 0}.numbers .total th,.numbers .total td{font-weight:700;color:var(--text);border-top:1px solid var(--line)}
.list{width:100%}.list th,.list td{text-align:left;padding:4px 10px 4px 0;border-bottom:1px solid var(--line);vertical-align:top}
.diffs{color:var(--bad);margin:10px 0;padding-left:18px;font-size:13px}.diffs code{color:var(--text)}.watches{color:var(--muted)}
.row{display:flex;flex-wrap:wrap;gap:12px}figure{margin:0;width:170px}img,.missing{display:block;width:170px;height:170px;border-radius:50%;background:#000}
figure[data-device=fenix7x] img{image-rendering:pixelated}
.missing{display:flex;align-items:center;justify-content:center;color:var(--muted);font-size:12px;border:1px dashed var(--line);background:none}
figcaption{font:11px/1.4 ui-monospace,Consolas,monospace;color:var(--muted);text-align:center;margin-top:4px;word-break:break-all;user-select:all}
body.only-wrong section.state:not(.wrong){display:none}
"""

SCRIPT = """
const pressed = (b, on) => b.setAttribute('aria-pressed', on);
document.querySelectorAll('[data-watch]').forEach(b => b.addEventListener('click', () => {
  document.querySelectorAll('[data-watch]').forEach(o => pressed(o, o === b));
  const w = b.dataset.watch;
  document.querySelectorAll('figure').forEach(f => { f.hidden = w !== 'all' && f.dataset.device !== w; });
}));
const only = document.getElementById('only-wrong');
if (only) only.addEventListener('click', () => {
  pressed(only, document.body.classList.toggle('only-wrong'));
});
"""


def render(folder, data, label=""):
    devices = devices_in(folder)
    figures, problems = {}, []
    for device in devices:
        text = read_text(os.path.join(folder, device, "figures.txt"))
        if text is not None:
            figures[device] = parse_figures(text)
        failed = read_text(os.path.join(folder, device, "FAILED.txt"))
        if failed:
            problems.append(f"{WATCHES.get(device, device)}: {failed.strip()}")
    sections = [state_section(state, devices, figures, folder) for state in data["states"]]
    wrong = {state["id"] for state, section in zip(data["states"], sections) if 'class="state wrong"' in section}
    links = "".join(f'<a href="#{s["id"]}"{" class=wrong" if s["id"] in wrong else ""}>{s["id"]}</a>' for s in data["states"])
    watch_buttons = "".join(f'<button data-watch="{d}" aria-pressed="false">{esc(WATCHES.get(d, d))}</button>' for d in devices)
    notice = "".join(f"<div>{esc(p)}</div>" for p in problems)
    count = f"{len(wrong)} of {len(data['states'])} situations differ" if wrong else f"all {len(data['states'])} situations match"
    return f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Screen Catalogue</title><style>{STYLE}</style></head>
<body><header><h1>PointTally screen catalogue</h1><p>{esc(label)} · {esc(count)} · development only</p>
<div class="controls"><button data-watch="all" aria-pressed="true">All watches</button>{watch_buttons}
<button id="only-wrong" aria-pressed="false">Only what differs</button></div></header>
<main>{f'<div class="problems">{notice}</div>' if notice else ''}
<nav>{links} <a href="#notifications">notifications</a></nav>
<p class="note">Settings, Health, To check and Manual entries are system menus: the simulator draws them on white, and on a watch they follow the watch's own look. Judge their words here, not their colours.</p>
{"".join(sections)}{notifications_section(data, devices, figures)}</main>
<script>{SCRIPT}</script></body></html>
"""


def build(folder, label=""):
    """Writes <folder>/index.html and returns its path."""
    path = os.path.join(folder, "index.html")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(render(folder, gen.load(), label))
    return path
