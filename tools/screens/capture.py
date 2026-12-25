"""Capture the glance app's screens from the simulator (ROADMAP #041).

    python3 tools/screens/capture.py <screens.prg> [--out DIR] [--device vivoactive5]

Runs inside the simulator image (tools/ci/monkeyc.sh glance does, with SCREENS=1), with Xvfb
on $DISPLAY writing its framebuffer to $SCREENS_FBDIR. It runs the screens build twice, as an
app and then as a glance (the simulator only switches between them when it restarts), and at
each SCREEN line the build prints it crops the watch face out of the framebuffer into
<out>/<state>-<screen>.png. <out>/screens.csv lists them with the memory each one used.
tools/screens/compare.py checks them; tools/screens/StandardTour.mc says what they show.

It also runs on Windows, to look at other watch models by hand (ROADMAP #042): Sim.cmd screens
-Project glance -Device fenix7x builds the screens build and calls it. There it restarts the
Windows simulator and reads its window instead of a framebuffer (screen.WindowCapture), so the
crops are as the simulator draws them, not CI's. CI compares one watch per screen type
(compare.py's SETS, store-screens), from its own Linux captures.

With --catalogue it captures the screen catalogue instead (screen-catalogue, run by
tools/ci/catalogue.sh): the app run's SUMMARY lines become <out>/summaries.txt rather than
problems, --rebuild's command then rebuilds with them for the glance run, and the build's DAYS,
PAST and NOTIFY lines go to <out>/figures.txt for the page.

Stdlib only, like the other CI scripts.
"""

import argparse
import csv
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "ci"))
import png  # noqa: E402
import simrun  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MANIFEST = os.path.join(REPO, "apps", "glance", "manifest.xml")
DEFAULT_OUT = os.path.join(REPO, "tools", "screens", "bin", "new")
WINDOWS = os.name == "nt"
if WINDOWS:
    SIM_INI = os.path.join(os.environ.get("APPDATA", ""), "Garmin", "ConnectIQ", "simulator.ini")
else:
    SIM_INI = os.path.expanduser("~/.Garmin/ConnectIQ/simulator.ini")
# The Windows simulator's window, once start_simulator has started it.
_window = None
# The calibration screen's colour (ScreenTour.mc), which nothing else on the window uses.
CALIBRATION = (0xFF, 0x00, 0xFF)
# Some watches' pictures lie over the screen like glass and turn that into fd01fd.
NEARLY = bytes(0 if v < 6 else 255 if v > 249 else v for v in range(256))
# How long a screen must stay the same before it's taken, and the longest to wait for that. A
# screen still changing after that is reported, not saved: a frame caught mid-draw would only
# be a puzzling CHANGED, or worse, an approved image of half a screen (ROADMAP #045).
SETTLE_S = 0.04
SETTLE_MAX_S = 1.5
# The Windows simulator shows a screen in its window some time after the app has drawn it, so
# without a wait every capture there was the screen before (found 23 Oct). The tour holds each
# screen for one 250 ms tick after printing it (ScreenTour.mc).
WINDOWS_WAIT_S = 0.2
# How long one launch may take. The catalogue shows about 60 screens at 0.75 s each.
TOUR_TIMEOUT_S = 30
CATALOGUE_TIMEOUT_S = 180
# What the catalogue build prints about each state, for the page (CatalogueTour.mc).
FIGURE_LINES = ("DAYS,", "PAST,", "NOTIFY,")


