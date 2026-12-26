"""Make the Connect IQ store page's images (ROADMAP store-images).

    py tools/store/assets.py                          # writes tools/store/assets/
    py tools/store/assets.py --approved <folder>      # take the screens from another folder
    py tools/store/assets.py --upload                 # the banner to upload, naming the programme

It writes the store icon (500 x 500), the store beta's icon (the same with the green BETA badge
of the beta's launcher icon, beta-badge, for the beta listing), the two on-watch store icons (128 x 128, on a black disc
as the glance draws it: 24-bit colour, and the 64-colour palette for MIP screens), the banner
(1440 x 720: three watches, the owner's wrist (wrist.py), the name and an English tagline) and
five square screenshots. The screens are one-off captures in
tools/store/screens/ (the store-* names) and approved ones from tools/screens/approved/, shown
in the simulator's pictures of the watches (frames.py); the icon is the launcher icon's drawing
(launcher_icon.py). --approved changes only where the approved ones come from. It
needs Pillow, numpy, and the SDK's device files and fonts. Limits are the
store form's: icon 300 KB, banner about 2 MB, screenshots 150 KB each. test_store_assets.py
checks them.

Everything the page shows is set in the constants below: the icon's background colour, the
banner's layout and words, and the five screenshots.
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
# The beta listing's icon (beta-badge): the store icon with the BETA badge in its bottom-right
# corner, in the launcher icon's letters and colours. Pixels per letter dot, the gap to the
# icon's edges, and the badge's corner radius.
BETA_BADGE_DOT = 14
BETA_BADGE_MARGIN = 22
BETA_BADGE_RADIUS = 18
# The five screenshots, in the order the page shows them: (file, watch, screen, shape), each in
# the simulator's picture of that watch (frames.py), the two watches taking turns. A "glance" is
# the glance's content on plain black, centred; a "face" is the whole round screen. The glance
# stays on the VA5: glance_face knows only its layout.
SCREENSHOTS = [
    ("1-week", "vivoactive5", "store-week", "face"),
    ("2-day", "fenix7x", "store-day", "face"),
    ("3-day-list", "vivoactive5", "store-days", "face"),
    ("4-check-question", "fenix7x", "tocheck-question", "face"),
    ("5-glance", "vivoactive5", "store-glance", "glance"),
]
# The "store-" screens are in tools/store/screens/, not the approved set: one-off simulator
# captures (3 Dec 2026) of made-up weeks. The week and glance: Thursday, at 450 of 600 from a
# walk scored on heart rate, a run, 6,100 steps and a gym entry, so the week shows all three
# colours. The day and day list: a Friday with a 63 min workout at 158 bpm and 7,234 steps.
STORE_SCREENS = os.path.join(HERE, "screens")
SHOT_SIZE = 640       # every screenshot, a square: the fenix's metal is over 150 KB at 780
GLANCE_FILL = 0.87    # how much of the screen's width the glance's content takes
# The glance is drawn on a flat dark card (and its icon on a black disc) that the screens
# tour clips irregularly at the frame's edge. Those flat card colours go back to black; the
# icon, numbers and bar are the app's own pixels. The card's outline below the bar is left out.
def _is_card(r, g, b):
    """A flat purple of the card or its outline: no green, and red equal to blue. The app's own
    colours (white and grey text, the pink and blue ring, the blue bar) all carry some green."""
    return g <= 2 and abs(r - b) <= 6

GLANCE_BOTTOM = 116
# The glance's icon is drawn by the watch (the simulator), and its approved render shows only
# part of the ring: no dark rest arc and no arrowhead. The screenshot swaps it for the app's
# own launcher icon, drawn whole at the enlarged size, on a disc of the store icon's colour.
# Where the icon sits in the 390 px frame: its 54 px box's top-left corner and size.
GLANCE_ICON_BOX = (34, 46, 54)
GLANCE_ICON_REACH = 31     # the disc's radius around the icon, in frame pixels
# The on-watch store icons, for browsing the store on the watch (optional on the form): the
# launcher icon on a round black disc, in the glance's proportions (GLANCE_ICON_BOX inside
# GLANCE_ICON_REACH). The form has two slots, 128 px each: "24 bit Color" (the AMOLED
# watches), transparent outside the disc, and "64 Color" (MIP screens such as the fenix 7X),
# opaque and black outside the disc. A gradient snapped to 64 colours bands badly, so that one is
# drawn flat: each colour of the drawing painted as one palette colour, with hard edges.
WATCH_ICON_SIZE = 128
MIP_LEVELS = (0, 85, 170, 255)  # the 64-colour palette: each channel on one of these
MIP_COLOURS = {
    launcher_icon.PINK: (255, 85, 170),
    launcher_icon.PURPLE: (170, 85, 255),
    launcher_icon.BLUE: (85, 170, 255),
    launcher_icon.REST: (85, 85, 85),  # the dark rest of the ring: grey, not the nearest (purple)
}
# The banner (store-hero-banner): three of the simulator's watches fanned out in the top left,
# the owner's wrist (wrist.py) in the bottom right, and the app's name and tagline in the bottom
# left. Each watch: (watch, screen, screen's centre, scale, degrees turned anticlockwise), back
# to front.
BANNER = (1440, 720)
BANNER_WATCHES = [
    ("fr165", "tocheck-question", (170, 245), 0.57, 12),
    ("fenix7x", "store-day", (580, 238), 0.70, -12),
    ("vivoactive5", "store-days", (375, 215), 0.645, 0),
]
WRIST_SCREEN = "store-week"          # the VA5 capture laid on the photographed watch
WRIST = ((1230, 470), 0.78, 42)      # where the watch's centre goes, scale, degrees turned
SKY = ((34, 24, 62), (10, 14, 38))   # the backdrop, top-left to bottom-right
# Soft glows: (centre, colour, strength, reach): blue behind the watches, pink behind the wrist.
GLOWS = (((380, 260), (59, 168, 255), 0.30, 560), ((1150, 560), (255, 79, 163), 0.26, 600))
# The words, in the watches' own fonts from the SDK's Fonts folder (never copied into the repo):
# the name in Bionic (the fenix 7X's), the tagline in Garmin's Roboto (the VA5's).
FONTS = os.path.join(os.environ.get("APPDATA", ""), "Garmin", "ConnectIQ", "Fonts")
NAME = ("PointTally", "Bionic_Bold.ttf", 78, (72, 540), (255, 255, 255))
TAGLINE = ("Garmin_Roboto_Bold.ttf", 32, (76, 632), (190, 205, 235))
TEXT_RIGHT = 680  # the words end before this, clear of the wrist: a long name shrinks the tagline
# The store's banner names the programme in its tagline, and the repo must never hold that name
# (D-042), so the committed banner leaves it out. --upload reads it from the same file as the
# store text (fill_listing.py) and writes the banner to upload into dist/, which git ignores.
# The tagline wants the short form of the name; the store text keeps the full one.
PROGRAMME_KEYS = ("PROGRAMME_SHORT", "PROGRAMME")  # the first one the file has
UPLOAD = os.path.join(REPO, "dist", "store", "banner.png")


def tagline(programme=None):
    """The banner's tagline, with the programme's name in front when there is one."""
    return f"{programme} weekly points tracker" if programme else "Weekly points tracker"


def _clamp(v, low=0.0, high=1.0):
    return min(max(v, low), high)


def _load(approved_dir, device, name):
    """A capture as (size, size, RGB pixels). The VA5's approved set is the folder itself."""
    folder = approved_dir if device == "vivoactive5" else os.path.join(approved_dir, device)
    if name.startswith("store-"):
        folder = os.path.join(STORE_SCREENS, device)
    path = os.path.join(folder, name + ".png")
    if not os.path.exists(path):
        raise FileNotFoundError(f"{name} isn't in {folder}; update the screen lists in tools/store/assets.py")
    return png.read_png(path)


