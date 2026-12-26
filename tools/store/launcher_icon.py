"""Draw PointTally's launcher icon: a tally-mark ring (ROADMAP store-images).

    py tools/store/launcher_icon.py            # says whether the launcher icons match this drawing
    py tools/store/launcher_icon.py --write    # rewrites the launcher icons in apps/glance
    py tools/store/launcher_icon.py --dev      # rewrites only the dev build's badged copies
    py tools/store/launcher_icon.py --beta     # rewrites only the store beta's badged copies, Weekly Points' too

The icon is a ring that fills from the top (pink, then purple, then blue) with an arrowhead at
its end, and four tally bars struck through by a diagonal. The shapes below are measured from
the 56 px icon the watch shows (design space 56 x 56), since no larger original exists. They
are drawn here at any size, so the 500 px store icon (tools/store/assets.py) and the watch
icons come from one drawing.

The dev build's icons (dev-channel, docs/CHANNELS.md) are the watch's launcher icons, as they
are on disk, with an orange DEV badge in the bottom-right corner, in apps/glance/channel/dev/<size>/.
The store's icons never carry it: they come from draw() and store_icon(), which know nothing of
the badge. --dev rewrites only the badged copies.

The store beta's icons (beta-badge) are the same with a green BETA badge, in
apps/glance/channel/beta/<size>/. No repo build uses them: Build-Store.cmd -Beta swaps them in for
the dev ones in its copy of the jungle. --beta rewrites only those.

Edges are anti-aliased from each shape's signed distance, so no image library is needed.
"""

import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "screens"))
import png  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GLANCE = os.path.join(REPO, "apps", "glance")
# The icon files the watch uses, by pixel size.
LAUNCHER_ICONS = {
    56: os.path.join(GLANCE, "resources", "drawables", "launcher_icon.png"),
    54: os.path.join(GLANCE, "icons", "54", "launcher_icon.png"),
    40: os.path.join(GLANCE, "icons", "40", "launcher_icon.png"),
}
# The dev build's badged copies, by the same sizes (dev-channel).
DEV_ICONS = {size: os.path.join(GLANCE, "channel", "dev", str(size), "launcher_icon.png") for size in LAUNCHER_ICONS}
# The store beta's badged copies (beta-badge).
BETA_ICONS = {size: os.path.join(GLANCE, "channel", "beta", str(size), "launcher_icon.png") for size in LAUNCHER_ICONS}
# Weekly Points' badged copies in the sizes only it needs (#022); it takes the rest from BETA_ICONS.
WEEKLY_ICONS = {size: os.path.join(REPO, "apps", "weekly", "icons", str(size), "launcher_icon.png")
                for size in (38, 60, 61, 65, 70)}
# The sizes only the older watches need (weekly-widget), plain: that listing is public.
WIDGET_ICONS = {size: os.path.join(REPO, "apps", "weekly-widget", "icons", str(size), "launcher_icon.png")
                for size in (30, 35, 36, 60)}
# The vivoactive 3's icon isn't square: the 33 pixel one with empty sides.
WIDE_ICON = os.path.join(REPO, "apps", "weekly-widget", "icons", "40x33", "launcher_icon.png")

DESIGN = 56.0
CENTRE = 28.0
RADIUS = 22.75
HALF_WIDTH = 3.25
# The ring's bounding box in design space (the arrowhead's corner sticks out on the left).
BOUNDS = (0.5, 2.0, 54.0, 54.0)

PINK = (255, 79, 163)
PURPLE = (164, 92, 254)
BLUE = (59, 168, 255)
REST = (43, 35, 64)
# Ring colour by clockwise degrees from the top.
RING_STOPS = [(0, PINK), (150, PURPLE), (285, BLUE)]
RING_END = 285
REST_START = 288
ARROW = [(6.7, 15.8), (0.5, 23.7), (11.6, 24.9)]
BAR_X = (20.6, 24.8, 29.0, 33.2)
BAR_TOP, BAR_BOTTOM, BAR_RADIUS = 20.3, 35.7, 1.1
DIAGONAL = ((17.2, 31.9), (38.0, 23.4))
TALLY_X = (17.0, 38.5)


