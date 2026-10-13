"""Approve the captured screens: copy them over tools/screens/approved/ (ROADMAP #041).

    python3 tools/screens/approve.py [--new DIR]

Run it after a UI change, look at what it lists (or at contact.png), and commit
tools/screens/approved/ with the change. Screens no longer captured are removed. The images
show GlanceDemo's data only: nothing personal goes into the public repo. It then rebuilds the
README's hero strip (hero.py, ROADMAP #023): commit docs/images/readme-hero.png with them.

Stdlib only, like the other CI scripts.
"""

import argparse
import csv
import filecmp
import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hero  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_NEW = os.path.join(HERE, "bin", "new")
APPROVED = os.path.join(HERE, "approved")


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--new", default=DEFAULT_NEW)
    args = parser.parse_args(argv)
    with open(os.path.join(args.new, "screens.csv"), newline="", encoding="utf-8") as f:
        names = [f"{row['state']}-{row['screen']}.png" for row in csv.DictReader(f)]
    os.makedirs(APPROVED, exist_ok=True)
    for name in names:
        source, target = os.path.join(args.new, name), os.path.join(APPROVED, name)
        if not os.path.exists(target):
            print(f"added    {name}")
        elif not filecmp.cmp(source, target, shallow=False):
            print(f"changed  {name}")
        else:
            continue
        shutil.copyfile(source, target)
    for name in sorted(os.listdir(APPROVED)):
        if name.endswith(".png") and name not in names:
            os.remove(os.path.join(APPROVED, name))
            print(f"removed  {name}")
    try:
        if hero.write():
            print(f"updated  {hero.HERO_REL}")
    except FileNotFoundError as e:
        print(f"README hero not rebuilt: {e}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
