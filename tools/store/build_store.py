"""Build the store upload file from a release tag (build-store, 021).

    Build-Store.cmd                  # dist\\store\\release\\Tally.iq: the tag v<version>, the store's ID
    Build-Store.cmd -Beta            # dist\\store\\beta\\Tally.iq, with the beta's own ID
    Build-Store.cmd -Tag v1.0.0      # another release tag

The store knows the app by its ID, so both IDs were made once and live in app_ids.json next to
this file: this tool only reads them, and stops on a missing or malformed one rather than make
another (a new ID would be a new app that no install could update to). The repo's manifest keeps
its own ID for the kit and development builds; the store's ID goes only into a temporary copy.

It refuses uncommitted changes, a tag that doesn't exist or doesn't match its Version.mc, and a
beta version for the real build (and a release for the beta, so the beta's versions keep
rising). It checks the tag out into a
temporary worktree, swaps the ID into that copy's manifest, makes the generated rules there, runs
tools/ci/store_export.py --local with the developer key (outside the repo), then reads the ID
back out of the finished file (a 7-Zip archive, read with Windows' tar). Last, it prints the
version to type into the upload form: the manifest has none, Version.mc holds it.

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
# The application element's id attribute: the manifest's only 32-hex id.
MANIFEST_ID_RE = re.compile(r'(<iq:application\b[^>]*?\sid=")([0-9a-fA-F]{32})(")')
FORMS = ("release", "beta")


class StoreError(Exception):
    """A reason not to build, worded for the person running it."""


def read_ids(path=IDS_FILE):
    """{"release": id, "beta": id} from app_ids.json. Raises StoreError if anything is off."""
    name = os.path.basename(path)
    restore = "Restore it from git (git checkout origin/main -- tools/store/app_ids.json); never make new IDs."
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except FileNotFoundError:
        raise StoreError(f"{name} is missing. {restore}") from None
    except (OSError, ValueError) as error:
        raise StoreError(f"{name} can't be read ({error}). {restore}") from None
    ids = {}
    for form in FORMS:
        value = data.get(form) if isinstance(data, dict) else None
        if not isinstance(value, str) or not APP_ID_RE.fullmatch(value):
            raise StoreError(f"{name} has no valid {form} ID (32 lowercase hex digits). {restore}")
        ids[form] = value
    if ids["release"] == ids["beta"]:
        raise StoreError(f"{name} gives the release and the beta the same ID. {restore}")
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
    if parts[3] is None and beta:
        return [f"{version} is a release, and the store beta takes only beta versions (1.0.0-bN), so "
                f"its versions keep rising. Build the real file: Build-Store.cmd without -Beta."]
    return []


def form_version(version):
    """(the version as it is, a numbers-only one for a form that takes only numbers, or None).

    X.Y.Z-bN becomes X.Y.(Z*100+N), so betas keep rising: 1.0.0-b4 is 1.0.4, 1.0.1-b2 is 1.0.102.
    From b100 on it could collide with the next patch's betas, so there is no suggestion."""
    major, minor, patch, beta = versions.parse(version)
    if beta is None or beta >= 100:
        return version, None
    return version, f"{major}.{minor}.{patch * 100 + beta}"


def iq_contents(manifest_text):
    """(the app ID, the part numbers) in a built .iq's manifest.xml."""
    try:
        root = ET.fromstring(manifest_text)
    except ET.ParseError as error:
        raise StoreError(f"the built file's manifest isn't XML ({error}).") from None
    app = next((el for el in root.iter() if el.tag.split("}")[-1] == "application"), None)
    if app is None:
        raise StoreError("the built file's manifest has no application element.")
    parts = sorted({el.get("partNumber") for el in root.iter()
                    if el.tag.split("}")[-1] == "product" and el.get("partNumber")})
    return (app.get("id") or "").lower(), parts


def tar():
    """A tar that reads 7-Zip archives, as an .iq is: Windows' own (bsdtar), not Git's GNU tar."""
    windows = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "tar.exe")
    return windows if os.path.isfile(windows) else shutil.which("bsdtar") or "tar"


