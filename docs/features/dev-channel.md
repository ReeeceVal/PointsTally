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
- [x] The app list and glance carousel show "Tally Dev" with the DEV badge; the store install still shows "PointTally" with the plain icon.
- [x] The dev install keeps its data: weeks before the deploy are still in the week view, and the log is still `ReconSpike.TXT`.
- [x] A step notification from dev is titled "Tally Dev".
- [x] Settings → Version and Settings → Health show `1.0.1 dev <sha>`.

**Builds and the store**
- [x] `HEALTH` lines end in `<version>+dev.<sha7>[-dirty]` for any repo build, and `<version>+beta` / `<version>+release` for `Build-Store.cmd` builds (unit test on the formatter; CI).
- [x] `Build-Store.cmd` (and `-Beta`) builds with the release name and plain icon and refuses a file holding the dev name or a dev channel (test in `tools/ci/test_ci.py` with the fake worktree given the new files). The beta has carried a green BETA badge since `beta-badge` (#249, docs/CHANNELS.md).
- [x] The screens tour, store assets and approved screens are unchanged (CI screens line: no change).
- [x] The widget and API builds are unchanged (compile check; their resource paths don't list the channel folder).
- [x] `Build-Store.cmd` (release) refuses a version with no beta tag `v<x.y.z>-bN` on GitHub, naming the flag; `-SkipBeta` builds it anyway and prints that the beta was skipped (tests in `test_ci.py`).
- [x] `tools/ci/changes.py` treats the channel folder as glance and store input (it's under `apps/glance/`, and added to `STORE_INPUTS`); `test_ci.py` updated. The strings-not-store-input assertion stands: `resources/strings/` still isn't one.
- [x] `version.py`, `repo_checks.py` and `release.ps1` still only accept the plain `x.y.z(-bN)?` in `Version.mc` (unchanged tests pass).

**Watch tools**
- [x] `pull_watch.ps1` saves the dev log as `TALLYDEV_<name on the watch>` (`TALLYDEV_ReconSpike.TXT`, mirroring `TALLYSTORE_<name>`; a copy beside the original would have been read twice) and writes `watch_data\logs\BUILDS.txt`: every log pulled, with its saved name, on-watch name, build, last `HEALTH` time and version (`py tools/quality_report.py --builds`, tested in `test_quality_report.py`; tried on a copy of the real pull).
- [x] The API test build's settings are no longer taken for a store install (`Kit.psm1`, `test_kit.ps1`), and old pulls' `TALLYSTORE_TallyApi.TXT` is read as the API build's (`test_quality_report.py`).
- [x] `quality_report.py` names its sources `dev` and `store-<name>` (old `kit` still accepted for `--source`), parses `+channel` suffixes without dropping the version, adds a `channel` ledger column (old ledgers load), and prints which build it read in its first line (`test_quality_report.py`).

**Agent context**
- [x] `docs/CHANNELS.md` exists and CLAUDE.md links it in a short "Builds on the watch" section with the one rule: say which build a log or report is from.
- [x] The stale lines the baseline quiz found are fixed (list below), and CLAUDE.md's glance log-name history moves to `CHANNELS.md`.
- [x] A fresh Sonnet agent, given only the repo, answers the ten quiz questions below correctly with high confidence, reading at most 4 files for any one answer. Record its result in Verification.

### Approach

**One switch, default dev.** `apps/glance/channel/dev/` holds `name/strings.xml` (AppName "Tally Dev") and the badged launcher icons in `56/`, `54/`, `40/` (each its own folder, since one folder would define LauncherIcon three times). The glance jungle appends `channel/dev/name` and the right icon folder last on each resource line (later path wins, as `icons/54` does today). `build_store.py` strips every `;channel/dev/...` segment from its temporary copy of the jungle (`strip_dev`), beside the ID swap, and refuses if any is left. Built: monkeyc accepts the duplicate string id, and the built `Tally.prg` holds "Tally Dev" and no "PointTally". Release name and icon stay in `resources/` and `icons/`, so `screens.jungle`, `catalogue.jungle`, the widget and the API (which list only those) keep the release look without changes.
- Verify first that monkeyc accepts a duplicate *string* id across resource paths (drawables are known to work). If it doesn't, move AppName into `channel/release/` and `channel/dev/` and give `screens.jungle` and `catalogue.jungle` the release one.
- `store_export.py` fails on the "launcher icon … scaled" warning: give the badge icons the exact sizes.

**Badge drawing.** `tools/store/launcher_icon.py --dev` draws the badge (orange box, 3 x 5 pixel letters, 1 px per dot at 40 px, 2 px at 54 and 56) over the plain launcher icons *as they are on disk*: the plain pngs already differ from the script's drawing (before this change), so `--write` would have changed them. The 500 px and 128 px store icons keep coming from the plain drawing.

**Build label.** Keep `Version.mc` plain: every version parser is strict (`version.py:27`, `repo_checks.py:317`, `build_store.py:97,243`). `tools/gen_shared.py` gains `--channel dev|beta|release` (default dev) and writes `apps/glance/gen/shared/Build.mc`: `(:background, :glance) module Build` with `CHANNEL`, `COMMIT` (`git rev-parse --short=7 HEAD`, `-dirty`, or `unknown` where Git can't say), `NAME`, `logged()` and `shown()`. It lives in `gen/shared` because every build that compiles the glance app's source (widget, API, screens, catalogue) already lists that folder and needs it; `write()` keeps it and `--check` ignores it (it follows the commit). The widget and API therefore log `+dev.<sha>` too, which is true: they are sideloaded. `build_store.py` passes `--channel beta|release` when the tag's `gen_shared.py` takes it (a tag from before has no `Build.mc`) and checks the result. `Journal.mc` logs `Build.logged()`; `Settings.mc` and `HealthView.mc` show `Build.shown()`. Mind the SDK's string-hash label bug when adding literals.
- Rejected: a suffix inside `Version.mc` (breaks every parser and the README check); a separate HEALTH column (shifts `watch_checks.py`'s column reads and old logs).

**Logs.** Keep `watch_data\logs\` as the watch's LOGS mirror: the field's `POINTTALLY*` and crash logs live there and `check_sessions.py` reads it. Instead of channel folders (the issue's first idea, Your call 6), `pull_watch.ps1` saves the dev logs as `TALLYDEV_<name>` and writes `BUILDS.txt`. Beta and release can't be told apart from the watch side (both get generated names); `BUILDS.txt` reads the build from the log's last `HEALTH` suffix and says `store-unknown` for logs from before this change.
- `quality_report.py`: `split_version` takes `+...` off before `parse`; `log_sources` names the copy `dev` (`kit` still taken by `--source`, and the state file's plain keys stay the dev build's); `crash_apps` adds "Tally Dev"; the ledger's new last column `channel` is dev, beta, release or store.
- Found while trying it on the real pull: `Test-StoreTallySetting` took the API test build (`TallyApi.SET`, same keys) for a store install, so its log was saved as `TALLYSTORE_TallyApi.TXT` and could have been read as the store app's. Fixed in `Kit.psm1`; `store_name` ignores such files from old pulls. The pull also holds logs of store installs that are gone (`GBQA5923.TXT`, `GC3K1411.TXT`, unprefixed); `BUILDS.txt` labels them "install not found".

**Notifications.** `Notify` takes its title from `AppTraits.notifyTitle()`: the glance app's is `Build.NAME`; the API build's stays "PointTally" (it isn't marked).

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
- 7 Dec: built. All 19 Monkey C builds compile (`compile_check.py all`); the built `Tally.prg` holds "Tally Dev" and no "PointTally", so the duplicate AppName overrides. Badge drawn at 40, 54 and 56 px and looked at, enlarged.
- 7 Dec: `read_iq_prgs` tried on a real store file (`Tally-1.0.0-b6.iq`): 8 `.prg` files listed and read, each holding "PointTally" in plain bytes, so the Tally Dev check can see the name.
- 7 Dec: `BUILDS.txt` tried on a copy of the real pull. It found the API build's log saved as a store install's (fixed) and two gone store installs' logs (now labelled).
- 7 Dec: Check-Repo passes (Python, kit and CI tests, lint, compile). `/code-review high`: 5 nits; 4 fixed, the Version row's length left for the watch check.
- 7 Dec: quiz rerun with a fresh Sonnet agent: all ten answered, high confidence on nine (medium-high on the version, because older logs carry no build), at most 4 files per answer. Still easy to slip on: beta and release share the TALLYSTORE_ prefix (only BUILDS.txt or the version tells them apart), and logs from before this change or from gone installs.
- 7 Dec: CI green on the rebased branch (glance 151, widget 45, API 51 tests; screens unchanged). Deployed to the VA5 (`1.0.1 dev bdc4775`); the user checked the name and badge, kept weeks, notification title and Version row: all good.