def start_simulator(glance):
    """(Re)starts the simulator, as a glance or as an app: a setting it reads at start."""
    global _window
    if WINDOWS:
        subprocess.run(["taskkill", "/F", "/IM", "simulator.exe"], capture_output=True, check=False)
        while "simulator.exe" in subprocess.run(["tasklist", "/FI", "IMAGENAME eq simulator.exe"],
                                                capture_output=True, text=True).stdout.lower():
            time.sleep(0.1)
    else:
        subprocess.run(["pkill", "-x", "simulator"], check=False)
        while subprocess.run(["pgrep", "-x", "simulator"], capture_output=True).returncode == 0:
            time.sleep(0.05)
    lines = []
    if os.path.exists(SIM_INI):
        with open(SIM_INI, encoding="utf-8") as f:
            lines = [line for line in f.read().splitlines() if not line.startswith("Glance=")]
    os.makedirs(os.path.dirname(SIM_INI), exist_ok=True)
    with open(SIM_INI, "w", encoding="utf-8") as f:
        f.write("\n".join(lines + [f"Glance={1 if glance else 0}"]) + "\n")
    command = [os.path.join(simrun.sdk_bin(), "simulator.exe")] if WINDOWS else ["simulator"]
    sim = subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    deadline = time.monotonic() + 30
    while not listening(1234):
        if time.monotonic() > deadline:
            raise RuntimeError("the simulator didn't start")
        time.sleep(0.05)
    if WINDOWS:
        import screen
        _window = screen.WindowCapture(sim.pid)


def listening(port):
    # Read from the socket table, never by connecting: the port is the simulator's shell
    # connection, and a probe that connects and drops could upset the run that follows.
    if WINDOWS:
        rows = subprocess.run(["netstat", "-an", "-p", "TCP"], capture_output=True, text=True).stdout.splitlines()
        return any(len(row.split()) >= 4 and row.split()[1].endswith(f":{port}") and row.split()[3] == "LISTENING"
                   for row in rows)
    with open("/proc/net/tcp", encoding="ascii") as f:
        rows = f.read().splitlines()[1:]
    return any(row.split()[1].endswith(f":{port:04X}") and row.split()[3] == "0A" for row in rows)


class CurrentWindow:
    """The framebuffer on Windows: whichever simulator window start_simulator last started,
    since each restart makes a new one."""

    @property
    def width(self):
        return _window.width

    @property
    def height(self):
        return _window.height

    def read(self, x, y, width, height):
        return _window.read(x, y, width, height)