def read_iq_manifest(path):
    """The manifest.xml inside a built .iq."""
    try:
        done = subprocess.run([tar(), "-xOf", path, "manifest.xml"], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              check=False)
    except OSError as error:
        raise StoreError(f"couldn't run tar to read the built file back: {error}") from None
    if done.returncode != 0 or not done.stdout:
        raise StoreError(f"couldn't read manifest.xml back out of the built file (it needs a tar that reads "
                         f"7-Zip: Windows' own, or bsdtar): {done.stderr.decode(errors='replace').strip()}")
    return done.stdout.decode("utf-8", errors="replace")


def git(*args, cwd=REPO, check=True):
    done = subprocess.run(["git", *args], cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                          errors="replace", check=False)
    if check and done.returncode != 0:
        raise StoreError(f"git {' '.join(args)} failed: {done.stdout.strip()}")
    return done.stdout


def build(beta=False, tag=None, key=KEY, out_dir=OUT_DIR):
    """Builds the file and returns its path. Raises StoreError on any refusal or failure."""
    form = "beta" if beta else "release"
    # One file name for both forms, so the .prg inside is Tally.prg as in every other build. An
    # earlier run's file goes first, so a refusal can't leave an old one to pass for this one.
    out = os.path.join(out_dir, form, "Tally.iq")
    if os.path.exists(out):
        os.remove(out)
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
    if not git("rev-parse", "--verify", "--quiet", f"refs/tags/{tag}", check=False).strip():
        raise StoreError(f"there's no tag {tag}. Release it first (Release.cmd, then Release.cmd -Tag), "
                         f"or git fetch --tags.")
    temp = tempfile.mkdtemp(prefix="pointtally_store_")
    source = os.path.join(temp, "src")
    checked = False
    try:
        git("worktree", "add", "--detach", "--quiet", source, tag)
        try:
            version = versions.read(os.path.join(source, VERSION_MC))
        except (OSError, ValueError) as error:
            raise StoreError(f"the tag {tag} has no version to read ({error}).") from None
        if tag != f"v{version}":
            raise StoreError(f"the tag {tag} holds version {version}, so it isn't that release's tag.")
        problems = version_problems(version, beta)
        if problems:
            raise StoreError(problems[0])
        manifest = os.path.join(source, MANIFEST)
        with open(manifest, encoding="utf-8", newline="") as f:
            text = f.read()
        with open(manifest, "w", encoding="utf-8", newline="") as f:
            f.write(swap_id(text, app_id))
        products = [el.get("id") for el in ET.parse(manifest).iter() if el.tag.split("}")[-1] == "product"]
        if subprocess.run([sys.executable, os.path.join(source, "tools", "gen_shared.py")], cwd=source,
                          stdout=subprocess.DEVNULL, check=False).returncode != 0:
            raise StoreError(f"the tag {tag}'s tools/gen_shared.py failed (see above).")
        print(f"Building the {form} upload file from {tag} ...", flush=True)
        if store_export.run(key, out, os.path.join(source, JUNGLE), local=True):
            raise StoreError("the export failed (see above); nothing was kept.")
        found_id, parts = iq_contents(read_iq_manifest(out))
        if found_id != app_id:
            raise StoreError(f"the built file carries the ID {found_id}, not the {form} ID {app_id}; it was deleted.")
        checked = True
    finally:
        # Only a file whose ID was read back survives.
        if not checked and os.path.exists(out):
            os.remove(out)
        git("worktree", "remove", "--force", source, check=False)
        shutil.rmtree(temp, ignore_errors=True)
        git("worktree", "prune", check=False)
    as_is, numbers = form_version(version)
    print("")
    print(f"Store upload file ({form}): {out} ({os.path.getsize(out) // 1024} KB)")
    print(f"  App ID {app_id}; {len(products)} watches ({', '.join(products)}), {len(parts)} part numbers")
    print(f"  Version to type into the upload form: {as_is}")
    if numbers:
        print(f"  If the form takes numbers only, type {numbers} instead (unchecked: no beta version has been typed yet).")
    if beta:
        print("  Tick 'Beta App' when uploading it.")
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description="Build the store upload file from a release tag.")
    parser.add_argument("-Beta", "--beta", dest="beta", action="store_true",
                        help="the store beta, with its own app ID, from a beta version (1.0.0-bN)")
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