def _mix(a, b, t):
    t = min(max(t, 0.0), 1.0)
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def _ring_colour(degrees):
    if degrees > 330:  # the round cap before the start, at the top
        degrees = 0
    degrees = min(degrees, RING_END)
    for (d0, c0), (d1, c1) in zip(RING_STOPS, RING_STOPS[1:]):
        if degrees <= d1:
            return _mix(c0, c1, (degrees - d0) / (d1 - d0))
    return RING_STOPS[-1][1]


def _tally_colour(x):
    return _mix(PINK, BLUE, (x - TALLY_X[0]) / (TALLY_X[1] - TALLY_X[0]))


def _clockwise_degrees(x, y):
    return math.degrees(math.atan2(x - CENTRE, CENTRE - y)) % 360


def _arc_segment(x, y, start, end):
    """Signed distance inside the ring between two clockwise angles (butt ends)."""
    r = math.hypot(x - CENTRE, y - CENTRE)
    d = HALF_WIDTH - abs(r - RADIUS)
    t = _clockwise_degrees(x, y)
    if start <= t <= end:
        along = min(t - start, end - t)
    else:
        along = -min((t - end) % 360, (start - t) % 360)
    return min(d, math.radians(along) * r)


def _capsule(x, y, a, b, radius):
    ax, ay = a
    bx, by = b
    vx, vy = bx - ax, by - ay
    t = ((x - ax) * vx + (y - ay) * vy) / (vx * vx + vy * vy)
    t = min(max(t, 0.0), 1.0)
    return radius - math.hypot(x - (ax + vx * t), y - (ay + vy * t))


def _triangle(x, y, corners):
    # Positive inside: the smallest distance to the three edges, signed by the winding.
    area = sum(corners[i][0] * corners[(i + 1) % 3][1] - corners[(i + 1) % 3][0] * corners[i][1]
               for i in range(3))
    sign = 1 if area > 0 else -1
    best = 1e9
    for i in range(3):
        (ax, ay), (bx, by) = corners[i], corners[(i + 1) % 3]
        length = math.hypot(bx - ax, by - ay)
        best = min(best, sign * ((bx - ax) * (y - ay) - (by - ay) * (x - ax)) / length)
    return best


def _rest(x, y):
    return _arc_segment(x, y, REST_START, 360.0 - 1e-9)


def _ring(x, y):
    inside = _arc_segment(x, y, 0.0, RING_END)
    # The round cap where the ring starts, at the top.
    return max(inside, HALF_WIDTH - math.hypot(x - CENTRE, y - (CENTRE - RADIUS)))


def _shapes():
    """(signed distance, colour, bounding box) in drawing order; positive distance is inside."""
    pad = 1.0
    full = (0.0, 0.0, DESIGN, DESIGN)
    shapes = [
        (_rest, lambda x, y: REST, full),
        (_ring, lambda x, y: _ring_colour(_clockwise_degrees(x, y)), full),
        (lambda x, y: _triangle(x, y, ARROW), lambda x, y: BLUE,
         (0.5 - pad, 15.8 - pad, 11.6 + pad, 24.9 + pad)),
    ]
    for x0 in BAR_X:
        a, b = (x0, BAR_TOP + BAR_RADIUS), (x0, BAR_BOTTOM - BAR_RADIUS)
        shapes.append((lambda x, y, a=a, b=b: _capsule(x, y, a, b, BAR_RADIUS), lambda x, y: _tally_colour(x),
                       (x0 - BAR_RADIUS - pad, BAR_TOP - pad, x0 + BAR_RADIUS + pad, BAR_BOTTOM + pad)))
    a, b = DIAGONAL
    shapes.append((lambda x, y: _capsule(x, y, a, b, BAR_RADIUS), lambda x, y: _tally_colour(x),
                   (a[0] - BAR_RADIUS - pad, b[1] - BAR_RADIUS - pad, b[0] + BAR_RADIUS + pad, a[1] + BAR_RADIUS + pad)))
    return shapes


