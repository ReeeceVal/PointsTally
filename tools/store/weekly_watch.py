"""Lays the simple app's captured screens on the simulator's watch, for its store page.

    python3 tools/store/weekly_watch.py <folder of store-*.png> [device, vivoactive5 if left out]

Writes watch-<screen>.png beside each capture: the watch showing it, cut out of its background.
Needs Pillow and the SDK's device files, like frames.py.
"""
import glob
import json
import os
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import frames  # noqa: E402


def watch(device, face):
    """(RGBA cut-out of the watch showing `face`, the screen's centre)."""
    # Cut out before the screen goes in, so white text on it is never taken for background.
    # A rectangular screen's capture is a square with some of the watch's edge beside it.
    with open(os.path.join(frames.DEVICES, device, "simulator.json"), encoding="utf-8") as f:
        place = json.load(f)["display"]["location"]
    face = face.crop((0, 0, place["width"], place["height"]))
    empty, centre = frames.watch(device, Image.new("RGB", face.size))
    filled, _ = frames.watch(device, face)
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
