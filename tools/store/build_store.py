"""Build the store upload file from a release tag (build-store, 021).

    Build-Store.cmd                  # dist\\store\\release\\Tally.iq: the tag v<version>, the store's ID
    Build-Store.cmd -Beta            # dist\\store\\beta\\Tally.iq, with the beta's own ID
    Build-Store.cmd -Tag v1.0.0      # another release tag
    Build-Store.cmd -SkipBeta        # a release with no beta before it: only when the user says so

The store knows the app by its ID, so both IDs were made once and live in app_ids.json next to
this file: this tool only reads them, and stops on a missing or malformed one rather than make
another (a new ID would be a new app that no install could update to). The repo's manifest keeps
its own ID for the kit and development builds; the store's ID goes only into a temporary copy.

It builds only a real release: the tag must be the one GitHub has (Release.cmd -Tag makes and
pushes it), on a commit merged into origin/main, and match its own Version.mc. A tag made by hand
on an unmerged branch is refused, with no way round it. It also refuses uncommitted changes, a
beta version for the real build, and a release for the beta (so the beta's versions keep
rising). It checks the tag out into a temporary worktree, swaps the ID into that copy's
manifest (for the release, it also hides Settings' Health and Write log there: DevItems.mc,
hide-dev-settings), makes the generated rules there, runs tools/ci/store_export.py --local with the
developer key (outside the repo), then reads the ID back out of the finished file (a 7-Zip
archive, read with Windows' tar). Last, it prints the version to type into the upload form: the
manifest has none, Version.mc holds it. A beta's is numbers only (1.0.0-b5 is typed as 1.0.5,
the user's choice, 15 Nov), and the beta listing keeps that style for good.

The store's builds are never marked as dev (dev-channel, docs/CHANNELS.md). Every repo build is
the dev build: the glance jungle adds channel/dev (the name Tally Dev and the DEV-badged icon),
and gen_shared.py writes a Build.mc that says dev. So in the temporary copy this tool strips every
channel/dev path from the jungle, asks gen_shared.py for a beta or release Build.mc, and after
the export reads each .prg back out of the file and deletes the file if one still holds the dev
name. A tag from before dev-channel has neither, and builds as it always did.

The store beta carries a green BETA badge on its icon (beta-badge), so it's told apart from the
release on the watch; its name stays PointTally. Before the strip, the beta form turns each
channel/dev/<size> icon path into channel/beta/<size>, and refuses if a resource path is left
without one. A tag from before beta-badge has no channel/beta folder, and its beta keeps the
plain icon. The release never names channel/beta.

A release also needs a beta of its version first (decided 7 Dec): a v<version>-bN tag on GitHub,
so what reaches everyone has been worn as the store beta. -SkipBeta builds it anyway, and an agent
passes it only when the user has said, for that release, to skip the beta.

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
# Whether Settings lists Health and Write log (hide-dev-settings): the release form turns it off.
DEV_ITEMS_MC = os.path.join("apps", "glance", "source", "DevItems.mc")
DEV_ITEMS_ON = "const SHOWN = true;"
DEV_ITEMS_OFF = "const SHOWN = false;"
JUNGLE = os.path.join("apps", "glance", "monkey.jungle")
VERSION_MC = os.path.join("shared", "source", "Version.mc")
OUT_DIR = os.path.join(REPO, "dist", "store")
KEY = os.path.join(os.path.expanduser("~"), ".garmin", "developer_key.der")
APP_ID_RE = re.compile(r"[0-9a-f]{32}")
# The application element's id attribute: the manifest's only 32-hex id.
MANIFEST_ID_RE = re.compile(r'(<iq:application\b[^>]*?\sid=")([0-9a-fA-F]{32})(")')
FORMS = ("release", "beta")
# dev-channel: the dev build's resource folders, and the name they give it.
DEV_FOLDER = "channel/dev"
DEV_PATH_RE = re.compile(r";\s*channel/dev/[^;\s]*")
DEV_NAME = b"Tally Dev"
# beta-badge: the store beta's badged icons, one folder per size as in channel/dev.
BETA_FOLDER = "channel/beta"
DEV_ICON_RE = re.compile(r";\s*channel/dev/(\d+)(?=[;\s]|$)")
BUILD_MC = os.path.join("apps", "glance", "gen", "shared", "Build.mc")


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


def hide_dev_items(source_text):
    """DevItems.mc's text with the developer items turned off. Raises StoreError unless the
    switch is there exactly once, so a release can't ship them by a renamed line."""
    if source_text.count(DEV_ITEMS_ON) != 1:
        raise StoreError(f"{DEV_ITEMS_MC} should hold '{DEV_ITEMS_ON}' once, so the release can hide Health "
                         f"and Write log; a tag from before hide-dev-settings can't be built for the store.")
    return source_text.replace(DEV_ITEMS_ON, DEV_ITEMS_OFF)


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
    if parts[3] is not None and parts[3] >= 100:
        return [f"{version}: a beta's number must stay under 100, or its upload-form version "
                f"(X.Y.(Z*100+N)) would run into the next patch's."]
    return []