def _nearest(colour, choices):
    return min(choices, key=lambda c: sum((colour[i] - c[i]) ** 2 for i in range(3)))


def draw(size, background=None, scale=None, origin=None, flat=None):
    """The icon as (size, size, pixels): RGBA with a transparent background, or RGB over
    `background`. By default the 56 design units fill the canvas; `scale` (pixels per unit) and
    `origin` (the pixel where design point 0,0 lands) place it elsewhere, for padding.

    `flat` draws it in a few flat colours instead, for a small palette: a dict from the
    drawing's colours (PINK, PURPLE, BLUE, REST) to what to paint them. Each gradient pixel takes
    the nearest of those, and edges are hard (no anti-aliasing), so no other colour appears."""
    scale = scale or size / DESIGN
    ox, oy = origin or (0.0, 0.0)
    shapes = _shapes()
    channels = 3 if background else 4
    out = bytearray(size * size * channels)
    for py in range(size):
        y = (py + 0.5 - oy) / scale
        for px in range(size):
            x = (px + 0.5 - ox) / scale
            if background:
                r, g, b, a = (*background, 1.0)
            else:
                r = g = b = a = 0.0
            for distance, colour, (x0, y0, x1, y1) in shapes:
                if x < x0 or x > x1 or y < y0 or y > y1:
                    continue
                cover = distance(x, y) * scale + 0.5
                if cover <= 0 or (flat and cover < 0.5):
                    continue
                cover = 1.0 if flat else min(cover, 1.0)
                sr, sg, sb = flat[_nearest(colour(x, y), flat)] if flat else colour(x, y)
                total = cover + a * (1 - cover)
                r = (sr * cover + r * a * (1 - cover)) / total
                g = (sg * cover + g * a * (1 - cover)) / total
                b = (sb * cover + b * a * (1 - cover)) / total
                a = total
            i = (py * size + px) * channels
            out[i:i + 3] = bytes(min(255, round(v)) for v in (r, g, b))
            if channels == 4:
                out[i + 3] = round(a * 255)
    return size, size, bytes(out)


def store_icon(size=500, padding=10, background=(20, 15, 38)):
    """The store icon: the drawing's bounding box centred with `padding` pixels on its widest side."""
    x0, y0, x1, y1 = BOUNDS
    scale = (size - 2 * padding - 1) / max(x1 - x0, y1 - y0)  # 1 px for the anti-aliased edge
    origin = ((size - (x1 - x0) * scale) / 2 - x0 * scale, (size - (y1 - y0) * scale) / 2 - y0 * scale)
    return draw(size, background=background, scale=scale, origin=origin)


# The badge's letters, 3 x 5 pixels each ("#" is ink), drawn crisp at a whole-pixel scale.
DEV_LETTERS = [
    ["##.", "#.#", "#.#", "#.#", "##."],  # D
    ["###", "#..", "##.", "#..", "###"],  # E
    ["#.#", "#.#", "#.#", "#.#", ".#."],  # V
]
BETA_LETTERS = [
    ["##.", "#.#", "##.", "#.#", "##."],  # B
    DEV_LETTERS[1],                       # E
    ["###", ".#.", ".#.", ".#.", ".#."],  # T
    [".#.", "#.#", "###", "#.#", "#.#"],  # A
]
BADGE = (255, 138, 0)
# Green, in the fenix 7X's 64-colour MIP palette (steps of 85), so it shows there unchanged.
BETA_BADGE = (0, 170, 85)
BADGE_INK = (20, 15, 38)
# Each channel's badge: its letters and its colour.
BADGES = {"dev": (DEV_LETTERS, BADGE), "beta": (BETA_LETTERS, BETA_BADGE)}


def dev_badge_pixels(size):
    """{(x, y): (r, g, b)} for the DEV badge on a `size` icon (badge_pixels)."""
    return badge_pixels(size, "dev")


