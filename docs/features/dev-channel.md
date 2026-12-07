# dev-channel — Tell the dev build apart from the store app

**Issue:** #238
**Roadmap:** `dev-channel` · **Area:** tooling · **Branch:** `feat-dev-channel`

## In short

- The sideloaded build looks, logs and is documented as "dev".

## Where it sits

- Needs first: nothing; the store app is live
- Affects: every agent reading a watch log or your reports
- Next: an agent builds it in one PR

## Changes

- Sideloaded app is Tally Dev, icon with an orange DEV badge.
- Its notifications say Tally Dev, so double alerts are clear.
- Its Version row shows the build, like 1.0.1 dev 3f2a9c1.
- Every log line's version says dev, beta or release.
- The store app looks exactly as it does today.
- A watch pull lists each app's log and which build wrote it.
- One page tells agents which build is which.
- Stale notes about old log names get fixed or moved.
- A store release needs a beta of it first, unless you allow skipping.

## Your call

1. Builds are called dev, beta, release? **Decided (7 Dec):** yes
2. Dev name and badge? **Decided (7 Dec):** Tally Dev, orange DEV corner badge
3. Keep the dev build's data? **Decided (7 Dec):** yes, never wipe or reinstall it
4. Friends' kit? **Decided (7 Dec):** untouched and dormant; used only when you ask
5. Size? **Decided (7 Dec):** one item, small spec, built carefully
6. Pulled logs stay in one folder, named by build? **Decided (7 Dec):** yes
7. Your daily app? **Decided (7 Dec):** the store beta
8. A kit built later says Tally Dev? **Decided (7 Dec):** yes, accepted while dormant
9. Store version row stays plain, like 1.0.1? **Decided (7 Dec):** yes
10. Release without a beta first? **Decided (7 Dec):** only when you say so, each time

## Not doing

- Changing any app ID, or reinstalling the dev build.
- Changing the store app's name, icon or screenshots.
- Marking the widget or the API test build.
- Reviving or changing the friends' kit.

## Risks

- Sessions and scoring: none, no rule or Storage change.
- Memory: a few bytes for the build label; checked by the glance memory check.
- Existing installs: dev keeps its ID, so its data stays; checked on the watch.
- Dev look reaching the store: blocked by the store build's own check.
- An untested release: the store build stops without a beta first.

## Done when

- Your watch shows Tally Dev with the badge, beside PointTally.
- Dev's old weeks are still there.
- A fresh agent answers the ten build questions right, first time.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**On the watch (VA5, via `Deploy-Watch.cmd -Project glance`)**
- [ ] The app list and glance carousel show "Tally Dev" with the DEV badge; the store install still shows "PointTally" with the plain icon.
- [ ] The dev install keeps its data: weeks before the deploy are still in the week view, and the log is still `ReconSpike.TXT`.
- [ ] A step notification from dev is titled "Tally Dev".
- [ ] Settings → Version and Settings → Health show `1.0.1 dev <sha>`.