def form_version(version):
    """The version to type into the upload form.

    A release as it is. A beta numbers only (the user's choice, 15 Nov): X.Y.Z-bN becomes
    X.Y.(Z*100+N), so betas keep rising: 1.0.0-b4 is 1.0.4, 1.0.1-b2 is 1.0.102. N stays under 100
    (version_problems), or it would collide with the next patch's betas."""
    major, minor, patch, beta = versions.parse(version)
    if beta is None:
        return version
    return f"{major}.{minor}.{patch * 100 + beta}"


def strip_dev(jungle_text):
    """The jungle's text with every channel/dev resource path taken out, so the build keeps the
    plain name and icon. Raises StoreError if a channel/dev path is still there after."""
    stripped = DEV_PATH_RE.sub("", jungle_text)
    left = [line for line in stripped.splitlines()
            if DEV_FOLDER in line and not line.lstrip().startswith("#")]
    if left:
        raise StoreError(f"the jungle still names {DEV_FOLDER} after stripping it ({left[0].strip()}), so the "
                         "file would look like the dev build. Keep channel/dev paths last on their line, after a ';'.")
    return stripped


def beta_icons(jungle_text):
    """The jungle's text with each channel/dev/<size> icon path turned into channel/beta/<size>,
    for the store beta's BETA badge; strip_dev then takes out the dev name. Raises StoreError if
    a resource path line is left without a beta icon, so no watch gets the plain one."""
    swapped = DEV_ICON_RE.sub(lambda m: f";{BETA_FOLDER}/{m.group(1)}", jungle_text)
    bare = [line for line in swapped.splitlines() if ".resourcePath" in line
            and not line.lstrip().startswith("#") and BETA_FOLDER not in line]
    if bare:
        raise StoreError(f"the jungle line '{bare[0].strip()}' has no channel/dev/<size> icon to swap for the "
                         f"beta's badged one, so that watch's beta would show the release's icon.")
    return swapped


def dev_marked(prgs):
    """The names of the built .prg files that hold the dev build's name: [] when none do."""
    return [name for name, data in prgs if DEV_NAME in data]


def beta_tags(ls_remote, version):
    """The beta tags of `version` (v1.0.1-b1, v1.0.1-b2, ...) in `git ls-remote --tags` output."""
    pattern = re.compile(rf"refs/tags/(v{re.escape(version)}-b\d+)$")
    found = set()
    for line in ls_remote.splitlines():
        _, _, ref = line.strip().partition("\t")
        m = pattern.match(ref.strip())
        if m:
            found.add(m.group(1))
    return sorted(found, key=lambda tag: versions.sort_key(tag[1:]))


def check_beta_first(version, skip_beta):
    """A release needs a beta of its version on GitHub first, unless skip_beta (the user's own
    say-so for this release). Returns the beta tags found. Raises StoreError when there's none."""
    status, listed = run_git("ls-remote", "--tags", "origin", f"refs/tags/v{version}-b*")
    if status != 0:
        raise StoreError(f"couldn't ask GitHub for {version}'s beta tags: {listed.strip()}")
    found = beta_tags(listed, version)
    if not found and not skip_beta:
        raise StoreError(f"{version} has had no store beta (no v{version}-bN tag on GitHub), and a release goes "
                         f"out as a beta first. Release.cmd -Beta, Build-Store.cmd -Beta, upload and wear it, then "
                         f"release. Only if the user has said to skip the beta for this release: Build-Store.cmd -SkipBeta.")
    return found


def remote_tag_commit(ls_remote, tag):
    """The commit a tag names in `git ls-remote origin refs/tags/<tag> refs/tags/<tag>^{}` output.

    An annotated tag (Release.cmd -Tag makes those) lists the tag object and, as <ref>^{}, the
    commit it points at; a lightweight one lists the commit alone. None when origin hasn't it."""
    refs = {}
    for line in ls_remote.splitlines():
        sha, _, ref = line.strip().partition("\t")
        if sha and ref:
            refs[ref.strip()] = sha.strip().lower()
    return refs.get(f"refs/tags/{tag}^{{}}") or refs.get(f"refs/tags/{tag}")


