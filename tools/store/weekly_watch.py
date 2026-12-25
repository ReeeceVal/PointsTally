"""Lays the simple app's captured screens on the simulator's vivoactive 5, for its store page.

    python3 tools/store/weekly_watch.py <folder of store-*.png>

Writes watch-<screen>.png beside each capture: the watch showing it, cut out of its background.
Needs Pillow and the SDK's device files, like frames.py.
"""
import glob
import os
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import frames  # noqa: E402

DEVICE = "vivoactive5"


def watch(face):
    """(RGBA cut-out of the watch showing `face`, the screen's centre)."""
    # Cut out before the screen goes in, so white text on it is never taken for background.
    empty, centre = frames.watch(DEVICE, Image.new("RGB", face.size))
    filled, _ = frames.watch(DEVICE, face)
    filled.putalpha(frames.cut_out(empty).getchannel("A"))
    return filled, centre


def main(folder):
    for path in sorted(glob.glob(os.path.join(folder, "store-*.png"))):
        image, centre = watch(Image.open(path).convert("RGB"))
        name = os.path.basename(path).replace("store-", "watch-")
        image.save(os.path.join(folder, name))
        print(f"{name}: {image.size}, screen centre {centre}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
