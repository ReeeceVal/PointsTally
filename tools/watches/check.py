"""Check Weekly Points on many watches at once, without looking at each (#022).

    python3 tools/watches/check.py [types | all | <id>,<id>,...] [--shard 1/4] [--out <dir>]
    python3 tools/watches/check.py --sheet <dir>        # one page from every shard's results

It runs only when someone asks: the "weekly-watches" box of ci.yml's manual run, on GitHub's
servers, in the same simulator image as the other jobs (COMMANDS.md). "types" is one watch per
kind of screen (TYPES), "all" every watch in the app's manifest.

For each watch it builds the release app and the tour (WatchTour.mc), launches the release app,
then tours the app and the glance, and fails the watch when
  - it doesn't build, or its launcher icon has to be scaled,
  - anything crashes or a screen is missing,
  - a text runs off the screen, into the ring or into another text (TEXT lines, Draw.mc),
  - the glance leaves less than SPARE bytes of its memory free.
The pictures are for a person to look at: nothing compares them with approved ones.

Each watch prints a WATCH line and each problem a PROBLEM line. Exit code 0 means none had any.
Stdlib only, like the other CI scripts.
"""

import argparse
import base64
import concurrent.futures
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(REPO, "tools", "ci"))
sys.path.insert(0, os.path.join(REPO, "tools", "screens"))
import capture as cap  # noqa: E402
import png  # noqa: E402
import simrun  # noqa: E402
import store_export  # noqa: E402

MANIFEST = os.path.join(REPO, "apps", "weekly", "manifest.xml")
RELEASE, TOUR = "apps/weekly/monkey.jungle", "tools/watches/watches.jungle"
ENTRY = "WeeklyApp"
KEY = os.environ.get("KEY", "/key.der")
DEVICES = os.path.expanduser("~/.Garmin/ConnectIQ/Devices")
PARALLEL = 4
LAUNCH_S = 5
TOUR_S = 40
ATTEMPTS = 3
CRASH_RE = re.compile(r"Out Of Memory|Unhandled Exception|Failed (?:invoking|loading)|^Error:|Watchdog")
#: One watch per kind of screen: its shape, size, colours, buttons and glance area.
TYPES = ["vivoactive5", "fr255s", "fr255", "fenix7s", "fenix7x", "enduro3", "fr265s", "venusq2", "venu2",
         "epix2pro51mm", "fenix847mm", "instinct3amoled45mm", "venux1"]
#: The same for older watches.
OLDER_TYPES = ["vivoactive4", "vivoactive4s", "venu", "venusqm", "vivoactive3m", "fenix5plus", "fenix6spro", "fenix6pro",
               "fenix6xpro", "fr945"]
SCREENS = {"app": 19, "glance": 6}
#: What the glance must keep free, for a system that uses a little more than the simulator's.
SPARE = 12 * 1024
#: A font's box is taller than its letters: this much of it, top and bottom, is empty.
EMPTY = 0.2
#: The ring's inner edge, as a share of a round screen's half width (Page.mc).
RING = 0.905
RINGED = {"week", "last", "sleep", "words"}
MENUS = {"days", "nights", "settings", "alerts", "tracksleep"}
#: Watches whose simulator stops at any system menu, a plain one too (25 Dec): the tour ends there.
NO_MENUS = {"d2mach2"}
#: Their texts are drawn one over the other on purpose (Words and TourGlance, WatchTour.mc).
STACKED = {"words", "asks"}
GLANCES = {"glance", "asks"}


def use_older():
    """Checks Weekly Points for older watches (weekly-widget) instead: "older:<watches>"."""
    global MANIFEST, RELEASE, TOUR, ENTRY, TYPES, SPARE
    MANIFEST = os.path.join(REPO, "apps", "weekly-widget", "manifest.xml")
    RELEASE, TOUR = "apps/weekly-widget/monkey.jungle", "tools/watches-older/watches.jungle"
    ENTRY, TYPES = "WidgetApp", OLDER_TYPES
    SCREENS["app"] += 5
    SPARE //= 4  # of 32 KB


def glances(device):
    """Whether the watch has a glance list: some older ones only list full-screen widgets."""
    return bool(device_info(device).get("glance", True))