def run_git(*args, cwd=REPO):
    """(exit status, output) of a git command."""
    done = subprocess.run(["git", *args], cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                          errors="replace", check=False)
    return done.returncode, done.stdout


def check_tag(tag):
    """The commit of a released tag. Raises StoreError unless the tag is GitHub's and on main."""
    how = "Release.cmd -Tag tags the merged release on main and pushes the tag"
    status, _ = run_git("fetch", "--quiet", "origin", "main")
    if status != 0:
        raise StoreError("couldn't fetch origin/main, so the tag can't be checked against GitHub. "
                         "Check the connection and try again.")
    status, listed = run_git("ls-remote", "origin", f"refs/tags/{tag}", f"refs/tags/{tag}^{{}}")
    if status != 0:
        raise StoreError(f"couldn't ask GitHub for the tag {tag}: {listed.strip()}")
    remote = remote_tag_commit(listed, tag)
    status, local = run_git("rev-parse", "--verify", "--quiet", f"refs/tags/{tag}^{{commit}}")
    local = local.strip().lower() if status == 0 else ""
    if not remote:
        hint = (f" The local {tag} was made by hand: delete it (git tag -d {tag})." if local else "")
        raise StoreError(f"GitHub has no tag {tag}, so it isn't a release.{hint} Release it first "
                         f"(Release.cmd, merge its PR, then Release.cmd -Tag: {how}).")
    if not local:
        raise StoreError(f"there's no local tag {tag}, though GitHub has one: git fetch --tags, then try again.")
    if local != remote:
        raise StoreError(f"the local tag {tag} points at {local[:7]}, but GitHub's at {remote[:7]}. Use GitHub's: "
                         f"git tag -d {tag}, then git fetch --tags.")
    status, _ = run_git("merge-base", "--is-ancestor", local, "origin/main")
    if status != 0:
        raise StoreError(f"the tag {tag} is on a commit that isn't merged into origin/main, so it isn't a release. "
                         f"{how}.")
    return local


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


