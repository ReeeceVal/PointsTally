"""The store page's screens inside the simulator's own pictures of the watches, for assets.py.

The pictures come from the Connect IQ SDK's device folders on this PC and are never copied into
the repo on their own. Each has a transparent hole where the screen goes, so a capture is laid
behind it, as the simulator does. Needs Pillow (`py -m pip install pillow`), unlike the rest of
tools/: CI only checks the finished images, so it never imports this.
"""

import json
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter

DEVICES = os.path.join(os.environ.get("APPDATA", ""), "Garmin", "ConnectIQ", "Devices")
WHITE = 225            # a background pixel: at least this in every channel (the fenix has a soft shadow)
BACKGROUND_MIN = 40    # the smallest white area that is background (the gaps beside the strap)
VIVID = 60             # a colour, not a grey: its channels differ by at least this


def watch(device, face):
    """The watch with `face`, an RGB image, on its screen: (RGBA image, the screen's centre)."""
    folder = os.path.join(DEVICES, device)
    if not os.path.isdir(folder):
        raise FileNotFoundError(f"no {device} device files in {folder}: this needs the Connect IQ SDK's "
                                "devices on Windows (the SDK manager's Devices tab)")
    with open(os.path.join(folder, "simulator.json"), encoding="utf-8") as f:
        simulator = json.load(f)
    # Newer devices' pictures aren't named after the device.
    body = Image.open(os.path.join(folder, simulator.get("image", device + ".png"))).convert("RGBA")
    place = simulator["display"]["location"]
    x, y, width, height = place["x"], place["y"], place["width"], place["height"]
    under = Image.new("RGBA", body.size, (0, 0, 0, 255))
    under.paste(face, (x, y))
    under.alpha_composite(body)
    return under, (x + width / 2, y + height / 2)


def screenshot(device, face, size):
    """A square around the watch's screen, as wide as the picture, in 256 colours: in full colour
    the metal alone is over the store's limit."""
    image, (_, cy) = watch(device, face)
    top = round(cy - image.width / 2)
    square = image.convert("RGB").crop((0, top, image.width, top + image.width))
    square = square.resize((size, size), Image.LANCZOS)
    out = square.quantize(palette=_palette(square), dither=Image.Dither.NONE)
    # The background comes out a shade off white, a faint box on the store's white page.
    colours = out.getpalette()
    for i in range(0, len(colours), 3):
        if min(colours[i:i + 3]) >= 248:
            colours[i:i + 3] = [255, 255, 255]
    out.putpalette(colours)
    return out


def _palette(image):
    """176 colours for the whole picture and 80 for its vivid pixels alone. The app's small
    coloured icons and bars are too few to earn a place among the metal's greys, and went grey."""
    vivid = [p for p in image.getdata() if max(p) - min(p) >= VIVID]
    colours = image.quantize(176, method=Image.Quantize.MEDIANCUT).getpalette()[:176 * 3]
    if vivid:
        strip = Image.new("RGB", (len(vivid), 1))
        strip.putdata(vivid)
        colours += strip.quantize(80, method=Image.Quantize.MEDIANCUT).getpalette()[:80 * 3]
    palette = Image.new("P", (1, 1))
    palette.putpalette(colours)
    return palette


def cut_out(image):
    """The watch without its white background, its edge softened by a pixel."""
    rgb = image.convert("RGB")
    channels = rgb.split()
    lowest = ImageChops.darker(ImageChops.darker(channels[0], channels[1]), channels[2])
    white = lowest.point(lambda v: 255 if v >= WHITE else 0)
    background = Image.new("L", image.size, 0)
    pixels = white.load()
    for y in range(image.height):
        for x in range(image.width):
            if pixels[x, y] != 255:
                continue
            before = white.copy()
            ImageDraw.floodfill(white, (x, y), 0)
            pixels = white.load()
            area = ImageChops.difference(before, white)
            if area.histogram()[255] >= BACKGROUND_MIN:
                background = ImageChops.lighter(background, area)
    # The picture's edge pixels are part white: drop them, then soften the new edge.
    background = background.filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(0.7))
    out = rgb.convert("RGBA")
    out.putalpha(ImageChops.invert(background))
    return out


LEFTOVER = 150         # a pale pixel past the screen's top and bottom: background the cut-out missed
LEFTOVER_REACH = 0.62  # "past": further from the screen's centre than this many screen heights


def on_banner(banner, device, face, centre, scale, angle=0):
    """Draws the watch on the banner with its screen's centre at `centre`, turned `angle` degrees
    anticlockwise, over a soft shadow."""
    # Cut out before the screen goes in, so white text on it is never taken for background.
    empty, (cx, cy) = watch(device, Image.new("RGB", face.size))
    filled, _ = watch(device, face)
    alpha = cut_out(empty).getchannel("A")
    # The fenix's bracelet ends in a pale patch the cut-out keeps; nothing that pale belongs
    # to a watch that far from its screen.
    r, g, b = empty.convert("RGB").split()
    pale = ImageChops.darker(ImageChops.darker(r, g), b)
    reach = face.height * LEFTOVER_REACH
    far = Image.new("L", empty.size, 255)
    ImageDraw.Draw(far).rectangle((0, cy - reach, empty.width, cy + reach), fill=0)
    stray = ImageChops.multiply(pale.point(lambda v: 255 if v > LEFTOVER else 0), far)
    filled.putalpha(ImageChops.subtract(alpha, stray))
    image = filled.resize((round(filled.width * scale), round(filled.height * scale)), Image.LANCZOS)
    place(banner, image, (cx * scale, cy * scale), centre, angle, drop=14, blur=22)


def place(banner, image, anchor, centre, angle=0, drop=14, blur=22, offset=0):
    """Draws an RGBA `image` on the banner, turned `angle` degrees anticlockwise about its
    centre, so that its point `anchor` lands on `centre`, over a shadow `drop` pixels below
    (and `offset` to the side), blurred by `blur`."""
    import math
    turned = image.rotate(angle, resample=Image.BICUBIC, expand=True)
    t = math.radians(angle)
    dx, dy = anchor[0] - image.width / 2, anchor[1] - image.height / 2
    x = turned.width / 2 + dx * math.cos(t) + dy * math.sin(t)
    y = turned.height / 2 - dx * math.sin(t) + dy * math.cos(t)
    layer = Image.new("RGBA", banner.size)
    layer.paste(turned, (round(centre[0] - x), round(centre[1] - y)))
    lower = Image.new("L", banner.size)
    lower.paste(layer.getchannel("A"), (offset, drop))
    shadow = Image.new("RGBA", banner.size)
    shadow.putalpha(lower.filter(ImageFilter.GaussianBlur(blur)).point(lambda v: v * 55 // 100))
    banner.alpha_composite(shadow)
    banner.alpha_composite(layer)
