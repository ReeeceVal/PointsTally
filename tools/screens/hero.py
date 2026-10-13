"""Build the README's hero strip from the approved screens (ROADMAP #023).

    python3 tools/screens/hero.py           # writes docs/images/readme-hero.png
    python3 tools/screens/hero.py --check   # exit 1 when the committed one is stale

The strip is the glance, the week, a day and the check question, side by side, cut from
tools/screens/approved/. The glance is a rounded card and each app screen a round face, with
transparent corners so it reads on GitHub's light and dark themes. approve.py rebuilds it after
approving a UI change, and repo_checks.py fails when the committed image no longer matches the
approved screens, so the README never shows an old UI.

The check compares pixels, not file bytes, so a different zlib can't make it fail.
Stdlib only, like the other CI scripts.
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
APPROVED = os.path.join(HERE, "approved")
HERO = os.path.join(REPO, "docs", "images", "readme-hero.png")
HERO_REL = "docs/images/readme-hero.png"

# (approved screen, shape). A "card" is the glance cut out of its 390 px frame; a "face" is
# the whole round screen.
SCREENS = [
    ("midweek-glance", "card"),
    ("midweek-week", "face"),
    ("tocheck-day", "face"),
    ("tocheck-question", "face"),
]
# The glance's drawn area in its frame, with a margin (x, y, width, height). Every approved
# glance draws inside x 29-366, y 16-139.
CARD = (16, 4, 362, 148)
CARD_RADIUS = 24
GAP = 32
# Edge pixels are anti-aliased by sampling SAMPLES x SAMPLES points inside them.
SAMPLES = 4


def _circle_distance(size):
    r = size / 2
    return lambda x, y: r - ((x - r) ** 2 + (y - r) ** 2) ** 0.5


def _rounded_rect_distance(width, height, radius):
    def distance(x, y):
        # How far inside the rounded rectangle (x, y) is; negative outside.
        qx = abs(x - width / 2) - (width / 2 - radius)
        qy = abs(y - height / 2) - (height / 2 - radius)
        outside = (max(qx, 0) ** 2 + max(qy, 0) ** 2) ** 0.5
        return radius - outside - min(max(qx, qy), 0)
    return distance


def _coverage(distance, x, y):
    """How much of pixel (x, y) is inside the shape, 0-255."""
    d = distance(x + 0.5, y + 0.5)
    if d >= 1:
        return 255
    if d <= -1:
        return 0
    step = 1 / SAMPLES
    inside = sum(distance(x + (i + 0.5) * step, y + (j + 0.5) * step) > 0
                 for i in range(SAMPLES) for j in range(SAMPLES))
    return round(255 * inside / (SAMPLES * SAMPLES))


def _masked(width, height, pixels, distance):
    """RGB pixels to RGBA rows, with the alpha from the shape."""
    rows = []
    for y in range(height):
        row = bytearray(width * 4)
        source = pixels[y * width * 3:(y + 1) * width * 3]
        for channel in range(3):
            row[channel::4] = source[channel::3]
        row[3::4] = bytes(_coverage(distance, x, y) for x in range(width))
        rows.append(bytes(row))
    return rows


def _tile(name, shape, approved_dir):
    path = os.path.join(approved_dir, name + ".png")
    if not os.path.exists(path):
        raise FileNotFoundError(
            f"the README hero uses {name}, which isn't in tools/screens/approved/; "
            "update SCREENS in tools/screens/hero.py")
    size, height, pixels = png.read_png(path)
    if shape == "face":
        return size, height, _masked(size, height, pixels, _circle_distance(size))
    x0, y0, width, card_height = CARD
    cut = b"".join(pixels[((y0 + y) * size + x0) * 3:((y0 + y) * size + x0 + width) * 3]
                   for y in range(card_height))
    return width, card_height, _masked(width, card_height, cut,
                                       _rounded_rect_distance(width, card_height, CARD_RADIUS))


def build(approved_dir=APPROVED):
    """The hero as (width, height, RGBA pixels). Each tile is centred vertically."""
    tiles = [_tile(name, shape, approved_dir) for name, shape in SCREENS]
    height = max(h for _, h, _ in tiles)
    width = sum(w for w, _, _ in tiles) + GAP * (len(tiles) - 1)
    out = bytearray(width * height * 4)
    x = 0
    for w, h, rows in tiles:
        top = (height - h) // 2
        for y, row in enumerate(rows):
            start = ((top + y) * width + x) * 4
            out[start:start + w * 4] = row
        x += w + GAP
    return width, height, bytes(out)


def stale(approved_dir=APPROVED, hero=HERO):
    """The problem with the committed hero, or None when it matches the approved screens."""
    try:
        expected = build(approved_dir)
    except FileNotFoundError as e:
        return str(e)
    if not os.path.exists(hero):
        return f"{HERO_REL} is missing; run python3 tools/screens/hero.py"
    if png.read_png(hero, alpha=True) != expected:
        return f"{HERO_REL} is stale; run python3 tools/screens/hero.py and commit it"
    return None


def write(approved_dir=APPROVED, hero=HERO):
    """Rebuilds the hero. True when the file changed."""
    image = build(approved_dir)
    if os.path.exists(hero) and png.read_png(hero, alpha=True) == image:
        return False
    os.makedirs(os.path.dirname(hero), exist_ok=True)
    png.write_png(hero, *image, alpha=True)
    return True


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="fail when the committed hero is stale")
    args = parser.parse_args(argv)
    if args.check:
        problem = stale()
        print(problem or f"{HERO_REL} is up to date")
        return 1 if problem else 0
    print(f"{HERO_REL} {'updated' if write() else 'unchanged'}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