def _cubic_weights(out_size, in_size):
    """Catmull-Rom taps (first input pixel, weights) for each output pixel along one axis."""
    scale = in_size / out_size
    taps = []
    for o in range(out_size):
        centre = (o + 0.5) * scale - 0.5
        first = math.floor(centre) - 1
        weights = []
        for k in range(4):
            d = abs(centre - (first + k))
            weights.append(1.5 * d ** 3 - 2.5 * d ** 2 + 1 if d < 1 else
                           -0.5 * d ** 3 + 2.5 * d ** 2 - 4 * d + 2 if d < 2 else 0.0)
        total = sum(weights)
        taps.append((first, [w / total for w in weights]))
    return taps


def resize(width, height, pixels, out_width, out_height):
    """RGB pixels scaled with a bicubic (Catmull-Rom) filter: sharp text, no blocky edges."""
    across = _cubic_weights(out_width, width)
    down = _cubic_weights(out_height, height)
    mid = []  # the rows, resized across
    for y in range(height):
        row = pixels[y * width * 3:(y + 1) * width * 3]
        out = bytearray(out_width * 3)
        for ox, (first, weights) in enumerate(across):
            for c in range(3):
                v = sum(w * row[min(max(first + k, 0), width - 1) * 3 + c] for k, w in enumerate(weights))
                out[ox * 3 + c] = min(255, max(0, round(v)))
        mid.append(out)
    result = bytearray()
    for first, weights in down:
        rows = [mid[min(max(first + k, 0), height - 1)] for k in range(4)]
        result += bytes(min(255, max(0, round(sum(w * r[i] for w, r in zip(weights, rows)))))
                        for i in range(out_width * 3))
    return bytes(result)