def listed(manifest=None):
    manifest = manifest or MANIFEST
    return [e.get("id") for e in ET.parse(manifest).getroot().iter() if e.tag.endswith("product")]


def chosen(which, shard):
    products = listed()
    names = products if which == "all" else (TYPES if which == "types" else [n for n in which.split(",") if n])
    unknown = [n for n in names if n not in products]
    if unknown:
        raise SystemExit(f"check: not in the app's manifest: {', '.join(unknown)}")
    at, of = (int(n) for n in shard.split("/"))
    return names[at - 1::of]


def inside(box, width, height, shape, radius_share):
    """Whether a text's letters are on the screen, inside a circle of `radius_share` on a round one."""
    x, y, w, h = box
    top, bottom = y + h * EMPTY, y + h * (1 - EMPTY)
    if x < 0 or x + w > width or top < 0 or bottom > height:
        return False
    if shape == "rectangle":
        return True
    r = min(width, height) / 2 * radius_share
    cx, cy = width / 2, height / 2
    return all((px - cx) ** 2 + (py - cy) ** 2 <= (r + 1) ** 2 for px in (x, x + w) for py in (top, bottom))


def overlap(a, b):
    """Whether the letters of two texts touch."""
    ax, ay, aw, ah, _ = a
    bx, by, bw, bh, _ = b
    return (ax < bx + bw and bx < ax + aw
            and ay + ah * EMPTY < by + bh * (1 - EMPTY) and by + bh * EMPTY < ay + ah * (1 - EMPTY))


def text_problems(screen, texts, width, height, shape):
    """What's wrong with one screen's texts, each (x, y, w, h, words)."""
    out = []
    texts = sorted(set(texts))
    share = RING if screen in RINGED and shape == "round" else 1
    for text in texts:
        if not inside(text[:4], width, height, shape, share):
            out.append(f"{screen}: \"{text[4]}\" is cut off")
    for i, a in enumerate(texts if screen not in STACKED else []):
        for b in texts[i + 1:]:
            if overlap(a, b):
                out.append(f"{screen}: \"{a[4]}\" runs into \"{b[4]}\"")
    return out


def device_info(device):
    """What the SDK says of a watch, for the table: colours, launcher icon size, glance memory."""
    path = os.path.join(DEVICES, device, "compiler.json")
    if not os.path.exists(path):
        return {}
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    memory = {t.get("type"): t.get("memoryLimit") for t in data.get("appTypes", [])}
    icon = data.get("launcherIcon", {})
    return {"family": data.get("deviceFamily"), "display": data.get("displayType"), "bits": data.get("bitsPerPixel"),
            "icon": icon.get("width"), "glance": memory.get("glance"), "background": memory.get("background"),
            "version": max((p.get("connectIQVersion", "") for p in data.get("partNumbers", [])), default="")}


def build(device, kind, out):
    jungle = RELEASE if kind == "release" else TOUR
    prg = os.path.join(out, device, kind, "Weekly.prg")
    os.makedirs(os.path.dirname(prg), exist_ok=True)
    result = subprocess.run(["monkeyc", "-f", jungle, "-d", device, "-y", KEY, "-w", "-l", "3", "--build-stats", "0", "-o", prg],
                            cwd=REPO, capture_output=True, text=True, encoding="utf-8", errors="replace", check=False)
    return prg, result.returncode, result.stdout + result.stderr


def crash_in(lines):
    return next((part.strip() for line in lines for part in line.splitlines() if CRASH_RE.search(part)), None)


def launch(prg, device, glance):
    """Whether the release build runs: a problem or None."""
    lines = []
    status = simrun.NOT_STARTED
    for _ in range(ATTEMPTS):
        cap.start_simulator(glance)
        lines.clear()
        status = simrun.run(prg, device, simrun.app_id(MANIFEST), timeout=LAUNCH_S, on_text=lambda t: lines.append(t),
                            start_timeout=3)
        if status != simrun.NOT_STARTED:
            break
    crash = crash_in(lines)
    if crash:
        print(f"CRASHED,{device},launch," + " | ".join(lines[-12:]).replace("\n", " / "), flush=True)
        return f"crashed at launch: {crash}"
    return "didn't start" if status == simrun.NOT_STARTED else None


