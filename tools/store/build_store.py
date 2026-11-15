"""Build the store upload file from a release tag (build-store, 021).

    Build-Store.cmd                  # dist\\store\\Tally.iq, from the tag v<version>, the store's ID
    Build-Store.cmd -Beta            # dist\\store\\Tally-beta.iq, with the beta's own ID
    Build-Store.cmd -Tag v1.0.0      # another release tag

The store knows the app by its ID, so both IDs were made once and live in app_ids.json next to
this file: this tool only reads them, and stops on a missing or malformed one rather than make
another (a new ID would be a new app that no install could update to). The repo's manifest keeps
its own ID for the kit and development builds; the store's ID goes only into a temporary copy.

It refuses uncommitted changes, a tag that doesn't exist or doesn't match its Version.mc, and a
beta version for the real build (the beta form takes any release). It checks the tag out into a
temporary worktree, swaps the ID into that copy's manifest, makes the generated rules there, runs
tools/ci/store_export.py --local with the developer key (outside the repo), then reads the ID
back out of the finished file. Last, it prints the version to type into the upload form: the
manifest has none, Version.mc holds it.

Stdlib only, like the other tools. Exit code 0 means the file was built and checked.
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(REPO, "tools"))
sys.path.insert(0, os.path.join(REPO, "tools", "ci"))
import store_export  # noqa: E402
import version as versions  # noqa: E402

IDS_FILE = os.path.join(HERE, "app_ids.json")
MANIFEST = os.path.join("apps", "glance", "manifest.xml")
JUNGLE = os.path.join("apps", "glance", "monkey.jungle")
VERSION_MC = os.path.join("shared", "source", "Version.mc")
OUT_DIR = os.path.join(REPO, "dist", "store")
KEY = os.path.join(os.path.expanduser("~"), ".garmin", "developer_key.der")
APP_ID_RE = re.compile(r"[0-9a-f]{32}")
# The application element's id attribute, the only 32-hex id in the manifest.
MANIFEST_ID_RE = re.compile(r'(<iq:application\b[^>]*?\sid=")([0-9a-fA-F]{32})(")')
FORMS = ("release", "beta")


class StoreError(Exception):
    """A reason not to build, worded for the person running it."""


def read_ids(path=IDS_FILE):
    """{"release": id, "beta": id} from app_ids.json. Raises StoreError if anything is off."""
    restore = "Restore it from git (git checkout origin/main -- tools/store/app_ids.json); never make new IDs."
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except FileNotFoundError:
        raise StoreError(f"{os.path.basename(path)} is missing. {restore}") from None
    except (OSError, ValueError) as error:
        raise StoreError(f"{os.path.basename(path)} can't be read ({error}). {restore}") from None
    ids = {}
    for form in FORMS:
        value = data.get(form) if isinstance(data, dict) else None
        if not isinstance(value, str) or not APP_ID_RE.fullmatch(value):
            raise StoreError(f"{os.path.basename(path)} has no valid {form} ID (32 lowercase hex digits). {restore}")
        ids[form] = value
    if ids["release"] == ids["beta"]:
        raise StoreError(f"{os.path.basename(path)} gives the release and the beta the same ID. {restore}")
    return ids


def manifest_id(manifest_text):
    """The app ID in a manifest's text. Raises StoreError unless there is exactly one."""
    found = MANIFEST_ID_RE.findall(manifest_text)
    if len(found) != 1:
        raise StoreError(f"the manifest should have one application ID, and has {len(found)}.")
    return found[0][1].lower()


def swap_id(manifest_text, app_id):
    """The manifest's text with its application ID replaced by app_id."""
    manifest_id(manifest_text)
    return MANIFEST_ID_RE.sub(lambda m: m.group(1) + app_id + m.group(3), manifest_text, count=1)


def version_problems(version, beta):
    """Why this version can't be built in this form: [] when it can."""
    parts = versions.parse(version)
    if parts is None:
        return [f"version {version!r} isn't MAJOR.MINOR.PATCH with an optional -bN."]
    if parts[3] is not None and not beta:
        return [f"{version} is a beta version, and the store's real listing takes only a release "
                f"(Release.cmd -Final, then Release.cmd -Tag). For the store beta: Build-Store.cmd -Beta."]
    return []


def form_version(version):
    """(the version as it is, a numbers-only one for a form that takes only numbers, or None).

    X.Y.Z-bN becomes X.Y.(Z*100+N), so betas keep rising: 1.0.0-b4 is 1.0.4, 1.0.1-b2 is 1.0.102."""
    major, minor, patch, beta = versions.parse(version)
    if beta is None:
        return version, None
    return version, f"{major}.{minor}.{patch * 100 + beta}"


