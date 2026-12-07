"""Compare captured screens with the approved ones, and check memory (ROADMAP #041).

    python3 tools/screens/compare.py [--device vivoactive5] [--new DIR] [--approved DIR]

Reads what capture.py wrote (<new>/screens.csv and a PNG per screen) and prints one line per
problem, then one summary line, which is all there is to read on a pass:

    SCREENS,13 checked,0 changed,glance peak 35.0 KB of 40,app peak 68.0 KB

A changed screen gets <new>/<name>-diff.png, the approved image, the new one and the
differing pixels in red side by side: the one image to open for it. <new>/contact.png has
every new screen at half size, for reviewing them all at once. To accept the changes, run
tools/screens/approve.py and commit tools/screens/approved/ with the UI change.

Each watch in SETS has its own approved images (store-screens): the VA5's in approved/, the
others' in approved/<watch>/, captured into bin/new/<watch>/. --device picks the set.

Exit code 1 when a screen changed, is new or went missing, or a glance is over its budget.
A peak over 95% of its budget only warns (NEAR BUDGET), so the next UI change isn't the
surprise that fails it (ROADMAP #045).
Stdlib only, like the other CI scripts.
"""

import argparse
import csv
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_NEW = os.path.join(HERE, "bin", "new")
DEFAULT_APPROVED = os.path.join(HERE, "approved")
# Peak memory per screen kind, in bytes. The glance's limit is 64 KB on every supported watch;
# #016 set 40 KB, raised to 48 (three quarters) when #020's alerts took the glance to 40.2,
# since the glance loads the background's code too, and to 56 (seven eighths) when
# api-heart-rate's fetch code took it to 53. The app views have no budget yet, so only their peak
# is reported.
BUDGETS = {"glance": 56 * 1024}
# The screen sets CI checks (store-screens): one watch per screen type on the store's launch list
# (the glance app's manifest), each against its own approved images in approved/<folder>/.
# "covers" are the listed watches it stands for; test_ci.py checks each is in exactly one set.
# The VA5 set is the original, in approved/ itself, and the glance job checks it; the Screens
# tour job (tools/ci/screen_sets.py) checks the rest.
# From the SDK's device files the VA5, VA6, FR165 and FR165 Music are all round 390 px AMOLED and
# the fenix 7X round 280 px MIP, but the fonts and glance areas differ (VA5 260x141, VA6 274x146,
# FR165 261x124): the VA6's and FR165's screens differed from the VA5's on every screen in CI
# (15 Nov), so each is a set. The FR165 Music's differed from the FR165's only in 31 pixels of
# the screen's rim, the same on every screen, so the FR165 stands for it.
DEFAULT_DEVICE = "vivoactive5"
SETS = {
    "vivoactive5": {"folder": "", "covers": ["vivoactive5"]},
    "vivoactive6": {"folder": "vivoactive6", "covers": ["vivoactive6"]},
    "fr165": {"folder": "fr165", "covers": ["fr165", "fr165m"]},
    "fenix7x": {"folder": "fenix7x", "covers": ["fenix7x"]},
}


def set_dirs(device, new_root=DEFAULT_NEW, approved_root=DEFAULT_APPROVED):
    """A set's (new, approved) folders."""
    folder = SETS[device]["folder"]
    if not folder:
        return new_root, approved_root
    return os.path.join(new_root, folder), os.path.join(approved_root, folder)


# Left in a set's captures by tools/ci/screen_sets.py when its tour didn't finish cleanly, saying
# why. Such a set isn't a change to approve: approve.py refuses it, since its missing screens
# would delete approved ones. capture.py clears it (a .txt) at the start of every capture.
INCOMPLETE = "INCOMPLETE.txt"


def incomplete(new_dir):
    """Why a set's capture is incomplete, or None when it isn't marked so."""
    path = os.path.join(new_dir, INCOMPLETE)
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8") as f:
        return f.read().strip() or "the capture didn't finish"


# The share of a budget that warns before it fails.
NEAR = 0.95
# Pixels that may differ before a screen counts as changed. The simulator draws the same
# frame every run in the same image, so none (spec #041: loosen only if runs disagree).
TOLERANCE = 0
DIFF_RED = b"\xff\x00\x00"


def differing(a, b):
    """The indexes of the pixels that differ between two same-sized RGB images."""
    return [i for i in range(0, len(a), 3) if a[i:i + 3] != b[i:i + 3]]