def find_face(fb):
    """The watch face's box and mask, from the calibration screen: (x, y, size, mask)."""
    width, height = min(fb.width, 1600), min(fb.height, 1600)
    pixels = fb.read(0, 0, width, height).translate(NEARLY)
    target = bytes(CALIBRATION)
    xs, ys = [], []
    for y in range(height):
        row = pixels[y * width * 3:(y + 1) * width * 3]
        first = row.find(target)
        while first >= 0 and first % 3:
            first = row.find(target, first + 1)
        if first < 0:
            continue
        last = row.rfind(target)
        while last >= 0 and last % 3:
            last = row.rfind(target, 0, last)
        ys.append(y)
        xs += [first // 3, last // 3]
    if not ys:
        raise RuntimeError("no calibration screen in the framebuffer")
    x, y = min(xs), min(ys)
    size = max(max(xs) - x, max(ys) - y) + 1
    face = fb.read(x, y, size, size).translate(NEARLY)
    mask = bytes(1 if face[i:i + 3] == target else 0 for i in range(0, len(face), 3))
    return x, y, size, mask


def settled_face(fb):
    """find_face once it has stopped changing: a slow watch is still painting the first screen
    when it says it's there, and half of it gave a tiny face (the Instinct 3's, 25 Dec)."""
    deadline = time.monotonic() + SETTLE_MAX_S
    face = None
    while True:
        try:
            found = find_face(fb)
        except RuntimeError:
            if time.monotonic() > deadline:
                raise
            found = None
        if found is not None and (found == face or time.monotonic() > deadline):
            return found
        face = found
        time.sleep(SETTLE_S * 2)


def grab(fb, face, settle_max_s=SETTLE_MAX_S):
    """The face once it has stopped changing, with everything outside the screen black, or
    None if it was still changing after settle_max_s."""
    x, y, size, mask = face
    if WINDOWS:
        time.sleep(WINDOWS_WAIT_S)
    previous = None
    deadline = time.monotonic() + settle_max_s
    while True:
        pixels = fb.read(x, y, size, size)
        if pixels == previous:
            break
        if time.monotonic() > deadline:
            return None
        previous = pixels
        time.sleep(SETTLE_S)
    out = bytearray(pixels)
    for i, inside in enumerate(mask):
        if not inside:
            out[i * 3:i * 3 + 3] = b"\0\0\0"
    return bytes(out)


def run_tour(prg, device, glance, fb, face, out, rows, problems, catalogue=None, manifest=MANIFEST):
    """One launch of the screens build. Returns the face box, found on the app run. catalogue
    is a dict of the catalogue's line lists ("summaries", "figures"), when capturing one."""
    def on_text(text):
        nonlocal face
        if text == "CALIBRATE":
            time.sleep(WINDOWS_WAIT_S if WINDOWS else SETTLE_S)
            face = settled_face(fb)
        elif text.startswith("SCREEN,"):
            _, state, screen, used = text.split(",")
            if face is None:
                problems.append(f"{state}-{screen}: no calibration before it")
                return False
            name = f"{state}-{screen}"
            pixels = grab(fb, face)
            if pixels is None:
                problems.append(f"{name}: still changing after {SETTLE_MAX_S} s, not captured")
                return False
            png.write_png(os.path.join(out, name + ".png"), face[2], face[2], pixels)
            rows.append([state, screen, used])
        elif catalogue is not None and text.startswith("SUMMARY,"):
            catalogue["summaries"].append(text)
        elif catalogue is not None and text.startswith(FIGURE_LINES):
            catalogue["figures"].append(text)
        elif text.startswith(("SUMMARY,", "MISMATCH")):
            problems.append(text)
        elif text.startswith("SCREENS,"):
            # The catalogue's first build has no summaries yet, so they always differ.
            if not text.endswith(",done") and not (catalogue is not None and text.endswith("summaries differ")):
                problems.append(text)
            return glance  # the glance never ends by itself
        return False

    for _ in range(3):
        start_simulator(glance)
        status = simrun.run(prg, device, simrun.app_id(manifest), timeout=TOUR_TIMEOUT_S if catalogue is None else CATALOGUE_TIMEOUT_S,
                            on_text=on_text,
                            start_timeout=3)
        if status != simrun.NOT_STARTED:
            break
    if status != 0:
        problems.append(f"the {'glance' if glance else 'app'} tour didn't finish")
    return face


def write_lines(path, lines):
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("".join(line + "\n" for line in lines))


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("prg")
    parser.add_argument("--device", default="vivoactive5")
    parser.add_argument("--out", default=DEFAULT_OUT)
    parser.add_argument("--manifest", default=MANIFEST, help="the app's manifest.xml, for its id")
    parser.add_argument("--catalogue", action="store_true", help="capture the screen catalogue")
    parser.add_argument("--rebuild", help="with --catalogue: the command that rebuilds with the summaries")
    args = parser.parse_args(argv)
    started = time.monotonic()
    os.makedirs(args.out, exist_ok=True)
    for name in os.listdir(args.out):
        if name.endswith((".png", ".csv", ".txt")):
            os.remove(os.path.join(args.out, name))
    if WINDOWS:
        fb = CurrentWindow()
    else:
        fb = png.Xwd(os.path.join(os.environ.get("SCREENS_FBDIR", "/tmp/fb"), "Xvfb_screen0"))
    rows, problems = [], []
    catalogue = {"summaries": [], "figures": []} if args.catalogue else None
    face = run_tour(args.prg, args.device, False, fb, None, args.out, rows, problems, catalogue, args.manifest)
    if catalogue is not None:
        write_lines(os.path.join(args.out, "summaries.txt"), catalogue["summaries"])
        write_lines(os.path.join(args.out, "figures.txt"), catalogue["figures"])
        if args.rebuild and subprocess.run(args.rebuild, shell=True, check=False).returncode != 0:
            problems.append("the rebuild for the glance run failed")
    run_tour(args.prg, args.device, True, fb, face, args.out, rows, problems, catalogue, args.manifest)
    with open(os.path.join(args.out, "screens.csv"), "w", newline="", encoding="utf-8") as f:
        csv.writer(f).writerows([["state", "screen", "used"]] + rows)
    for problem in problems:
        print(f"PROBLEM,{problem}")
    print(f"capture: {len(rows)} screens in {time.monotonic() - started:.1f} s", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