def iq_contents(path):
    """(the app ID, the product IDs) in a built .iq's manifest.xml."""
    with zipfile.ZipFile(path) as archive:
        root = ET.fromstring(archive.read("manifest.xml"))
    app = next((el for el in root.iter() if el.tag.split("}")[-1] == "application"), None)
    if app is None:
        raise StoreError("the built file's manifest has no application element.")
    products = sorted({el.get("id") for el in root.iter() if el.tag.split("}")[-1] == "product" and el.get("id")})
    return (app.get("id") or "").lower(), products


def git(*args, cwd=REPO, check=True):
    done = subprocess.run(["git", *args], cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                          errors="replace", check=False)
    if check and done.returncode != 0:
        raise StoreError(f"git {' '.join(args)} failed: {done.stdout.strip()}")
    return done.stdout


def build(beta=False, tag=None, key=KEY, out_dir=OUT_DIR, allow_beta_version=False):
    """Builds the file and returns its path. Raises StoreError on any refusal or failure.

    allow_beta_version is for checking the real form against a beta tag by hand; nothing passes it."""
    form = "beta" if beta else "release"
    if git("status", "--porcelain").strip():
        raise StoreError("the tree has uncommitted changes. Commit or drop them first.")
    ids = read_ids()
    with open(os.path.join(REPO, MANIFEST), encoding="utf-8") as f:
        kit_id = manifest_id(f.read())
    if kit_id in ids.values():
        raise StoreError("app_ids.json repeats the manifest's own ID, which the kit keeps.")
    app_id = ids[form]
    if not os.path.isfile(key):
        raise StoreError(f"the developer key isn't at {key}.")
    tag = tag or f"v{versions.read()}"
    if git("rev-parse", "--verify", "--quiet", f"refs/tags/{tag}", check=False).strip() == "":
        raise StoreError(f"there's no tag {tag}. Release it first (Release.cmd, then Release.cmd -Tag), "
                         f"and git fetch --tags.")
    temp = tempfile.mkdtemp(prefix="pointtally_store_")
    source = os.path.join(temp, "src")
    try:
        git("worktree", "add", "--detach", "--quiet", source, tag)
        version = versions.read(os.path.join(source, VERSION_MC))
        if tag != f"v{version}":
            raise StoreError(f"the tag {tag} holds version {version}, so it isn't that release's tag.")
        problems = version_problems(version, beta=beta or allow_beta_version)
        if problems:
            raise StoreError(problems[0])
        manifest = os.path.join(source, MANIFEST)
        with open(manifest, encoding="utf-8", newline="") as f:
            text = f.read()
        with open(manifest, "w", encoding="utf-8", newline="") as f:
            f.write(swap_id(text, app_id))
        subprocess.run([sys.executable, os.path.join(source, "tools", "gen_shared.py")], cwd=source, check=True,
                       stdout=subprocess.DEVNULL)
        out = os.path.join(out_dir, "Tally-beta.iq" if beta else "Tally.iq")
        print(f"Building the {form} upload file from {tag} ...", flush=True)
        if store_export.run(key, out, os.path.join(source, JUNGLE), local=True):
            raise StoreError("the export failed (see above).")
        found_id, products = iq_contents(out)
        if found_id != app_id:
            os.remove(out)
            raise StoreError(f"the built file carries the ID {found_id}, not the {form} ID {app_id}; it was deleted.")
    finally:
        git("worktree", "remove", "--force", source, check=False)
        shutil.rmtree(temp, ignore_errors=True)
        git("worktree", "prune", check=False)
    as_is, numbers = form_version(version)
    print("")
    print(f"Store upload file ({form}): {out} ({os.path.getsize(out) // 1024} KB)")
    print(f"  App ID {app_id}, {len(products)} watches: {', '.join(products)}")
    print(f"  Version to type into the upload form: {as_is}")
    if numbers:
        print(f"  If the form takes numbers only, type {numbers} instead (unchecked: no beta version has been typed yet).")
    if beta:
        print("  Tick 'Beta App' when uploading it.")
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description="Build the store upload file from a release tag.")
    parser.add_argument("-Beta", "--beta", dest="beta", action="store_true",
                        help="the store beta, with its own app ID; takes a beta version too")
    parser.add_argument("-Tag", "--tag", dest="tag", help="the release tag (default: v<Version.mc's version>)")
    args = parser.parse_args(argv)
    try:
        build(beta=args.beta, tag=args.tag)
    except StoreError as error:
        print(f"Build-Store: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