class Snapped:
    """A framebuffer with its almost full and almost empty channels made exact: some watches'
    pictures lie over the screen like glass, and turn the magenta ff00ff into fd01fd."""

    TABLE = bytes(0 if v < 6 else 255 if v > 249 else v for v in range(256))

    def __init__(self, fb):
        self.fb, self.width, self.height = fb, fb.width, fb.height

    def read(self, x, y, width, height):
        return self.fb.read(x, y, width, height).translate(self.TABLE)


def find_face(fb):
    """cap.find_face, waiting while the simulator still draws the watch, or None."""
    deadline = time.monotonic() + 1.2
    while time.monotonic() < deadline:
        time.sleep(cap.SETTLE_S)
        try:
            return cap.find_face(Snapped(fb))
        except RuntimeError:
            continue
    return None


def seen(fb):
    """The display's commonest colours with the box each fills, to say why the face wasn't found."""
    width, height = fb.width, fb.height
    pixels, boxes = fb.read(0, 0, width, height), {}
    for y in range(0, height, 8):
        for x in range(0, width, 8):
            at = (y * width + x) * 3
            box = boxes.setdefault(pixels[at:at + 3].hex(), [0, x, y, x, y])
            box[:] = [box[0] + 1, min(box[1], x), min(box[2], y), max(box[3], x), max(box[4], y)]
    top = sorted(boxes.items(), key=lambda item: -item[1][0])[:8]
    return f"{width}x{height} " + " ".join(f"{colour}:{count}@{x0},{y0}-{x1},{y1}" for colour, (count, x0, y0, x1, y1) in top)


class Tour:
    """One watch's two tours: its pictures, texts, memory and problems."""

    def __init__(self, device, out):
        self.device, self.out = device, out
        self.fb = png.Xwd(os.path.join(os.environ.get("SCREENS_FBDIR", "/tmp/fb"), "Xvfb_screen0"))
        self.face = None
        self.watch = ("", 0, 0, "", "", "")
        self.area = (0, 0)
        self.fonts = ""
        self.alerts = None
        self.texts, self.problems, self.lines = [], [], []
        self.shown = {"app": 0, "glance": 0}
        self.used = {"app": 0, "glance": 0}
        self.total = {"app": 0, "glance": 0}
        os.makedirs(out, exist_ok=True)

    @property
    def shape(self):
        return "rectangle" if self.watch[3] == "3" else "round"

    def on_text(self, text):
        self.lines.append(text)
        kind, _, rest = text.partition(",")
        if kind == "WATCH":
            self.watch = tuple(text.split(","))
        elif kind == "ALERTS":
            self.alerts = rest == "true"
        elif kind in ("BACK", "NOWAKE"):
            print(f"{kind},{self.device},{rest}", flush=True)
        elif kind == "FONTS":
            self.fonts = rest
        elif kind == "AREA":
            self.area = tuple(int(n) for n in rest.split(","))
        elif kind == "CALIBRATE":
            self.face = find_face(self.fb)
            if self.face is None:
                print(f"NOFACE,{self.device},{seen(self.fb)}", flush=True)
                png.write_png(os.path.join(self.out, "no-face.png"), self.fb.width, self.fb.height,
                              self.fb.read(0, 0, self.fb.width, self.fb.height))
        elif kind == "TEXT":
            x, y, w, h, words = rest.split(",", 4)
            self.texts.append((int(x), int(y), int(w), int(h), words))
        elif kind == "SCREEN":
            self.screen(*rest.split(","))
        return kind == "TOUR"

    def screen(self, state, screen, used, total):
        run = "glance" if screen in GLANCES else "app"
        self.shown[run] += 1
        self.used[run] = max(self.used[run], int(used))
        self.total[run] = int(total)
        texts, self.texts = self.texts, []
        if self.face is None:
            self.problems.append(f"{state}-{screen}: no picture, the watch face wasn't found")
        else:
            pixels = cap.grab(self.fb, self.face)
            if pixels is None:
                self.problems.append(f"{state}-{screen}: still changing, no picture")
            else:
                png.write_png(os.path.join(self.out, f"{state}-{screen}.png"), self.face[2], self.face[2], pixels)
        if screen in MENUS:
            return
        if run == "glance":
            found = text_problems(screen, texts, *self.area, "rectangle")
        else:
            found = text_problems(screen, texts, int(self.watch[1]), int(self.watch[2]), self.shape)
        self.problems += [f"{state} {problem}" for problem in found]

    def run(self, prg, glance):
        name = "glance" if glance else "app"
        wanted = SCREENS[name] - (len(MENUS) if self.device in NO_MENUS and not glance else 0)
        before = self.problems
        for _ in range(ATTEMPTS):
            cap.start_simulator(glance)
            self.lines, self.texts, self.shown[name], self.problems = [], [], 0, list(before)
            status = simrun.run(prg, self.device, simrun.app_id(MANIFEST), timeout=TOUR_S, on_text=self.on_text,
                                start_timeout=3)
            # A busy server can cut a tour short, with nothing wrong: that one runs again.
            if status != simrun.NOT_STARTED and (crash_in(self.lines) or self.shown[name] == wanted):
                break
        crash = crash_in(self.lines)
        if crash:
            context = [line for line in self.lines if not line.startswith("TEXT,")][-12:]
            print(f"CRASHED,{self.device},{name}," + " | ".join(context).replace("\n", " / "), flush=True)
            self.problems.append(f"the {name} crashed: {crash}")
        elif self.shown[name] != wanted:
            last = [line for line in self.lines if not line.startswith("TEXT,")][-6:]
            print(f"STOPPED,{self.device},{status} after {' | '.join(last)}", flush=True)
            self.problems.append(f"the {name} showed {self.shown[name]} of {wanted} screens")


