"""Put a Personal API key into PointTally API's settings file, for a sideloaded watch
(api-watch-spike). A sideloaded app gets no phone settings, and the key is too long to type on
the watch, so the key travels in the settings file the watch reads at GARMIN\\Apps\\SETTINGS.

    py tools/api_key.py placeholder               print the placeholder to paste in the simulator
    py tools/api_key.py patch <template> <out>    write <out>: <template> with your key in it

The settings file's format is Garmin's and undocumented, so this never decodes it. Once, in the
simulator, PointTally API's "Personal API key" is set to the placeholder (KEY_CHARS "~"), and
the simulator writes its settings file (%TEMP%\\com.garmin.connectiq\\GARMIN\\APPS\\SETTINGS\\
the glance app's .SET). `patch` swaps the key in for the placeholder, padded with "~" to the same length,
so every length the file records stays true; the app strips the padding (ApiState.unpad). The
template holds no key, so it can be shared, and the friends' kit installer can do the same swap.

The key comes from personal_api.py's places (~/.garmin/personal_api_key or
GARMIN_PERSONAL_API_KEY). This script never prints the key, and never overwrites a file unless
told to with --replace. Stdlib only, like the other tools.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from personal_api import HOWTO, describe_key, find_key  # noqa: E402

# ApiState.KEY_CHARS and ApiState.PAD in apps/glance/source/ApiState.mc.
KEY_CHARS = 200
PAD = "~"
EXIT_NO_KEY = 2
EXIT_BAD = 1


class KeyFileError(Exception):
    """A template or key this can't use, with nothing secret in its message."""


def placeholder():
    return PAD * KEY_CHARS


def encodings_of(text):
    """The ways the settings file might hold a string: UTF-8 (ASCII here) or UTF-16."""
    return {"utf-8": text.encode("ascii"), "utf-16-le": text.encode("utf-16-le"),
            "utf-16-be": text.encode("utf-16-be")}


def patched(template, key):
    """`template`'s bytes with `key`, padded to KEY_CHARS, in place of the placeholder."""
    if not key:
        raise KeyFileError("the key is empty")
    if len(key) > KEY_CHARS:
        raise KeyFileError(f"the key is {len(key)} characters, more than the {KEY_CHARS} the placeholder holds")
    if not key.isascii() or any(ch.isspace() for ch in key):
        raise KeyFileError("the key has spaces or characters outside ASCII; copy it again")
    if key.endswith(PAD):
        raise KeyFileError(f"the key ends in {PAD!r}, which the app would strip as padding")
    found = []
    for name, marker in encodings_of(placeholder()).items():
        count = template.count(marker)
        if count:
            found.append((name, marker, count))
    if not found:
        raise KeyFileError(f"the template has no placeholder ({KEY_CHARS} x {PAD!r}); set the key to it in "
                           "the simulator first (py tools/api_key.py placeholder)")
    if len(found) > 1 or found[0][2] > 1:
        raise KeyFileError("the template has the placeholder more than once; make a fresh one")
    name, marker, _ = found[0]
    value = (key + PAD * (KEY_CHARS - len(key))).encode(name if name != "utf-8" else "ascii")
    assert len(value) == len(marker)
    return template.replace(marker, value)


def write_new(path, data, replace=False):
    if os.path.exists(path) and not replace:
        raise KeyFileError(f"{path} already exists; pass --replace to overwrite it")
    with open(path, "wb") as f:
        f.write(data)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="command", required=True)
    sub.add_parser("placeholder", help="print the placeholder to paste into the simulator's setting")
    p = sub.add_parser("patch", help="write a settings file with your key in it")
    p.add_argument("template", help="the simulator's settings file, made with the placeholder")
    p.add_argument("out", help="the settings file to write, for GARMIN\\Apps\\SETTINGS\\the glance app's .SET")
    p.add_argument("--replace", action="store_true", help="overwrite <out> if it exists")
    args = ap.parse_args(argv)

    if args.command == "placeholder":
        print(placeholder())
        return 0
    key = find_key()
    if key is None:
        print(HOWTO, file=sys.stderr)
        return EXIT_NO_KEY
    try:
        with open(args.template, "rb") as f:
            template = f.read()
        write_new(args.out, patched(template, key), args.replace)
    except (KeyFileError, OSError) as exc:
        print(f"api_key: {exc}", file=sys.stderr)
        return EXIT_BAD
    print(f"Wrote {args.out} with your key ({describe_key(key)}). Copy it to the watch as "
          "GARMIN\\Apps\\SETTINGS\\the glance app's .SET, next to the installed app.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
