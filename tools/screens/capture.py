"""Capture the glance app's screens from the simulator (ROADMAP #041).

    python3 tools/screens/capture.py <screens.prg> [--out DIR] [--device vivoactive5]

Runs inside the simulator image (tools/ci/monkeyc.sh glance does, with SCREENS=1), with Xvfb
on $DISPLAY writing its framebuffer to $SCREENS_FBDIR. It runs the screens build twice, as an
app and then as a glance (the simulator only switches between them when it restarts), and at
each SCREEN line the build prints it crops the watch face out of the framebuffer into
<out>/<state>-<screen>.png. <out>/screens.csv lists them with the memory each one used.
tools/screens/compare.py checks them; tools/screens/ScreenTour.mc says what they show.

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
SIM_INI = os.path.expanduser("~/.Garmin/ConnectIQ/simulator.ini")
# The calibration screen's colour (ScreenTour.mc), which nothing else on the window uses.
CALIBRATION = (0xFF, 0x00, 0xFF)
# How long a screen must stay the same before it's taken, and the longest to wait for that. A
# screen still changing after that is reported, not saved: a frame caught mid-draw would only
# be a puzzling CHANGED, or worse, an approved image of half a screen (ROADMAP #045).
SETTLE_S = 0.04
SETTLE_MAX_S = 1.5


def start_simulator(glance):
    """(Re)starts the simulator, as a glance or as an app: a setting it reads at start."""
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
    subprocess.Popen(["simulator"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    deadline = time.monotonic() + 30
    while not listening(1234):
        if time.monotonic() > deadline:
            raise RuntimeError("the simulator didn't start")
        time.sleep(0.05)


def listening(port):
    with open("/proc/net/tcp", encoding="ascii") as f:
        rows = f.read().splitlines()[1:]
    return any(row.split()[1].endswith(f":{port:04X}") and row.split()[3] == "0A" for row in rows)


def find_face(fb):
    """The watch face's box and mask, from the calibration screen: (x, y, size, mask)."""
    width, height = min(fb.width, 800), min(fb.height, 1000)
    pixels = fb.read(0, 0, width, height)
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
    face = fb.read(x, y, size, size)
    mask = bytes(1 if face[i:i + 3] == target else 0 for i in range(0, len(face), 3))
    return x, y, size, mask


def grab(fb, face, settle_max_s=SETTLE_MAX_S):
    """The face once it has stopped changing, with everything outside the screen black, or
    None if it was still changing after settle_max_s."""
    x, y, size, mask = face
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


def run_tour(prg, device, glance, fb, face, out, rows, problems):
    """One launch of the screens build. Returns the face box, found on the app run."""
    def on_text(text):
        nonlocal face
        if text == "CALIBRATE":
            time.sleep(SETTLE_S)
            face = find_face(fb)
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
        elif text.startswith(("SUMMARY,", "MISMATCH")):
            problems.append(text)
        elif text.startswith("SCREENS,"):
            if not text.endswith(",done"):
                problems.append(text)
            return glance  # the glance never ends by itself
        return False

    for _ in range(3):
        start_simulator(glance)
        status = simrun.run(prg, device, simrun.app_id(MANIFEST), timeout=30, on_text=on_text,
                            start_timeout=3)
        if status != simrun.NOT_STARTED:
            break
    if status != 0:
        problems.append(f"the {'glance' if glance else 'app'} tour didn't finish")
    return face


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("prg")
    parser.add_argument("--device", default="vivoactive5")
    parser.add_argument("--out", default=DEFAULT_OUT)
    args = parser.parse_args(argv)
    started = time.monotonic()
    os.makedirs(args.out, exist_ok=True)
    for name in os.listdir(args.out):
        if name.endswith((".png", ".csv")):
            os.remove(os.path.join(args.out, name))
    fb = png.Xwd(os.path.join(os.environ.get("SCREENS_FBDIR", "/tmp/fb"), "Xvfb_screen0"))
    rows, problems = [], []
    face = run_tour(args.prg, args.device, False, fb, None, args.out, rows, problems)
    run_tour(args.prg, args.device, True, fb, face, args.out, rows, problems)
    with open(os.path.join(args.out, "screens.csv"), "w", newline="", encoding="utf-8") as f:
        csv.writer(f).writerows([["state", "screen", "used"]] + rows)
    for problem in problems:
        print(f"PROBLEM,{problem}")
    print(f"capture: {len(rows)} screens in {time.monotonic() - started:.1f} s", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