**Builds and the store**
- [ ] `HEALTH` lines end in `<version>+dev.<sha7>[-dirty]` for any repo build, and `<version>+beta` / `<version>+release` for `Build-Store.cmd` builds (unit test on the formatter; CI).
- [ ] `Build-Store.cmd` (and `-Beta`) builds with the release name and plain icon and refuses a file holding the dev name or a dev channel (test in `tools/ci/test_ci.py` with the fake worktree given the new files).
- [ ] The screens tour, store assets and approved screens are unchanged (CI screens line: no change).
- [ ] The widget and API builds are unchanged (compile check; their resource paths don't list the channel folder).
- [ ] `Build-Store.cmd` (release) refuses a version with no beta tag `v<x.y.z>-bN` on GitHub, naming the flag; `-SkipBeta` builds it anyway and prints that the beta was skipped (tests in `test_ci.py`).
- [ ] `tools/ci/changes.py` treats the channel folder as glance and store input; `test_ci.py` updated, including the strings-not-store-input assertion.
- [ ] `version.py`, `repo_checks.py` and `release.ps1` still only accept the plain `x.y.z(-bN)?` in `Version.mc` (unchanged tests pass).

**Watch tools**
- [ ] `pull_watch.ps1` saves the dev log also as `watch_data\logs\TALLYDEV.TXT` and writes `watch_data\logs\BUILDS.txt`: one line per glance log pulled, with build (dev/beta/release/store-unknown), on-watch name, saved name, last `HEALTH` time and version (test in `test_kit.ps1` or a Python test).
- [ ] `quality_report.py` names its sources `dev` and `store-<name>` (old `kit` still accepted for `--source`), parses `+channel` suffixes without dropping the version, adds a `channel` ledger column (old ledgers load), and prints which build it read in its first line (`test_quality_report.py`).

**Agent context**
- [ ] `docs/CHANNELS.md` exists and CLAUDE.md links it in a short "Builds on the watch" section with the one rule: say which build a log or report is from.
- [ ] The stale lines the baseline quiz found are fixed (list below), and CLAUDE.md's glance log-name history moves to `CHANNELS.md`.
- [ ] A fresh Sonnet agent, given only the repo, answers the ten quiz questions below correctly with high confidence, reading at most 4 files for any one answer. Record its result in Verification.

### Approach

**One switch, default dev.** Add `apps/glance/channel/dev/` holding `strings.xml` (AppName "Tally Dev") and the badged launcher icons in `56/`, `54/`, `40/`. The glance jungle appends it last per device (later path wins, as `icons/54` does today), through one jungle variable, e.g. `channel = channel/dev`. `build_store.py` rewrites that one line in its temporary worktree to drop the overlay, beside the ID swap at `build_store.py:248-252`. Release name and icon stay in `resources/` and `icons/`, so `screens.jungle`, `catalogue.jungle`, the widget and the API (which list only those) keep the release look without changes.
- Verify first that monkeyc accepts a duplicate *string* id across resource paths (drawables are known to work). If it doesn't, move AppName into `channel/release/` and `channel/dev/` and give `screens.jungle` and `catalogue.jungle` the release one.
- `store_export.py` fails on the "launcher icon … scaled" warning: give the badge icons the exact sizes.

**Badge drawing.** Extend `tools/store/launcher_icon.py` with a `dev` variant (same icon, orange DEV corner badge) so `--write` regenerates the badged pngs and its "same as / differs" check covers them. The 500 px and 128 px store icons keep coming from the plain drawing.

**Build label.** Keep `Version.mc` plain: every version parser is strict (`version.py:27`, `repo_checks.py:317`, `build_store.py:97,243`). `tools/gen_shared.py` gains `--channel dev|beta|release` (default dev) and writes `apps/glance/gen/build/Build.mc`: `(:background, :glance) module Build { const CHANNEL; const COMMIT; const LABEL; }`, commit from `git rev-parse --short=7 HEAD` plus `-dirty`. Only the glance jungle lists `gen/build` (not widget or API). `build_store.py:254` passes `--channel beta|release`. `Journal.mc:273` logs `Version.VERSION + "+" + Build.LABEL`; `Settings.mc:286` and `HealthView.mc:42` show `VERSION + " dev " + COMMIT` for dev, plain otherwise. `Notify.mc:12` takes its title from the channel. Mind the SDK's string-hash label bug when adding literals.
- Rejected: a suffix inside `Version.mc` (breaks every parser and the README check); a separate HEALTH column (shifts `watch_checks.py`'s column reads and old logs).

**Logs.** Keep `watch_data\logs\` as the watch's LOGS mirror: the field's `POINTTALLY*` and crash logs live there and `check_sessions.py` reads it. Instead of channel folders (the issue's first idea, Your call 6), `pull_watch.ps1` adds the `TALLYDEV.TXT` copy and `BUILDS.txt`. Beta and release can't be told apart from the watch side (both get generated names); `BUILDS.txt` reads the build from the log's last `HEALTH` suffix and says `store-unknown` for logs from before this change.
- `quality_report.py:300`: split `+...` off before `parse`, keep the channel. `log_sources` (`:367-384`): rename source `kit` → `dev`. `crash_apps` (`:1080`) adds "Tally Dev".

**Docs.** `docs/CHANNELS.md`: a table (build, app ID or where it lives, how it gets on the watch, name in the app list, file and log name on the watch, saved as, data kept apart), then the shipping flow and rules: the store beta is the user's daily driver (assume it when they report something, unless the pull says otherwise) and dev is an archive of older weeks; `-SkipBeta` only on the user's own say-so for that release; never change the manifest ID to fix a store problem; the store IDs are in `tools/store/app_ids.json`; dev and the friends' kit are the same app; ask which build when the user reports something and the pull doesn't settle it; the kit is dormant. README: a line under "For developers" on the dev marking; fix the store line.

**The beta gate.** Shipping flow: dev sideload to try a change → merge → `Release.cmd -Beta`, `Build-Store.cmd -Beta`, upload → wear it → `Release.cmd -Final`, `Build-Store.cmd`, upload. `build_store.py` (release form only) lists the GitHub tags it already trusts and refuses when no `v<x.y.z>-b<N>` exists for the version, unless `--skip-beta` (`Build-Store.cmd -SkipBeta`). `CHANNELS.md` and CLAUDE.md say agents pass it only when the user's own message in that conversation says to skip the beta for that release; a past permission never carries over. Rejected: gating in `Release.cmd -Final` (the build is the last step before the upload, and the one that reads tags already).

### Existing paths this mirrors

- The ID swap in `build_store.py` is the existing "store differs from repo" path: the channel swap sits beside it, in the same temporary worktree, with the same read-back check after the build.
- `icons/54` and `icons/40` overriding `resources/` is the existing per-device override; the channel overlay uses the same later-path-wins rule.
- `gen_shared.py` already writes generated, gitignored sources every build path runs (sim, deploy, CI, store); `Build.mc` rides the same step, so no build path can miss it.
- `pull_watch.ps1`'s `TALLYSTORE_<name>` copy is the existing "save a log under a clear name" path; `TALLYDEV.TXT` mirrors it.

### Baseline quiz (7 Dec)

A fresh Sonnet agent, repo only, before this change. The same ten questions are the acceptance test.

1. How many glance builds can be on the watch, and what are they? (medium; release/beta only in the store spec)
2. Each build's app ID and where it's defined? (high, but needed the store spec and manifest)
3. "The glance app showed X today": which build? (low; nothing says)
4. Which watch log is dev's, which the store's, and where are they saved? (high)
5. Which build does `quality_report.py` read by default? (high)
6. Can `Deploy-Watch.cmd -Project glance` overwrite a store install? (high)
7. How is a store upload made; can dev reach the store? (medium-high)
8. Is the friends' kit dev or store? (high)
9. Does the logged version tell you the build? (high: no)
10. Stale or contradictory notes? Found: COMMANDS.md says Deploy creates `TALLY.TXT` and the report reads only `RECONSPIKE*`/`TALLY*`; README says not in the store yet; SHARING.md's open log-name check; CLAUDE.md's Deploy line names the field's path only; its watch paths (`POINTTALLY.TXT`, `PointTally.SET`) read as general; its Status never mentions the store.

Most likely mistakes: reading a dev log as the store's, assuming the user means dev, expecting data in `TALLY.TXT`, trusting the version, hunting the store IDs in the manifest.

### Rollback

Revert the PR. The dev install keeps its ID either way, so a redeploy restores the plain name and icon with its data. Store builds made before the revert carried no dev resources (the check guarantees it).

### Verification

- 7 Dec: baseline quiz run (above); code map of every touch point done.
- 7 Dec: spec agreed in chat; Your call 6 to 10 decided.
