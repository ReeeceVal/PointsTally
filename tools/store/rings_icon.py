"""Draw Weekly Points' icon: two progress rings, sleep around exercise (new-logo).

    py tools/store/rings_icon.py            # says whether the icons match this drawing
    py tools/store/rings_icon.py --write    # rewrites them all

Both rings start at the top and go clockwise: the outer, purple one (sleep) ends a little further
round than the inner, blue one (exercise). The store's icon also has the glance's running man and
moon in the middle; the watch's is the rings alone, since the two would be specks at its size.

Weekly Points' watch icons (apps/weekly/icons/<size>/) carry the green BETA badge, because its
listing is private; the public build draws the plain ones over them (build_api_beta.py). The
widget's (apps/weekly-widget/icons/<size>/) are plain, since its listing is public. Both listings
take tools/store/assets/weekly-icon.png, and the private one weekly-icon-beta.png.

PointTally's own icon is launcher_icon.py's. Stdlib only, and anti-aliased the same way.
"""

import math
import os
import sys

import launcher_icon
import png  # tools/screens, on the path through launcher_icon

REPO = launcher_icon.REPO
ASSETS = os.path.join(REPO, "tools", "store", "assets")
STORE_ICON = os.path.join(ASSETS, "weekly-icon.png")
STORE_BETA_ICON = os.path.join(ASSETS, "weekly-icon-beta.png")


def _files(app, sizes):
    return {size: os.path.join(REPO, "apps", app, "icons", str(size), "launcher_icon.png") for size in sizes}


# The watch icons by pixel size: Weekly Points' with the BETA badge, the widget's plain.
WEEKLY_ICONS = _files("weekly", (38, 40, 54, 56, 60, 61, 65, 70))
WIDGET_ICONS = _files("weekly-widget", (30, 35, 36, 40, 60))
# The vivoactive 3's icon isn't square: the 33 pixel one with empty sides.
WIDE_ICON = os.path.join(REPO, "apps", "weekly-widget", "icons", "40x33", "launcher_icon.png")

BACKGROUND = (20, 15, 38)
# The drawing is 100 units wide, centred on 0, 0. Each ring: radius, clockwise degrees it's filled
# to, its colour at the start and at the end, and the colour of the part still to go.
HALF_WIDTH = 5.0
SLEEP = (43.0, 310.0, (82, 36, 208), (156, 116, 255), (44, 30, 72))
EXERCISE = (30.5, 265.0, (0, 102, 208), (85, 187, 255), (20, 38, 68))
# The running man, as the glance draws him: the head, then each limb's half width and points, in
# hundredths of his size.
RUNNER_AT, RUNNER_SIZE, RUNNER_COLOUR = (-8.5, -5.0), 9.5, (85, 187, 255)
HEAD = (36, -76, 23)
LIMBS = [(17, [(12, -36), (-8, 14)]), (11.5, [(12, -38), (42, -6), (78, -20)]),
         (11.5, [(10, -40), (-34, -40), (-56, -4)]), (13.5, [(-4, 14), (36, 32), (24, 86)]),
         (13.5, [(-8, 14), (-30, 58), (-82, 60)])]
# The moon: a disc less the same disc moved up and right.
MOON_AT, MOON_SIZE, MOON_CUT, MOON_COLOUR = (9.5, 6.0), 8.0, 4.8, (156, 116, 255)


def _on_ring(radius, degrees):
    a = math.radians(degrees)
    return radius * math.sin(a), -radius * math.cos(a)


def _ring_layers(ring):
    """The ring's two layers, each a function from a point to (signed distance, colour)."""
    radius, end, first, last, rest = ring
    tip = _on_ring(radius, end)

    def track(x, y):
        return HALF_WIDTH - abs(math.hypot(x, y) - radius), rest

    def filled(x, y):
        degrees = math.degrees(math.atan2(x, -y)) % 360
        start_cap = HALF_WIDTH - math.hypot(x, y + radius)
        end_cap = HALF_WIDTH - math.hypot(x - tip[0], y - tip[1])
        if degrees <= end:
            return track(x, y)[0], launcher_icon._mix(first, last, degrees / end)
        return (start_cap, first) if start_cap > end_cap else (end_cap, last)

    return [track, filled]


