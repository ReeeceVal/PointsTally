"""Build the API beta: a private store listing of its own, from an unmerged branch (api-heart-rate).

    Build-Api-Beta.cmd        # dist\\store\\api\\Tally.iq, from the commit checked out here

The API version has to be tried from the store, since only a store install gets phone settings,
and so a box to paste the Personal API key into. It isn't merged while it's on trial, and
build_store.py rightly refuses anything that isn't a tagged release on main. So this builds a
third, separate app: its own ID ("api" in app_ids.json), its own name (PointTally API) and its
own data, beside the daily beta. It can't build the beta's or the release's file: it reads
neither ID except to check that its own differs, and it writes to dist/store/api/.

Everything else is build_store.py's: the ID swap, the badged icons, the export and the read-back
of the ID from the finished file. The version to type is 0.1.<commits on the branch>, which rises
with every commit. Upload it with 'Beta App' ticked, so only the owner's account sees it.

Stdlib only, like the other tools. Exit code 0 means the file was built and checked.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_store as bs  # noqa: E402

FORM = "api"
OUT = os.path.join(bs.OUT_DIR, FORM, "Tally.iq")
DEV_NAME_PATH = "channel/dev/name"
API_NAME_PATH = "channel/api/name"


def read_api_id(path=bs.IDS_FILE):
    """The API beta's own ID. Raises bs.StoreError if it's missing, malformed or another app's."""
    others = set(bs.read_ids(path).values())
    with open(path, encoding="utf-8") as f:
        value = json.load(f).get(FORM)
    if not isinstance(value, str) or not bs.APP_ID_RE.fullmatch(value):
        raise bs.StoreError(f"app_ids.json has no valid {FORM} ID (32 lowercase hex digits).")
    if value in others:
        raise bs.StoreError(f"app_ids.json gives the {FORM} beta another listing's ID.")
    return value


def api_jungle(text):
    """The jungle's text with the badged beta icons and this app's name in place of the dev ones."""
    named = bs.beta_icons(text).replace(DEV_NAME_PATH, API_NAME_PATH)
    lines = [line for line in named.splitlines()
             if ".resourcePath" in line and not line.lstrip().startswith("#")]
    if not lines or any(API_NAME_PATH not in line for line in lines):
        raise bs.StoreError(f"a jungle resource line has no {DEV_NAME_PATH} to swap for {API_NAME_PATH}, so that "
                            "watch would show the wrong name.")
    return bs.strip_dev(named)


def edit(path, change):
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(change(text))


def build(key=bs.KEY, out=OUT):
    """Builds the file and returns its path. Raises bs.StoreError on any refusal or failure."""
    if os.path.exists(out):
        os.remove(out)
    if bs.git("status", "--porcelain").strip():
        raise bs.StoreError("the tree has uncommitted changes. Commit or drop them first.")
    if not os.path.isfile(key):
        raise bs.StoreError(f"the developer key isn't at {key}.")
    app_id = read_api_id()
    commit = bs.git("rev-parse", "HEAD").strip()
    version = "0.1." + bs.git("rev-list", "--count", commit).strip()
    temp = tempfile.mkdtemp(prefix="pointtally_api_")
    source = os.path.join(temp, "src")
    checked = False
    try:
        bs.git("worktree", "add", "--detach", "--quiet", source, commit)
        gen_shared = os.path.join(source, "tools", "gen_shared.py")
        # Before the edits below, so Build.mc's commit isn't marked dirty.
        if subprocess.run([sys.executable, gen_shared, "--channel", FORM], cwd=source,
                          stdout=subprocess.DEVNULL, check=False).returncode != 0:
            raise bs.StoreError("tools/gen_shared.py failed (see above).")
        edit(os.path.join(source, bs.MANIFEST), lambda text: bs.swap_id(text, app_id))
        jungle = os.path.join(source, bs.JUNGLE)
        edit(jungle, api_jungle)
        print(f"Building the API beta from {commit[:7]} ...", flush=True)
        if bs.store_export.run(key, out, jungle, local=True):
            raise bs.StoreError("the export failed (see above); nothing was kept.")
        found_id, parts = bs.iq_contents(bs.read_iq_manifest(out))
        if found_id != app_id:
            raise bs.StoreError(f"the built file carries the ID {found_id}, not {app_id}; it was deleted.")
        marked = bs.dev_marked(bs.read_iq_prgs(out))
        if marked:
            raise bs.StoreError(f"{marked[0]} in the built file holds the dev build's name; it was deleted.")
        checked = True
    finally:
        if not checked and os.path.exists(out):
            os.remove(out)
        bs.git("worktree", "remove", "--force", source, check=False)
        shutil.rmtree(temp, ignore_errors=True)
        bs.git("worktree", "prune", check=False)
    print("")
    print(f"API beta upload file: {out} ({os.path.getsize(out) // 1024} KB)")
    print(f"  App ID {app_id}; {len(parts)} part numbers; commit {commit[:7]}")
    print(f"  Version to type into the upload form: {version}")
    print("  Its own listing, never the daily beta's. Tick 'Beta App' when uploading it.")
    return out


def main():
    try:
        build()
    except bs.StoreError as error:
        print(f"Build-Api-Beta: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