def check(device, release, tour_prg, out):
    """Everything about one watch, as the dict its results.json holds."""
    problems, tour = [], Tour(device, os.path.join(out, "pictures", device))
    try:
        for glance in (False, True) if glances(device) else (False,):
            problem = launch(release, device, glance)
            if problem:
                problems.append(f"the {'glance' if glance else 'app'} {problem}")
        tour.run(tour_prg, False)
        if glances(device):
            tour.run(tour_prg, True)
    except (OSError, RuntimeError, ValueError) as error:
        problems.append(f"the simulator run failed: {error}")
    problems += tour.problems
    spare = tour.total["glance"] - tour.used["glance"]
    if tour.shown["glance"] and spare < SPARE:
        problems.append(f"the glance leaves {spare // 1024} KB free, less than {SPARE // 1024}")
    return {"device": device, "problems": problems, "screen": tour.watch[1:4], "touch": tour.watch[4:5],
            "buttons": tour.watch[5:6], "area": tour.area, "alerts": tour.alerts, "fonts": tour.fonts,
            "used": tour.used, "total": tour.total,
            **device_info(device)}


def report(result):
    used, total = result.get("used", {}), result.get("total", {})
    memory = [f"{k} {used[k] / 1024:.1f} of {total[k] / 1024:.1f} KB" for k in used if total.get(k)]
    print("WATCH," + ",".join([result["device"], "FAILED" if result["problems"] else "ok", *memory]), flush=True)
    print("INFO," + json.dumps({k: v for k, v in result.items() if k not in ("problems", "used", "total")}), flush=True)
    for problem in result["problems"]:
        print(f"PROBLEM,{result['device']},{problem}", flush=True)


def write_manifest():
    folder = os.path.join(REPO, os.path.dirname(TOUR), "gen")
    os.makedirs(folder, exist_ok=True)
    with open(MANIFEST, encoding="utf-8") as f:
        text = f.read()
    with open(os.path.join(folder, "manifest.xml"), "w", encoding="utf-8", newline="\n") as f:
        f.write(text.replace(f'entry="{ENTRY}"', 'entry="WatchTourApp"'))


