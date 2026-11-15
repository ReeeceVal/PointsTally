"""Approve the captured screens: copy them over tools/screens/approved/ (ROADMAP #041).

    python3 tools/screens/approve.py [--device vivoactive5] [--new DIR]

Run it after a UI change, look at what it lists (or at contact.png), and commit
tools/screens/approved/ with the change. Screens no longer captured are removed. The images
show GlanceDemo's data only: nothing personal goes into the public repo. It then rebuilds the
README's hero strip (hero.py, ROADMAP #023): commit docs/images/readme-hero.png with them.

--device approves another watch's set (compare.py's SETS, store-screens) from bin/new/<watch>/
into approved/<watch>/. The hero comes from the VA5's alone.

Stdlib only, like the other CI scripts.
"""

import argparse
import csv
import filecmp
import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import compare  # noqa: E402
import hero  # noqa: E402


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--device", default=compare.DEFAULT_DEVICE, choices=sorted(compare.SETS))
    parser.add_argument("--new", help="the captured screens (default: bin/new/, or bin/new/<watch>/)")
    args = parser.parse_args(argv)
    new, approved = compare.set_dirs(args.device)
    new = args.new or new
    folder = compare.SETS[args.device]["folder"]
    label = f"{folder}/" if folder else ""
    reason = compare.incomplete(new)
    if reason:
        # Its missing screens would delete approved ones: run the tour again instead.
        print(f"Not approved: the {args.device} capture didn't finish ({reason}). Fix that and run CI again.")
        return 1
    with open(os.path.join(new, "screens.csv"), newline="", encoding="utf-8") as f:
        names = [f"{row['state']}-{row['screen']}.png" for row in csv.DictReader(f)]
    os.makedirs(approved, exist_ok=True)
    for name in names:
        source, target = os.path.join(new, name), os.path.join(approved, name)
        if not os.path.exists(target):
            print(f"added    {label}{name}")
        elif not filecmp.cmp(source, target, shallow=False):
            print(f"changed  {label}{name}")
        else:
            continue
        shutil.copyfile(source, target)
    for name in sorted(os.listdir(approved)):
        if name.endswith(".png") and name not in names:
            os.remove(os.path.join(approved, name))
            print(f"removed  {label}{name}")
    if label:
        return 0
    try:
        if hero.write():
            print(f"updated  {hero.HERO_REL}")
    except FileNotFoundError as e:
        print(f"README hero not rebuilt: {e}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
