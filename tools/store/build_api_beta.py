"""Build the API apps for the store: Weekly Points (apps/weekly), in a store listing of its own (weekly-app).

    Build-Api-Beta.cmd            # dist\\store\\weekly\\WeeklyPoints.iq, from the commit checked out here
    Build-Api-Beta.cmd --widget   # dist\\store\\weekly-widget\\WeeklyWidget.iq, the same for older watches

The app has to be tried from the store, since only a store install gets phone settings, and so a
box to paste the Personal API key into. It isn't merged while it's on trial, and build_store.py
rightly refuses anything that isn't a tagged release on main. So this builds a separate app with
its own ID ("weekly" in app_ids.json) and its own data, beside the daily beta. It can't build the
beta's or the release's file: it reads neither ID except to check that its own differs.

The name on the watch comes from ~/.garmin/weekly_app_name.txt (weekly_widget_name.txt for the
widget) when that file exists, since the owner's own name for it may be one the repo can't hold
(D-042); else it's the repo's.

The rest is build_store.py's: the ID swap, the export and the read-back of the ID from the
finished file. The version to type is 0.3.<when the commit was made> (beta_version),
and the watch shows the same number under Settings, Version.
Upload Weekly Points with 'Beta App' ticked, so only the owner's account sees it. The widget's
listing is public: leave it unticked.

Stdlib only, like the other tools. Exit code 0 means the file was built and checked.
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from xml.sax.saxutils import escape

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_store as bs  # noqa: E402

# The build's channel (tools/gen_shared.py), and its listing in app_ids.json.
CHANNEL = "api"
FORM = "weekly"
WIDGET = "weekly-widget"
# Each listing's upload file and the file with the owner's name for it. Its app is in apps/<form>.
FILES = {FORM: ("WeeklyPoints.iq", "weekly_app_name.txt"), WIDGET: ("WeeklyWidget.iq", "weekly_widget_name.txt")}
# Both apps take their name from Weekly Points' strings.
STRINGS = os.path.join("apps", "weekly", "resources", "strings", "strings.xml")
REPO_NAME = ">Weekly Points</string>"
NAME_DIR = os.path.join(os.path.expanduser("~"), ".garmin")
# The alerts' headings, which get the first word of the owner's name, as in "Acme Sleep Goal".
HEADINGS = (">Exercise Goal</string>", ">Sleep Goal</string>")


def read_api_id(path=bs.IDS_FILE, form=FORM):
    """The listing's own ID. Raises bs.StoreError if it's missing, malformed or another app's."""
    bs.read_ids(path)
    with open(path, encoding="utf-8") as f:
        ids = json.load(f)
    value = ids.get(form)
    others = [other for name, other in ids.items() if name != form]
    if not isinstance(value, str) or not bs.APP_ID_RE.fullmatch(value):
        raise bs.StoreError(f"app_ids.json has no valid {form} ID (32 lowercase hex digits).")
    if value in others:
        raise bs.StoreError(f"app_ids.json gives the {form} beta another listing's ID.")
    return value


def own_name(path):
    """The owner's name for the app, or None to keep the repo's."""
    if not os.path.isfile(path):
        return None
    with open(path, encoding="utf-8-sig") as f:
        return f.read().strip() or None


def named(text, name):
    """The strings file's text with the app's name replaced, and its first word put before the
    alerts' headings, if there is one to use."""
    for words in (REPO_NAME, *HEADINGS):
        if text.count(words) != 1:
            raise bs.StoreError(f"{STRINGS} should hold {words} once.")
    if not name:
        return text
    for heading in HEADINGS:
        text = text.replace(heading, f">{escape(name.split()[0])} {heading[1:]}")
    return text.replace(REPO_NAME, f">{escape(name)}</string>")


def beta_version(*committed):
    """0.3.<ten-minute steps from 1 December 2026 to the commit>, from the commit times, oldest
    first. Counting commits would go back down when a branch is squash-merged. A commit in the same
    step as the one before it takes the next number, since the number is all the watch shows."""
    number = -1
    for time in committed:
        number = max((time - 1796083200) // 600, number + 1)
    return f"0.3.{number}"


def edit(path, change):
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(change(text))


def build(form=FORM, key=bs.KEY):
    """Builds the file and returns its path. Raises bs.StoreError on any refusal or failure."""
    file, name_file = FILES[form]
    out = os.path.join(bs.OUT_DIR, form, file)
    app = os.path.join("apps", form)
    name = own_name(os.path.join(NAME_DIR, name_file))
    if os.path.exists(out):
        os.remove(out)
    if bs.git("status", "--porcelain").strip():
        raise bs.StoreError("the tree has uncommitted changes. Commit or drop them first.")
    if not os.path.isfile(key):
        raise bs.StoreError(f"the developer key isn't at {key}.")
    app_id = read_api_id(form=form)
    commit = bs.git("rev-parse", "HEAD").strip()
    version = beta_version(*map(int, bs.git("log", "--first-parent", "--reverse", "--since=2026-12-01T00:00:00Z",
                                            "--format=%ct", commit).split()))
    temp = tempfile.mkdtemp(prefix="pointtally_api_")
    source = os.path.join(temp, "src")
    checked = False
    try:
        bs.git("worktree", "add", "--detach", "--quiet", source, commit)
        gen_shared = os.path.join(source, "tools", "gen_shared.py")
        # Before the edits below, so Build.mc's commit isn't marked dirty.
        if subprocess.run([sys.executable, gen_shared, "--channel", CHANNEL, "--number", version], cwd=source,
                          stdout=subprocess.DEVNULL, check=False).returncode != 0:
            raise bs.StoreError("tools/gen_shared.py failed (see above).")
        if form == WIDGET and subprocess.run([sys.executable, os.path.join(source, "tools", "gen_weekly_light.py")],
                                             cwd=source, check=False).returncode != 0:
            raise bs.StoreError("tools/gen_weekly_light.py failed (see above).")
        edit(os.path.join(source, app, "manifest.xml"), lambda text: bs.swap_id(text, app_id))
        jungle = os.path.join(source, app, "monkey.jungle")
        edit(os.path.join(source, STRINGS), lambda text: named(text, name))
        print(f"Building {form} from {commit[:7]} ...", flush=True)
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
    print(f"{form} upload file: {out} ({os.path.getsize(out) // 1024} KB)")
    print(f"  App ID {app_id}; {len(parts)} part numbers; commit {commit[:7]}")
    print(f"  Version to type into the upload form: {version}")
    if name is None:
        print(f"  It keeps the repo's name: there's none in {os.path.join(NAME_DIR, name_file)}.")
    if form == WIDGET:
        print("  Its own listing, which is public: leave 'Beta App' unticked.")
    else:
        print("  Its own listing, never the daily beta's. Tick 'Beta App' when uploading it.")
    return out


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--widget", action="store_true", help="the build for older watches (weekly-widget)")
    args = parser.parse_args(argv)
    try:
        build(WIDGET if args.widget else FORM)
    except bs.StoreError as error:
        print(f"Build-Api-Beta: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