def badge_pixels(size, channel):
    """{(x, y): (r, g, b)} for a channel's badge on a `size` icon: a coloured box with rounded
    corners holding the letters, flush with the bottom-right corner. Letters are 1 px per dot on
    the 40 px icon and 2 px on the larger ones, so they stay readable on the watch."""
    letters, colour = BADGES[channel]
    k = 1 if size < 48 else 2
    pad = k + 1
    text_w, text_h = (len(letters) * 4 - 1) * k, 5 * k
    w, h = text_w + 2 * pad, text_h + 2 * pad
    x0, y0 = size - w, size - h
    pixels = {}
    for y in range(h):
        for x in range(w):
            if x in (0, w - 1) and y in (0, h - 1):
                continue  # rounded corners
            pixels[(x0 + x, y0 + y)] = colour
    for i, letter in enumerate(letters):
        for row, line in enumerate(letter):
            for col, dot in enumerate(line):
                if dot != "#":
                    continue
                for dy in range(k):
                    for dx in range(k):
                        pixels[(x0 + pad + (i * 4 + col) * k + dx, y0 + pad + row * k + dy)] = BADGE_INK
    return pixels


def draw_dev(size):
    """The dev build's icon: the launcher icon with the DEV badge (draw_badged)."""
    return draw_badged(size, "dev")


def draw_beta(size):
    """The store beta's icon: the launcher icon with the BETA badge (draw_badged)."""
    return draw_badged(size, "beta")


def draw_badged(size, channel):
    """A channel's icon: the watch's launcher icon of that size, as it is on disk (or drawn, in a
    size only Weekly Points has), with the channel's badge over its bottom-right corner (RGBA)."""
    file = LAUNCHER_ICONS.get(size)
    width, height, data = png.read_png(file, alpha=True) if file else draw(size)
    if (width, height) != (size, size):
        # The badge is placed for this size: on another, it would land in the wrong pixels.
        raise ValueError(f"{os.path.relpath(LAUNCHER_ICONS[size], REPO)} is {width} x {height} px, "
                         f"not {size} x {size}; redraw it at its size first")
    out = bytearray(data)
    for (x, y), colour in badge_pixels(size, channel).items():
        i = (y * width + x) * 4
        out[i:i + 4] = bytes((*colour, 255))
    return width, height, bytes(out)


def draw_wide(_size=None):
    """The vivoactive 3's 40 x 33 icon: the 33 pixel one, with empty sides."""
    side, height, data = draw(33)
    left, right = bytes(3 * 4), bytes(4 * 4)
    return 40, height, b"".join(left + data[y * side * 4:(y + 1) * side * 4] + right for y in range(height))


def icon_files():
    """(path, the drawing it should hold) for every launcher icon, the dev build's and the beta's too."""
    return ([(path, lambda size=size: draw(size)) for size, path in LAUNCHER_ICONS.items()] +
            [(path, lambda size=size: draw_dev(size)) for size, path in DEV_ICONS.items()] +
            [(path, lambda size=size: draw_beta(size)) for size, path in {**BETA_ICONS, **WEEKLY_ICONS}.items()] +
            [(path, lambda size=size: draw(size)) for size, path in WIDGET_ICONS.items()] +
            [(WIDE_ICON, draw_wide)])


def main(argv):
    badged = [(icons, drawing) for flag, icons, drawing in
              (("--dev", DEV_ICONS, draw_dev), ("--beta", {**BETA_ICONS, **WEEKLY_ICONS}, draw_beta))
              if flag in argv]
    for icons, drawing in badged:
        for size, path in icons.items():
            os.makedirs(os.path.dirname(path), exist_ok=True)
            png.write_png(path, *drawing(size), alpha=True)
            print(f"wrote {os.path.relpath(path, REPO)}")
    if badged:
        return 0
    if "--write" not in argv:
        for path, drawing in icon_files():
            same = os.path.exists(path) and png.read_png(path, alpha=True) == drawing()
            print(f"{os.path.relpath(path, REPO)}: {'same as' if same else 'differs from'} the drawing")
        print("pass --write to replace them all, --dev for only the dev build's, or --beta for only the beta's")
        return 0
    for path, drawing in icon_files():
        os.makedirs(os.path.dirname(path), exist_ok=True)
        png.write_png(path, *drawing(), alpha=True)
        print(f"wrote {os.path.relpath(path, REPO)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