def _runner(x, y):
    unit = RUNNER_SIZE / 100
    x, y = (x - RUNNER_AT[0]) / unit, (y - RUNNER_AT[1]) / unit
    best = HEAD[2] - math.hypot(x - HEAD[0], y - HEAD[1])
    for half, points in LIMBS:
        for a, b in zip(points, points[1:]):
            best = max(best, launcher_icon._capsule(x, y, a, b, half))
    return best * unit, RUNNER_COLOUR


def _moon(x, y):
    x, y = x - MOON_AT[0], y - MOON_AT[1]
    return min(MOON_SIZE - math.hypot(x, y), math.hypot(x - MOON_CUT, y + MOON_CUT) - MOON_SIZE), MOON_COLOUR


def draw(size, background=None, detail=False):
    """The icon as (size, size, pixels): RGBA with a transparent background, or RGB over
    `background`. `detail` adds the running man and the moon."""
    layers = _ring_layers(SLEEP) + _ring_layers(EXERCISE) + ([_runner, _moon] if detail else [])
    scale = size / 100
    out = bytearray()
    for py in range(size):
        y = (py + 0.5) / scale - 50
        for px in range(size):
            x = (px + 0.5) / scale - 50
            red, green, blue, alpha = (*background, 1.0) if background else (0.0, 0.0, 0.0, 0.0)
            for layer in layers:
                distance, colour = layer(x, y)
                cover = min(distance * scale + 0.5, 1.0)
                if cover <= 0:
                    continue
                total = cover + alpha * (1 - cover)
                red, green, blue = ((new * cover + old * alpha * (1 - cover)) / total
                                    for new, old in zip(colour, (red, green, blue)))
                alpha = total
            out += bytes(min(255, round(v)) for v in (red, green, blue))
            if not background:
                out.append(round(alpha * 255))
    return size, size, bytes(out)


def draw_beta(size):
    """Weekly Points' icon on the watch: the plain one with the green BETA badge."""
    _, _, data = draw(size)
    out = bytearray(data)
    for (x, y), colour in launcher_icon.badge_pixels(size, "beta").items():
        i = (y * size + x) * 4
        out[i:i + 4] = bytes((*colour, 255))
    return size, size, bytes(out)


def draw_wide():
    """The vivoactive 3's 40 x 33 icon: the 33 pixel one, with empty sides."""
    side, height, data = draw(33)
    left, right = bytes(3 * 4), bytes(4 * 4)
    return 40, height, b"".join(left + data[y * side * 4:(y + 1) * side * 4] + right for y in range(height))


def store_icon():
    """The 500 px store icon of both listings, with the running man and the moon."""
    return draw(500, BACKGROUND, detail=True)


def icon_files():
    """(path, the drawing it should hold, whether it's transparent) for every icon."""
    import assets  # the store's BETA badge
    return ([(path, lambda size=size: draw_beta(size), True) for size, path in WEEKLY_ICONS.items()] +
            [(path, lambda size=size: draw(size), True) for size, path in WIDGET_ICONS.items()] +
            [(WIDE_ICON, draw_wide, True), (STORE_ICON, store_icon, False),
             (STORE_BETA_ICON, lambda: assets.beta_store_icon(store_icon()), False)])


def main(argv):
    write = "--write" in argv
    for path, drawing, alpha in icon_files():
        name = os.path.relpath(path, REPO)
        if write:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            png.write_png(path, *drawing(), alpha=alpha)
            print(f"wrote {name}")
        else:
            same = os.path.exists(path) and png.read_png(path, alpha=alpha) == drawing()
            print(f"{name}: {'same as' if same else 'differs from'} the drawing")
    if not write:
        print("pass --write to replace them all")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
