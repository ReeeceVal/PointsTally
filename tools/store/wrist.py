"""The banner's wrist: a photo of a vivoactive 5 being worn, cut out of its background, with the
app's screen laid over the watch's own, for assets.py (store-hero-banner).

photos/wrist-va5.jpg is the owner's photo, saved upright with its metadata stripped. The watch
there shows the week screen, whose ring the app draws at the very edge of the display, so the
ring found in the photo (RING_CENTRE, RING_RADIUS: the middle of its stroke) places the display
exactly. A capture of the same screen has that stroke's middle RING_IN_CAPTURE pixels from its
centre. Needs Pillow and numpy, like frames.py; CI only checks the finished images.
"""

import os

HERE = os.path.dirname(os.path.abspath(__file__))
PHOTO = os.path.join(HERE, "photos", "wrist-va5.jpg")
RING_CENTRE = (778.9, 1091.6)   # in the photo's pixels
RING_RADIUS = 157.9
RING_IN_CAPTURE = 183.5        # in the capture's pixels
# The cut-out: skin is warm (red well above blue and green), the strap and the watch are dark
# and grey, and only near the watch. The pillow behind is a pale, cool grey-blue.
SKIN_RED_OVER_BLUE = 40
SKIN_RED_MIN = 110
STRAP_BOX = (560, 770, 1010, 1370)   # left, top, right, bottom
STRAP_DARK = 330                     # r + g + b below this
WATCH_REACH = 215                    # everything this close to the ring's centre is watch
# The arm's underside: the strap ends higher than the skin beside it, a step that shows on the
# banner's plain backdrop. Around the strap only (STRAP_BOX's columns, fading out over
# UNDERSIDE_REACH more on each side), the edge is trimmed to a smooth line no lower than its
# highest point within UNDERSIDE_REACH columns, eased with a blur of UNDERSIDE_SOFTEN columns.
UNDERSIDE_REACH = 120
UNDERSIDE_SOFTEN = 40


def cut_out(screen):
    """The photo as RGBA with `screen` (a square RGB capture of the week screen) on the watch,
    and everything but the arm and the watch transparent. Returns (image, the watch's centre)."""
    import numpy as np
    from PIL import Image, ImageDraw, ImageFilter, ImageOps
    photo = ImageOps.exif_transpose(Image.open(PHOTO)).convert("RGB")
    a = np.asarray(photo).astype(int)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    ys, xs = np.mgrid[0:a.shape[0], 0:a.shape[1]]
    left, top, right, bottom = STRAP_BOX
    cx, cy = RING_CENTRE
    keep = ((r - b > SKIN_RED_OVER_BLUE) & (r > SKIN_RED_MIN)) \
        | ((xs > left) & (xs < right) & (ys > top) & (ys < bottom) & (r + g + b < STRAP_DARK)) \
        | (np.hypot(xs - cx, ys - cy) < WATCH_REACH)
    mask = Image.fromarray((keep * 255).astype(np.uint8))
    mask = mask.filter(ImageFilter.MedianFilter(9)).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.MinFilter(7))
    arm = _connected(np.asarray(mask) > 128, (round(cy), round(cx)))
    alpha = Image.fromarray((_smooth_underside(_fill_holes(arm), (left, right)) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(3))
    # The display: the capture scaled so its ring lands on the photo's.
    radius = RING_RADIUS * (screen.width / 2) / RING_IN_CAPTURE
    side = round(2 * radius)
    face = screen.resize((side, side), Image.LANCZOS)
    disc = Image.new("L", face.size, 0)
    ImageDraw.Draw(disc).ellipse((1, 1, side - 2, side - 2), fill=255)
    photo.paste(face, (round(cx - side / 2), round(cy - side / 2)), disc.filter(ImageFilter.GaussianBlur(1.2)))
    photo.putalpha(alpha)
    return photo, RING_CENTRE


def _connected(mask, seed):
    """The pixels of `mask` reachable from `seed` (row, column), four ways."""
    import numpy as np
    from PIL import Image, ImageDraw
    image = Image.fromarray(mask.astype(np.uint8) * 100).copy()  # a view of the array ignores floodfill
    ImageDraw.floodfill(image, (seed[1], seed[0]), 255)
    return np.asarray(image) == 255


def _fill_holes(mask):
    """`mask` with every gap it encloses filled: what the border can't reach is inside."""
    import numpy as np
    from PIL import Image, ImageDraw
    padded = np.pad(~mask, 1, constant_values=True)
    image = Image.fromarray(padded.astype(np.uint8) * 100).copy()
    ImageDraw.floodfill(image, (0, 0), 255)
    outside = np.asarray(image)[1:-1, 1:-1] == 255
    return ~outside


def _smooth_underside(mask, columns):
    """`mask` with its lower edge trimmed to a smooth line between `columns` (first, last):
    each column ends no lower than the highest lower edge within UNDERSIDE_REACH columns, eased
    by a blur, and the trim fades out over UNDERSIDE_REACH columns past each end, so the rest of
    the edge keeps its shape. Only ever removes."""
    import numpy as np
    height, width = mask.shape
    rows = np.arange(height)[:, None]
    # A column with no arm in it has no edge: it mustn't trim its neighbours (the fist's end).
    lowest = np.where(mask.any(axis=0), np.where(mask, rows, -1).max(axis=0), height).astype(float)
    reach = UNDERSIDE_REACH
    padded = np.pad(lowest, reach, mode="edge")
    trimmed = np.array([padded[x:x + 2 * reach + 1].min() for x in range(width)])
    soften = UNDERSIDE_SOFTEN
    eased = np.convolve(np.pad(trimmed, soften, mode="edge"), np.ones(2 * soften + 1) / (2 * soften + 1), "valid")
    cut = lowest - np.minimum(lowest, np.round(eased, 6))  # a mean of equal rows stays that row
    first, last = columns
    outside = np.maximum(first - np.arange(width), np.arange(width) - last).clip(0)
    edge = lowest - cut * (1 - outside / reach).clip(0, 1)
    return mask & (rows <= edge[None, :])