def glance_face(approved_dir, name):
    """The VA5's glance as a SHOT_SIZE square of RGB: its content centred on plain black."""
    size, _, pixels = _load(approved_dir, "vivoactive5", name)
    # The glance: clean up the card, swap in the whole icon, cut to the content, enlarge it to
    # fill the width, and centre it.
    cleaned = bytearray(pixels)
    ix, iy, isize = GLANCE_ICON_BOX
    icx, icy = ix + isize / 2, iy + isize / 2
    for y in range(GLANCE_BOTTOM):
        for x in range(size):
            i = (y * size + x) * 3
            under_icon = math.hypot(x + 0.5 - icx, y + 0.5 - icy) < GLANCE_ICON_REACH + 2
            if _is_card(cleaned[i], cleaned[i + 1], cleaned[i + 2]) or under_icon:
                cleaned[i:i + 3] = bytes(3)
    lit = [(x, y) for y in range(GLANCE_BOTTOM) for x in range(size)
           if any(cleaned[(y * size + x) * 3:(y * size + x) * 3 + 3])]
    reach = GLANCE_ICON_REACH + 1
    x0 = math.floor(min(min(x for x, _ in lit), icx - reach))
    x1 = math.ceil(max(max(x for x, _ in lit) + 1, icx + reach))
    y0 = math.floor(min(min(y for _, y in lit), icy - reach))
    y1 = math.ceil(max(max(y for _, y in lit) + 1, icy + reach))
    scale = SHOT_SIZE * GLANCE_FILL / (x1 - x0)
    width, height = round((x1 - x0) * scale), round((y1 - y0) * scale)
    crop = b"".join(cleaned[(y * size + x0) * 3:(y * size + x1) * 3] for y in range(y0, y1))
    big = resize(x1 - x0, y1 - y0, crop, width, height)
    out = bytearray(SHOT_SIZE * SHOT_SIZE * 3)
    left, top = (SHOT_SIZE - width) // 2, (SHOT_SIZE - height) // 2
    for y in range(height):
        dst = ((top + y) * SHOT_SIZE + left) * 3
        out[dst:dst + width * 3] = big[y * width * 3:(y + 1) * width * 3]
    # The icon, drawn at its enlarged size, over its disc.
    side = round(isize * scale)
    _, _, icon = launcher_icon.draw(side)
    ox = left + (icx - x0) * scale - side / 2
    oy = top + (icy - y0) * scale - side / 2
    radius = GLANCE_ICON_REACH * scale
    pad = math.ceil((GLANCE_ICON_REACH - isize / 2) * scale) + 1
    for py in range(-pad, side + pad):
        for px in range(-pad, side + pad):
            x, y = round(ox) + px, round(oy) + py
            disc = _cover(radius - math.hypot(x + 0.5 - (ox + side / 2), y + 0.5 - (oy + side / 2)))
            alpha = icon[(py * side + px) * 4 + 3] / 255 if 0 <= px < side and 0 <= py < side else 0
            i = (y * SHOT_SIZE + x) * 3
            for c in range(3):
                base = out[i + c] * (1 - disc) + ICON_BACKGROUND[c] * disc
                out[i + c] = round(base * (1 - alpha) + (icon[(py * side + px) * 4 + c] * alpha if alpha else 0))
    return bytes(out)