def side_by_side(approved, new, changed, size):
    """approved | new | the new screen dimmed, with the changed pixels in red."""
    diff = bytearray(b // 3 for b in new)
    for i in changed:
        diff[i:i + 3] = DIFF_RED
    gap = b"\x40\x40\x40" * 8
    rows = []
    for y in range(size):
        part = slice(y * size * 3, (y + 1) * size * 3)
        rows.append(approved[part] + gap + new[part] + gap + bytes(diff[part]))
    return size * 3 + 16, b"".join(rows)


def contact_sheet(images, columns=4):
    """Every image at half size, in a grid."""
    size = images[0][0] // 2
    rows_needed = (len(images) + columns - 1) // columns
    width, height = columns * size, rows_needed * size
    sheet = bytearray(width * height * 3)
    for n, (full, pixels) in enumerate(images):
        ox, oy = (n % columns) * size, (n // columns) * size
        for y in range(size):
            src = pixels[(2 * y) * full * 3:(2 * y + 1) * full * 3]
            half = bytearray(size * 3)
            for channel in range(3):
                half[channel::3] = src[channel::6][:size]
            start = ((oy + y) * width + ox) * 3
            sheet[start:start + size * 3] = half
    return width, height, bytes(sheet)


def check_memory(rows):
    """Holds screens.csv's rows to BUDGETS. Returns (one "name,used of budget" per screen over,
    one "kind,peak of budget (share)" per kind near its budget, peak bytes per kind)."""
    over, peaks = [], {}
    for row in rows:
        kind = "glance" if row["screen"] == "glance" else "app"
        used = int(row["used"])
        peaks[kind] = max(peaks.get(kind, 0), used)
        budget = BUDGETS.get(kind)
        if budget is not None and used > budget:
            over.append(f"{row['state']}-{row['screen']},{used / 1024:.1f} KB of {budget // 1024}")
    near = []
    for kind, budget in BUDGETS.items():
        peak = peaks.get(kind, 0)
        if NEAR * budget < peak <= budget:
            near.append(f"{kind},{peak / 1024:.1f} KB of {budget // 1024} ({100 * peak / budget:.0f}%)")
    return over, near, peaks


def compare(new_dir, approved_dir, label=""):
    """The problem lines, the warning lines and the summary line. label (a set's folder) goes in
    each line."""
    with open(os.path.join(new_dir, "screens.csv"), newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    over, near, peaks = check_memory(rows)
    prefix = f"{label}/" if label else ""
    problems = [f"OVER BUDGET,{prefix}{line}" for line in over]
    images, changed_count = [], 0
    names = set()
    for row in rows:
        file = f"{row['state']}-{row['screen']}"
        name = prefix + file
        names.add(file)
        size, _, pixels = png.read_png(os.path.join(new_dir, file + ".png"))
        images.append((size, pixels))
        approved_path = os.path.join(approved_dir, file + ".png")
        if not os.path.exists(approved_path):
            problems.append(f"NEW,{name},no approved image")
            changed_count += 1
            continue
        a_size, a_height, approved = png.read_png(approved_path)
        if (a_size, a_height) != (size, size):
            problems.append(f"CHANGED,{name},size {a_size}x{a_height} to {size}x{size}")
            changed_count += 1
            continue
        changed = [] if approved == pixels else differing(approved, pixels)
        if len(changed) > TOLERANCE:
            width, joined = side_by_side(approved, pixels, changed, size)
            png.write_png(os.path.join(new_dir, file + "-diff.png"), width, size, joined)
            problems.append(f"CHANGED,{name},{len(changed)} pixels,see {name}-diff.png")
            changed_count += 1
    if os.path.isdir(approved_dir):
        for file in sorted(os.listdir(approved_dir)):
            if file.endswith(".png") and file[:-4] not in names:
                problems.append(f"MISSING,{prefix}{file[:-4]},approved but not captured")
    if images:
        png.write_png(os.path.join(new_dir, "contact.png"), *contact_sheet(images))
    warnings = [f"NEAR BUDGET,{prefix}{line}" for line in near]
    summary = f"SCREENS,{label + ',' if label else ''}{len(rows)} checked,{changed_count} changed"
    for kind in ("glance", "app"):
        if kind in peaks:
            budget = BUDGETS.get(kind)
            of = f" of {budget // 1024}" if budget else ""
            summary += f",{kind} peak {peaks[kind] / 1024:.1f} KB{of}"
    return problems, warnings, summary


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--device", default=DEFAULT_DEVICE, choices=sorted(SETS), help="the screen set")
    parser.add_argument("--new", help="the captured screens (default: bin/new/, or bin/new/<watch>/)")
    parser.add_argument("--approved", help="the approved ones (default: approved/, or approved/<watch>/)")
    args = parser.parse_args(argv)
    new, approved = set_dirs(args.device)
    problems, warnings, summary = compare(args.new or new, args.approved or approved, SETS[args.device]["folder"])
    for line in problems + warnings:
        print(line)
    print(summary)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