def read_iq_prgs(path):
    """[(name, bytes)] for every .prg inside a built .iq."""
    try:
        listed = subprocess.run([tar(), "-tf", path], stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
    except OSError as error:
        raise StoreError(f"couldn't run tar to read the built file back: {error}") from None
    names = [n for n in listed.stdout.decode("utf-8", errors="replace").splitlines() if n.lower().endswith(".prg")]
    if listed.returncode != 0 or not names:
        raise StoreError(f"couldn't list the .prg files in the built file: {listed.stderr.decode(errors='replace').strip()}")
    prgs = []
    for name in names:
        done = subprocess.run([tar(), "-xOf", path, name], stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
        if done.returncode != 0:
            raise StoreError(f"couldn't read {name} back out of the built file: {done.stderr.decode(errors='replace').strip()}")
        prgs.append((name, done.stdout))
    return prgs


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
    status, output = run_git(*args, cwd=cwd)
    if check and status != 0:
        raise StoreError(f"git {' '.join(args)} failed: {output.strip()}")
    return output


def build(beta=False, tag=None, key=KEY, out_dir=OUT_DIR, skip_beta=False):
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
    commit = check_tag(tag)
    temp = tempfile.mkdtemp(prefix="pointtally_store_")
    source = os.path.join(temp, "src")
    checked = False
    try:
        # The checked commit, not the tag's name, so the tag can't move in between.
        git("worktree", "add", "--detach", "--quiet", source, commit)
        try:
            version = versions.read(os.path.join(source, VERSION_MC))
        except (OSError, ValueError) as error:
            raise StoreError(f"the tag {tag} has no version to read ({error}).") from None
        if tag != f"v{version}":
            raise StoreError(f"the tag {tag} holds version {version}, so it isn't that release's tag.")
        problems = version_problems(version, beta)
        if problems:
            raise StoreError(problems[0])
        betas = [] if beta else check_beta_first(version, skip_beta)
        manifest = os.path.join(source, MANIFEST)
        with open(manifest, encoding="utf-8", newline="") as f:
            text = f.read()
        with open(manifest, "w", encoding="utf-8", newline="") as f:
            f.write(swap_id(text, app_id))
        if not beta:
            dev_items = os.path.join(source, DEV_ITEMS_MC)
            try:
                with open(dev_items, encoding="utf-8", newline="") as f:
                    text = f.read()
            except FileNotFoundError:
                text = ""
            hidden = hide_dev_items(text)
            with open(dev_items, "w", encoding="utf-8", newline="") as f:
                f.write(hidden)
        products = [el.get("id") for el in ET.parse(manifest).iter() if el.tag.split("}")[-1] == "product"]
        jungle = os.path.join(source, JUNGLE)
        with open(jungle, encoding="utf-8", newline="") as f:
            text = f.read()
        badged = beta and os.path.isdir(os.path.join(source, "apps", "glance", *BETA_FOLDER.split("/")))
        if badged:
            text = beta_icons(text)
            for size in sorted(set(re.findall(r"channel/beta/(\d+)", text))):
                if not os.path.isfile(os.path.join(source, "apps", "glance", "channel", "beta", size, "drawables.xml")):
                    raise StoreError(f"{BETA_FOLDER}/{size} has no badged icon (py tools/store/launcher_icon.py "
                                     f"--beta), so that watch's beta would show the release's icon.")
        elif any(BETA_FOLDER in line for line in text.splitlines() if not line.lstrip().startswith("#")):
            raise StoreError(f"the jungle names {BETA_FOLDER}, so the {form} would carry the beta's badge.")
        with open(jungle, "w", encoding="utf-8", newline="") as f:
            f.write(strip_dev(text))
        gen_shared = os.path.join(source, "tools", "gen_shared.py")
        with open(gen_shared, encoding="utf-8") as f:
            # A tag from before dev-channel has no --channel, and no Build.mc to set.
            channel_args = ["--channel", form] if "--channel" in f.read() else []
        if subprocess.run([sys.executable, gen_shared, *channel_args], cwd=source,
                          stdout=subprocess.DEVNULL, check=False).returncode != 0:
            raise StoreError(f"the tag {tag}'s tools/gen_shared.py failed (see above).")
        build_mc = os.path.join(source, BUILD_MC)
        if os.path.exists(build_mc):
            with open(build_mc, encoding="utf-8") as f:
                if f'const CHANNEL = "{form}";' not in f.read():
                    raise StoreError(f"the generated Build.mc doesn't say {form}, so the file would log as the dev build.")
        print(f"Building the {form} upload file from {tag} ...", flush=True)
        if store_export.run(key, out, os.path.join(source, JUNGLE), local=True):
            raise StoreError("the export failed (see above); nothing was kept.")
        found_id, parts = iq_contents(read_iq_manifest(out))
        if found_id != app_id:
            raise StoreError(f"the built file carries the ID {found_id}, not the {form} ID {app_id}; it was deleted.")
        marked = dev_marked(read_iq_prgs(out))
        if marked:
            raise StoreError(f"{marked[0]} in the built file holds the dev build's name ({DEV_NAME.decode()}); "
                             f"it was deleted.")
        checked = True
    finally:
        # Only a file whose ID was read back survives.
        if not checked and os.path.exists(out):
            os.remove(out)
        git("worktree", "remove", "--force", source, check=False)
        shutil.rmtree(temp, ignore_errors=True)
        git("worktree", "prune", check=False)
    print("")
    print(f"Store upload file ({form}): {out} ({os.path.getsize(out) // 1024} KB)")
    print(f"  App ID {app_id}; {len(products)} watches ({', '.join(products)}), {len(parts)} part numbers")
    if beta:
        print(f"  Version to type into the upload form: {form_version(version)} (that is {version})")
        print("  The beta listing keeps this numbers-only style for good, and a beta's number stays under 100.")
        print("  Tick 'Beta App' when uploading it.")
        if not badged:
            print(f"  {tag} is from before beta-badge: this beta keeps the plain icon.")
    else:
        print(f"  Version to type into the upload form: {form_version(version)}")
        if betas:
            print(f"  Worn as the store beta first: {', '.join(betas)}")
        else:
            print(f"  No beta of {version} was released first: skipped with -SkipBeta.")
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description="Build the store upload file from a release tag.")
    parser.add_argument("-Beta", "--beta", dest="beta", action="store_true",
                        help="the store beta, with its own app ID, from a beta version (1.0.0-bN)")
    parser.add_argument("-Tag", "--tag", dest="tag", help="the release tag (default: v<Version.mc's version>)")
    parser.add_argument("-SkipBeta", "--skip-beta", dest="skip_beta", action="store_true",
                        help="build a release that had no store beta first: only when the user says so for this release")
    args = parser.parse_args(argv)
    if args.beta and args.skip_beta:
        print("Build-Store: -SkipBeta is for a release; a beta is never skipped.", file=sys.stderr)
        return 1
    try:
        build(beta=args.beta, tag=args.tag, skip_beta=args.skip_beta)
    except StoreError as error:
        print(f"Build-Store: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