def beta_store_icon(icon=None):
    """The beta listing's 500 px icon as (500, 500, RGB): `icon` (the store icon, or rings_icon.py's)
    with the BETA badge, a rounded green box holding the letters, in its bottom-right corner."""
    size, _, data = icon or launcher_icon.store_icon(500, 10, ICON_BACKGROUND)  # the badge is sized for 500 px
    out = bytearray(data)
    k, letters = BETA_BADGE_DOT, launcher_icon.BETA_LETTERS
    pad, r = k + 4, BETA_BADGE_RADIUS
    w, h = (len(letters) * 4 - 1) * k + 2 * pad, 5 * k + 2 * pad
    x0, y0 = size - w - BETA_BADGE_MARGIN, size - h - BETA_BADGE_MARGIN

    def put(x, y, colour):
        i = (y * size + x) * 3
        out[i:i + 3] = bytes(colour)
    for y in range(h):
        for x in range(w):
            dx, dy = max(r - x, x - (w - 1 - r), 0), max(r - y, y - (h - 1 - r), 0)
            if dx * dx + dy * dy <= r * r:
                put(x0 + x, y0 + y, launcher_icon.BETA_BADGE)
    for i, letter in enumerate(letters):
        for row, line in enumerate(letter):
            for col, dot in enumerate(line):
                if dot != "#":
                    continue
                for yy in range(k):
                    for xx in range(k):
                        put(x0 + pad + (i * 4 + col) * k + xx, y0 + pad + row * k + yy, launcher_icon.BADGE_INK)
    return size, size, bytes(out)


def _watch_icon_place(size):
    """(scale, origin) of the launcher icon on the on-watch store icon, as the glance draws it."""
    side = size * GLANCE_ICON_BOX[2] / (2 * GLANCE_ICON_REACH)
    offset = (size - side) / 2
    return side / launcher_icon.DESIGN, (offset, offset)


def watch_icon(size=WATCH_ICON_SIZE):
    """The on-watch store icon as (size, size, RGBA): the launcher icon centred on a black
    disc that fills the square, sized as the glance draws it."""
    scale, origin = _watch_icon_place(size)
    _, _, icon = launcher_icon.draw(size, scale=scale, origin=origin)
    out = bytearray(size * size * 4)
    for y in range(size):
        for x in range(size):
            disc = _cover(size / 2 - math.hypot(x + 0.5 - size / 2, y + 0.5 - size / 2))
            i = (y * size + x) * 4
            alpha = icon[i + 3] / 255
            total = alpha + disc * (1 - alpha)  # the icon over the black disc
            if total:
                out[i:i + 3] = bytes(round(icon[i + c] * alpha / total) for c in range(3))
            out[i + 3] = round(total * 255)
    return size, size, bytes(out)


def watch_icon_64(size=WATCH_ICON_SIZE):
    """The 64-colour on-watch store icon as (size, size, RGB): the same icon drawn flat in
    MIP_COLOURS on black, the black disc merging with the black corners."""
    scale, origin = _watch_icon_place(size)
    return launcher_icon.draw(size, background=(0, 0, 0), scale=scale, origin=origin, flat=MIP_COLOURS)


def _cover(distance):
    """Anti-aliased coverage for a signed distance in pixels (positive inside)."""
    return _clamp(distance + 0.5)


def face(approved_dir, device, name, shape):
    """What's on the watch's screen, as a Pillow image at the screen's own size."""
    from PIL import Image
    size, _, pixels = _load(approved_dir, device, name)
    if shape == "face":
        return Image.frombytes("RGB", (size, size), pixels)
    big = Image.frombytes("RGB", (SHOT_SIZE, SHOT_SIZE), glance_face(approved_dir, name))
    return big.resize((size, size), Image.LANCZOS)


def banner(approved_dir=APPROVED, programme=None):
    """The banner as a Pillow image, naming `programme` in the tagline when given."""
    import numpy as np
    from PIL import Image, ImageDraw
    import frames
    import wrist
    width, height = BANNER
    ys, xs = np.mgrid[0:height, 0:width].astype(float)
    start, end = np.array(SKY[0], float), np.array(SKY[1], float)
    sky = start + (end - start) * ((xs / width + ys / height) / 2)[..., None]
    for (cx, cy), colour, strength, reach in GLOWS:
        k = (strength * np.clip(1 - np.hypot(xs - cx, ys - cy) / reach, 0, 1) ** 2)[..., None]
        sky = sky * (1 - k) + np.array(colour, float) * k
    image = Image.fromarray(np.rint(sky).clip(0, 255).astype(np.uint8)).convert("RGBA")
    # The wrist first: its arm runs under nothing, and the watches stay clear of it.
    photo, (px, py) = wrist.cut_out(face(approved_dir, "vivoactive5", WRIST_SCREEN, "face"))
    at, scale, angle = WRIST
    photo = photo.resize((round(photo.width * scale), round(photo.height * scale)), Image.LANCZOS)
    frames.place(image, photo, (px * scale, py * scale), at, angle, drop=18, blur=26, offset=-10)
    for device, name, centre, scale, angle in BANNER_WATCHES:
        frames.on_banner(image, device, face(approved_dir, device, name, "face"), centre, scale, angle)
    draw = ImageDraw.Draw(image)
    text, font, size, where, colour = NAME
    draw.text(where, text, font=_font(font, size), fill=colour)
    font, size, where, colour = TAGLINE
    words = tagline(programme)
    while draw.textlength(words, font=_font(font, size)) > TEXT_RIGHT - where[0]:
        size -= 1
    draw.text(where, words, font=_font(font, size), fill=colour)
    return image.convert("RGB")