def run(which, shard, out):
    if which.startswith("older:"):
        use_older()
        which = which.removeprefix("older:")
    devices = chosen(which, shard)
    write_manifest()
    started = time.monotonic()
    with concurrent.futures.ThreadPoolExecutor(PARALLEL) as pool:
        builds = {(d, k): pool.submit(build, d, k, os.path.join(out, "builds")) for d in devices for k in ("release", "tour")}
    print(f"check: {len(builds)} builds in {time.monotonic() - started:.0f} s", flush=True)
    results = []
    for device in devices:
        release, tour = (builds[device, k].result() for k in ("release", "tour"))
        problems = [f"the {k} build failed" for k, r in (("release", release), ("tour", tour)) if r[1] != 0]
        if problems:
            for _, status, output in (release, tour):
                if status:
                    print("\n".join(line for line in output.splitlines() if "ERROR" in line)[:4000], flush=True)
            result = {"device": device, "problems": problems, **device_info(device)}
        else:
            result = check(device, release[0], tour[0], out)
            result["problems"] += store_export.icon_warnings(release[2])
            for line in release[2].splitlines():
                if re.search(r"(?i)code|data size|:\s*\d+ bytes", line) and "WARNING" not in line:
                    print(f"SIZE,{device},{line.strip()}", flush=True)
            if ENTRY == "WidgetApp":
                print_pictures(device, os.path.join(out, "pictures", device))
        report(result)
        results.append(result)
    with open(os.path.join(out, f"results-{shard.replace('/', '-')}.json"), "w", encoding="utf-8") as f:
        json.dump(results, f, indent=1)
    failed = sum(1 for r in results if r["problems"])
    print(f"WATCHES,{len(results)} checked,{failed} with problems,{time.monotonic() - started:.0f} s", flush=True)
    return 1 if failed else 0


def print_pictures(device, folder):
    """The pictures in the log as base64, for a session that can read logs but not artifacts."""
    with open(os.path.join(DEVICES, device, "simulator.json"), encoding="utf-8") as f:
        simulator = json.load(f)
    print("PLACE," + json.dumps({"device": device, "image": simulator.get("image"), "location": simulator["display"]["location"]}), flush=True)
    shutil.copy(os.path.join(DEVICES, device, simulator.get("image", device + ".png")), os.path.join(folder, "body.png"))
    for path in sorted(glob.glob(os.path.join(folder, "*.png"))):
        with open(path, "rb") as f:
            data = base64.b64encode(f.read()).decode()
        for at in range(0, len(data), 4000):
            print(f"PNG,{device},{os.path.basename(path)[:-4]},{data[at:at + 4000]}", flush=True)


def sheet(folder):
    """contact.png: a row a watch, its glances then its app screens, from every shard's pictures."""
    results = []
    for path in sorted(glob.glob(os.path.join(folder, "results-*.json"))):
        with open(path, encoding="utf-8") as f:
            results += json.load(f)
    names = ["usual-front", "most-front", "problem-front", "activity-front", "nokey-front",
             "usual-glance", "most-glance", "problem-glance", "activity-glance", "nokey-glance", "late-glance", "usual-week", "most-week",
             "most-last", "activity-week", "nokey-steps", "nokey-key", "usual-key",
             "usual-sleep", "most-sleep", "usual-night", "usual-days", "usual-nights", "usual-settings",
             "nokey-exercisegoal", "nokey-tracksleep", "nokey-sleepgoal", "usual-alerts", "no-face"]
    gap, rows, width = 8, [], 0
    for result in results:
        row = []
        for name in names:
            path = os.path.join(folder, "pictures", result["device"], name + ".png")
            if os.path.exists(path):
                row.append(png.read_png(path))
        if row:
            rows.append(row)
            width = max(width, sum(p[0] + gap for p in row))
    height = sum(max(p[1] for p in row) + gap for row in rows)
    page = bytearray(b"\x30" * (width * height * 3))
    top = 0
    for row in rows:
        left = 0
        for w, h, pixels in row:
            for y in range(h):
                at = ((top + y) * width + left) * 3
                page[at:at + w * 3] = pixels[y * w * 3:(y + 1) * w * 3]
            left += w + gap
        top += max(p[1] for p in row) + gap
    if rows:
        png.write_png(os.path.join(folder, "contact.png"), width, height, bytes(page))
    print(f"check: {len(rows)} watches on contact.png, top to bottom: {', '.join(r['device'] for r in results)}")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("which", nargs="?", default="types")
    parser.add_argument("--shard", default="1/1")
    parser.add_argument("--out", default=os.path.join(HERE, "bin"))
    parser.add_argument("--sheet", metavar="DIR")
    args = parser.parse_args(argv)
    if args.sheet:
        return sheet(args.sheet)
    os.makedirs(args.out, exist_ok=True)
    return run(args.which, args.shard, args.out)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
