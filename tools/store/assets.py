"""Make the Connect IQ store page's images (ROADMAP store-images).

    py tools/store/assets.py                          # writes tools/store/assets/
    py tools/store/assets.py --approved <folder>      # take the screens from another folder

It writes the store icon (500 x 500), the banner (1440 x 720, no text, so one version serves
every language) and five square screenshots, all from the approved screens in
tools/screens/approved/ and the launcher icon's drawing (launcher_icon.py). Limits are the
store form's: icon 300 KB, banner about 2 MB, screenshots 150 KB each. test_store_assets.py
checks them.

Everything the page shows is set in the constants below: the icon's background colour, the
banner's two screens and the five screenshots. Stdlib only, like hero.py.
"""

import argparse
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "screens"))
sys.path.insert(0, HERE)
import launcher_icon  # noqa: E402
import png  # noqa: E402

REPO = os.path.dirname(os.path.dirname(HERE))
APPROVED = os.path.join(REPO, "tools", "screens", "approved")
OUT = os.path.join(HERE, "assets")

# Store icon: 500 px, 10 px padding, a solid colour that isn't black.
ICON_BACKGROUND = (20, 15, 38)
# The five screenshots, in the order the page shows them: (file, approved screen, shape). A
# "card" is the glance cut out of its frame and centred; a "face" is the whole round screen.
SCREENSHOTS = [
    ("1-glance", "midweek-glance", "card"),
    ("2-week", "midweek-week", "face"),
    ("3-day", "tocheck-day", "face"),
    ("4-check-question", "tocheck-question", "face"),
    ("5-goal-reached", "goal-week", "face"),
]
# The banner: the glance on the left, the week on the right.
BANNER_LEFT = ("midweek-glance", "card")
BANNER_RIGHT = ("midweek-week", "face")

# Where the glance's drawn area sits in its 390 px frame (x, y, width, height): every approved
# glance draws inside x 29-366, y 16-139.
CARD = (24, 10, 348, 136)

BANNER = (1440, 720)
WATCH_CENTRES = ((380, 360), (1060, 360))
SCREEN_RADIUS = 222   # the round screen, in banner pixels
BEZEL = 40            # the casing around it
RIM = 12              # the lit edge at the casing's outer side
STRAP_HALF_WIDTH = 92
SKY = ((34, 24, 62), (10, 14, 38))                  # the backdrop, top-left to bottom-right
GLOWS = (((255, 79, 163), 0.24), ((59, 168, 255), 0.22))  # behind the left and the right watch


def _clamp(v, low=0.0, high=1.0):
    return min(max(v, low), high)


def _mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def _load(approved_dir, name):
    path = os.path.join(approved_dir, name + ".png")
    if not os.path.exists(path):
        raise FileNotFoundError(f"{name} isn't in {approved_dir}; update the screen lists in tools/store/assets.py")
    return png.read_png(path)


def screen(approved_dir, name, shape):
    """An approved screen as a 390 px square of RGB. A card is centred on black."""
    size, _, pixels = _load(approved_dir, name)
    if shape == "face":
        return size, pixels
    x0, y0, width, height = CARD
    out = bytearray(size * size * 3)
    left, top = (size - width) // 2, (size - height) // 2
    for y in range(height):
        src = ((y0 + y) * size + x0) * 3
        dst = ((top + y) * size + left) * 3
        out[dst:dst + width * 3] = pixels[src:src + width * 3]
    return size, bytes(out)


def _sample(size, pixels, x, y):
    """Bilinear sample at (x, y) in pixel units."""
    x = _clamp(x - 0.5, 0, size - 1.001)
    y = _clamp(y - 0.5, 0, size - 1.001)
    ix, iy = int(x), int(y)
    fx, fy = x - ix, y - iy
    i = (iy * size + ix) * 3
    j = i + size * 3
    return tuple(
        (pixels[i + c] * (1 - fx) + pixels[i + 3 + c] * fx) * (1 - fy)
        + (pixels[j + c] * (1 - fx) + pixels[j + 3 + c] * fx) * fy
        for c in range(3))


def _cover(distance):
    """Anti-aliased coverage for a signed distance in pixels (positive inside)."""
    return _clamp(distance + 0.5)


