"""Capture the friends' kit installer's screens (ROADMAP #042), for review and for the how-to.

    py tools/kit/capture_screens.py [--out DIR] [screen ...]

Runs install.ps1 -Show <screen> for each screen (default: ready, installing, done and problems
1 to 10), reads its window as tools/screens/screen.py reads the simulator's, and writes
<out>/installer-<screen>.png. The default out is tools/kit/howto/, which Build-Kit embeds in
How to install.html. Windows only, stdlib only.
"""

import argparse
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "screens"))
import png  # noqa: E402
import screen  # noqa: E402

SCREENS = ["ready", "installing", "done"] + [str(n) for n in range(1, 11)]
CREATE_NO_WINDOW = 0x08000000


def drawn_size(pixels, width, height):
    """The width and height of the part that isn't black, from the top left."""
    used_w = used_h = 1
    for y in range(height):
        row = pixels[y * width * 3:(y + 1) * width * 3]
        stripped = row.rstrip(b"\0")
        if stripped:
            used_h = y + 1
            used_w = max(used_w, (len(stripped) + 2) // 3)
    return used_w, used_h


def capture(name, out):
    proc = subprocess.Popen(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                             os.path.join(HERE, "install.ps1"), "-Show", name], creationflags=CREATE_NO_WINDOW)
    try:
        window = screen.WindowCapture(proc.pid)
        # The window is drawn a moment after it appears.
        time.sleep(1.0)
        width, height = window.width, window.height
        pixels = window.read(0, 0, width, height)
        # Windows draws a window that isn't DPI-aware at its own size in the top left of the
        # capture, black beyond it: keep only the drawn part.
        used_w, used_h = drawn_size(pixels, width, height)
        rows = [pixels[y * width * 3:(y * width + used_w) * 3] for y in range(used_h)]
        path = os.path.join(out, f"installer-{name}.png")
        png.write_png(path, used_w, used_h, b"".join(rows))
        return path
    finally:
        proc.kill()
        proc.wait()


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default=os.path.join(HERE, "howto"))
    parser.add_argument("screens", nargs="*", default=SCREENS)
    args = parser.parse_args(argv)
    os.makedirs(args.out, exist_ok=True)
    for name in args.screens:
        print(capture(name, args.out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
