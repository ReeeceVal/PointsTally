"""Fill the store text's placeholders, ready to paste:  py tools/store/fill_listing.py

The store words in listing.md and privacy.md keep placeholders such as {{PROGRAMME}} for values
the repo must never hold (D-042). This reads those values from a vars.env file kept outside the
repo, and writes each of the listing's text boxes (Name, Description, What's new) and the privacy
note to its own .txt in dist/store/text/, with every placeholder filled.

vars.env holds one KEY=value per line; blank lines and lines starting with # are skipped, and
quotes around a value are dropped. Its default place is ~/.garmin/store-vars.env, next to the
developer key; --vars points elsewhere. Nothing is written if the file is missing or a placeholder
has no value, and the values themselves are never printed.
"""
import argparse
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
LISTING = os.path.join(HERE, "listing.md")
PRIVACY = os.path.join(HERE, "privacy.md")
OUT = os.path.join(ROOT, "dist", "store", "text")
DEFAULT_VARS = os.path.join(os.path.expanduser("~"), ".garmin", "store-vars.env")

PLACEHOLDER = re.compile(r"\{\{([A-Z0-9_]+)\}\}")
BOX = re.compile(r"^## (.+?)\s*\n+```text\n(.*?)\n```", re.M | re.S)
FORBIDDEN = "<>"  # the store form refuses them (listing.md)


class FillError(Exception):
    pass


def read_vars(text):
    """KEY=value lines to a dict. Blank lines and # comments are skipped, quotes dropped."""
    values = {}
    for n, line in enumerate(text.splitlines(), start=1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        key, sep, value = line.partition("=")
        key, value = key.strip(), value.strip()
        if not sep or not re.fullmatch(r"[A-Z0-9_]+", key):
            raise FillError(f"vars.env line {n} isn't KEY=value with an upper-case KEY")
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        values[key] = value
    return values


def boxes(listing):
    """The listing's text boxes as (file name, text), in order: name.txt, description.txt, ..."""
    found = []
    for heading, text in BOX.findall(listing):
        slug = re.sub(r"[^a-z0-9]+", "-", heading.lower().replace("'", "")).strip("-")
        found.append((slug + ".txt", text + "\n"))
    if not found:
        raise FillError("found no ```text boxes in listing.md")
    return found


def fill(pieces, values):
    """Fill every placeholder in each (name, text). Raises with every missing key at once."""
    given = {key for key, value in values.items() if value}
    missing = sorted({key for _, text in pieces for key in PLACEHOLDER.findall(text)} - given)
    if missing:
        raise FillError("no value for " + ", ".join(missing))
    filled = [(name, PLACEHOLDER.sub(lambda m: values[m.group(1)], text)) for name, text in pieces]
    for name, text in filled:
        if name != "privacy.txt" and any(c in text for c in FORBIDDEN):
            raise FillError(f"{name} would hold < or >, which the store form refuses")
    return filled


def needed_keys(pieces):
    return sorted({key for _, text in pieces for key in PLACEHOLDER.findall(text)})


def run(vars_path, out_dir, listing_path=LISTING, privacy_path=PRIVACY):
    with open(listing_path, encoding="utf-8") as f:
        pieces = boxes(f.read())
    with open(privacy_path, encoding="utf-8") as f:
        pieces.append(("privacy.txt", f.read()))
    if not os.path.isfile(vars_path):
        raise FillError(f"no values file at {vars_path}. Make it with one line per key:\n"
                        + "\n".join(f"  {key}=..." for key in needed_keys(pieces)))
    with open(vars_path, encoding="utf-8-sig") as f:
        filled = fill(pieces, read_vars(f.read()))
    os.makedirs(out_dir, exist_ok=True)
    for old in os.listdir(out_dir):  # a box renamed or removed since last time leaves no stale copy
        if old.endswith(".txt"):
            os.remove(os.path.join(out_dir, old))
    for name, text in filled:
        with open(os.path.join(out_dir, name), "w", encoding="utf-8") as f:
            f.write(text)
    return [name for name, _ in filled]


def main(argv=None):
    parser = argparse.ArgumentParser(description="Fill the store text's placeholders.")
    parser.add_argument("--vars", default=DEFAULT_VARS, help=f"values file (default {DEFAULT_VARS})")
    parser.add_argument("--out", default=OUT, help="folder for the .txt files")
    parser.add_argument("--no-open", action="store_true", help="don't open the folder afterwards")
    args = parser.parse_args(argv)
    try:
        names = run(args.vars, args.out)
    except FillError as e:
        print(f"Nothing written: {e}", file=sys.stderr)
        return 1
    print(f"Wrote {', '.join(names)} to {args.out}")
    if not args.no_open and hasattr(os, "startfile"):
        os.startfile(args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