def banner(approved_dir=APPROVED):
    """The banner as (width, height, RGB pixels)."""
    width, height = BANNER
    faces = [screen(approved_dir, *BANNER_LEFT), screen(approved_dir, *BANNER_RIGHT)]
    out = bytearray(width * height * 3)
    outer = SCREEN_RADIUS + BEZEL
    for y in range(height):
        for x in range(width):
            # The backdrop: a diagonal blend, with a soft glow behind each watch.
            t = (x / width + y / height) / 2
            colour = _mix(SKY[0], SKY[1], t)
            for (cx, cy), (glow, strength) in zip(WATCH_CENTRES, GLOWS):
                d = math.hypot(x - cx, y - cy)
                k = strength * _clamp(1 - d / 520) ** 2
                colour = _mix(colour, glow, k)
            # The shadow each watch casts.
            for cx, cy in WATCH_CENTRES:
                d = math.hypot(x - cx, y - cy - 22)
                colour = _mix(colour, (0, 0, 0), 0.45 * _clamp((outer + 46 - d) / 70))
            i = (y * width + x) * 3
            out[i:i + 3] = bytes(round(v) for v in colour)

    def paint(x, y, colour, cover):
        if cover <= 0:
            return
        i = (y * width + x) * 3
        for c in range(3):
            out[i + c] = round(out[i + c] * (1 - cover) + colour[c] * cover)

    for (cx, cy), (size, pixels) in zip(WATCH_CENTRES, faces):
        scale = 2 * SCREEN_RADIUS / size
        for y in range(height):
            # The strap runs off the banner above and below the casing.
            for x in range(cx - STRAP_HALF_WIDTH - 2, cx + STRAP_HALF_WIDTH + 3):
                across = abs(x + 0.5 - cx)
                shade = 0.5 + 0.5 * math.cos(across / STRAP_HALF_WIDTH * math.pi / 2)
                paint(x, y, _mix((28, 28, 36), (58, 58, 70), shade),
                      _cover(STRAP_HALF_WIDTH - across))
        # The button on the right-hand edge: a rounded box, 20 wide and 68 tall.
        for y in range(cy - 36, cy + 37):
            for x in range(cx + outer - 8, cx + outer + 16):
                qx = abs(x + 0.5 - (cx + outer + 4)) - 2
                qy = abs(y + 0.5 - cy) - 26
                inside = 8 - (math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0))
                paint(x, y, (78, 78, 92), _cover(inside))
        # The casing, its rim light, and the round screen.
        for y in range(cy - outer - 2, cy + outer + 3):
            for x in range(cx - outer - 2, cx + outer + 3):
                dx, dy = x + 0.5 - cx, y + 0.5 - cy
                r = math.hypot(dx, dy)
                if r > outer + 1:
                    continue
                light = _clamp((-dx - dy) / (2 * outer) * 0.5 + 0.5)
                paint(x, y, _mix((46, 46, 56), (126, 126, 142), light), _cover(outer - r))
                paint(x, y, _mix((20, 20, 26), (36, 36, 44), light), _cover(outer - RIM - r))
                if r < SCREEN_RADIUS + 3:
                    paint(x, y, (6, 6, 8), _cover(SCREEN_RADIUS + 3 - r))
                if r < SCREEN_RADIUS + 1:
                    sr, sg, sb = _sample(size, pixels, dx / scale + size / 2, dy / scale + size / 2)
                    paint(x, y, (sr, sg, sb), _cover(SCREEN_RADIUS - r))
    return width, height, bytes(out)


def _write(path, image, filtered=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    png.write_png(path, *image, filtered=filtered)
    print(f"{os.path.basename(path)}: {image[0]} x {image[1]}, {os.path.getsize(path) // 1024} KB")


def build(out_dir=OUT, approved_dir=APPROVED):
    """Writes every image into out_dir and returns the paths."""
    paths = {"icon": os.path.join(out_dir, "icon.png"), "banner": os.path.join(out_dir, "banner.png")}
    _write(paths["icon"], launcher_icon.store_icon(500, 10, ICON_BACKGROUND), filtered=True)
    _write(paths["banner"], banner(approved_dir), filtered=True)
    for file, name, shape in SCREENSHOTS:
        size, pixels = screen(approved_dir, name, shape)
        paths[file] = os.path.join(out_dir, f"screenshot-{file}.png")
        _write(paths[file], (size, size, pixels), filtered=True)
    return paths


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--approved", default=APPROVED, help="folder of approved screens")
    parser.add_argument("--out", default=OUT, help="folder to write into")
    args = parser.parse_args(argv)
    build(args.out, args.approved)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
