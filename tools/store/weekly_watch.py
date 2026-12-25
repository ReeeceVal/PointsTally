"""Lays the simple app's captured screens on the simulator's watch, for its store page.

    python3 tools/store/weekly_watch.py <folder of store-*.png> [device, vivoactive5 if left out]

Writes watch-<screen>.png beside each capture: the watch showing it, cut out of its background.
Needs Pillow and the SDK's device files, like frames.py.
"""
import glob
import json
import os
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import frames  # noqa: E402


def watch(device, face):
    """(RGBA cut-out of the watch showing `face`, the screen's centre)."""
    folder = os.path.join(frames.DEVICES, device)
    with open(os.path.join(folder, "simulator.json"), encoding="utf-8") as f:
        simulator = json.load(f)
    body = Image.open(os.path.join(folder, simulator.get("image", device + ".png"))).convert("RGBA")
    place = simulator["display"]["location"]
    x, y, width, height = place["x"], place["y"], place["width"], place["height"]
    centre = (x + width / 2, y + height / 2)
    # A rectangular screen's capture is a square with some of the watch's edge beside it.
    face = face.crop((0, 0, width, height))
    own = body.getchannel("A")
    filled, _ = frames.watch(device, face)
    if own.getpixel((x + width // 2, y + height // 2)) > 0:
        # Some pictures have a sample screen where others have a hole: the capture goes over it.
        disc = Image.new("L", (width * 4, height * 4), 0)
        ImageDraw.Draw(disc).ellipse((0, 0, width * 4 - 1, height * 4 - 1), fill=255)
        filled.paste(face, (x, y), disc.resize((width, height), Image.LANCZOS))
    if own.getpixel((0, 0)) == 0:
        # Already cut out by Garmin: only the screen's hole is filled.
        ImageDraw.Draw(own).rectangle((x, y, x + width - 1, y + height - 1), fill=255)
        filled.putalpha(own)
    else:
        # Cut out before the screen goes in, so white text on it is never taken for background.
        empty, _ = frames.watch(device, Image.new("RGB", face.size))
        filled.putalpha(frames.cut_out(empty).getchannel("A"))
    return filled, centre


def main(folder, device="vivoactive5"):
    for path in sorted(glob.glob(os.path.join(folder, "store-*.png"))):
        image, centre = watch(device, Image.open(path).convert("RGB"))
        name = os.path.basename(path).replace("store-", "watch-")
        image.save(os.path.join(folder, name))
        print(f"{name}: {image.size}, screen centre {centre}")
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