def _font(name, size):
    """One of the SDK's fonts (FONTS), at `size` pixels."""
    from PIL import ImageFont
    path = os.path.join(FONTS, name)
    if not os.path.exists(path):
        raise FileNotFoundError(f"no {name} in {FONTS}: this needs the Connect IQ SDK's fonts on Windows "
                                "(the SDK manager downloads them with the devices)")
    return ImageFont.truetype(path, size)


def programme_name(vars_path):
    """The programme's short name (or else its name) from the store's vars file (fill_listing.py),
    never printed."""
    import fill_listing
    if not os.path.exists(vars_path):
        raise FileNotFoundError(f"no {vars_path}: it holds {PROGRAMME_KEYS[0]}=<name> (see Fill-Store.cmd)")
    with open(vars_path, encoding="utf-8") as f:
        values = fill_listing.read_vars(f.read())
    for key in PROGRAMME_KEYS:
        if values.get(key):
            return values[key]
    raise KeyError(f"{vars_path} has none of {', '.join(PROGRAMME_KEYS)}")


def _write(path, image, alpha=False, filtered=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    png.write_png(path, *image, alpha=alpha, filtered=filtered)
    print(f"{os.path.basename(path)}: {image[0]} x {image[1]}, {os.path.getsize(path) // 1024} KB")


def _save(path, image):
    image.save(path, optimize=True)
    print(f"{os.path.basename(path)}: {image.width} x {image.height}, {os.path.getsize(path) // 1024} KB")


def build(out_dir=OUT, approved_dir=APPROVED):
    """Writes every image into out_dir and returns the paths."""
    import frames
    paths = {"icon": os.path.join(out_dir, "icon.png"), "banner": os.path.join(out_dir, "banner.png")}
    _write(paths["icon"], launcher_icon.store_icon(500, 10, ICON_BACKGROUND), filtered=True)
    paths["icon-beta"] = os.path.join(out_dir, "icon-beta.png")
    _write(paths["icon-beta"], beta_store_icon(), filtered=True)
    paths["watch-icon-24bit"] = os.path.join(out_dir, "watch-icon-24bit.png")
    _write(paths["watch-icon-24bit"], watch_icon(), alpha=True, filtered=True)
    paths["watch-icon-64color"] = os.path.join(out_dir, "watch-icon-64color.png")
    _write(paths["watch-icon-64color"], watch_icon_64(), filtered=True)
    # In 256 colours: the photo puts full colour over the repo's 512 KB a file. The store gets
    # --upload's full-colour copy.
    from PIL import Image
    _save(paths["banner"], banner(approved_dir).quantize(256, method=Image.Quantize.MEDIANCUT))
    for file, device, name, shape in SCREENSHOTS:
        paths[file] = os.path.join(out_dir, f"screenshot-{file}.png")
        _save(paths[file], frames.screenshot(device, face(approved_dir, device, name, shape), SHOT_SIZE))
    return paths


def main(argv):
    import fill_listing
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--approved", default=APPROVED,
                        help="folder of approved screens (the store-* ones always come from tools/store/screens)")
    parser.add_argument("--out", default=OUT, help="folder to write into")
    parser.add_argument("--upload", action="store_true",
                        help=f"write only the banner to upload, naming the programme, to {os.path.relpath(UPLOAD, REPO)}")
    parser.add_argument("--vars", default=fill_listing.DEFAULT_VARS,
                        help="the store's vars file, for --upload (default: %(default)s)")
    args = parser.parse_args(argv)
    if args.upload:
        os.makedirs(os.path.dirname(UPLOAD), exist_ok=True)
        _save(UPLOAD, banner(args.approved, programme_name(args.vars)))
        return 0
    build(args.out, args.approved)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
