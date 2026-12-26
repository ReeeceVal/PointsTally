# Commands

Run from the repo root. The `.cmd` files are Windows shortcuts (they also work by double-click);
on Linux or macOS see [Linux and macOS](#linux-and-macos-docker) below. With no `-Project`, a
shortcut works on the data field; the product is `-Project glance`.

| Command | What it does |
|---|---|
| `./Sim.cmd open` | Build, restart the simulator, load the field |
| `./Sim.cmd open -Demo` | Same, with a fake live session (`-DemoHr 140 -DemoMinutes 20`; add `-DemoKmh 10` for a run, `-DemoSport 2` for a ride) |
| `./Sim.cmd close` | Close the simulator |
| `./Sim.cmd test` | Build and run the unit tests |
| `./Sim.cmd build` | Only build `apps\field\bin\PointTally.prg` |
| `./Deploy-Watch.cmd` | Build and copy to the watch (`-NoBuild` skips the build). Unplug to install |
| `./Check-Watch.cmd` | Copy logs and FIT files off the watch, report missed sessions and weekly totals, then the glance app's quality report. A vívoactive 4 with PointTally Widget goes into `watch_data\widget\` and gets only the quality report |
| `py tools/fit_session.py <file.fit>` | Show a FIT file's session: start, elapsed, avg HR, sport, distance, avg speed |
| `py tools/test_check_sessions.py` | Tests for the missed-workout check |
| `./Sim.cmd test -Project glance` | Build and run the glance app's unit tests (its own and the shared rules') |
| `./Sim.cmd open -Project glance` | Load the glance app (`Tally.prg`) in the simulator (Simulation → Trigger Background Event) |
| `./Sim.cmd open -Project glance -Demo` | Same, with a demo week seeded: a range, an unknown session, a manual entry, past weeks |
| `./Sim.cmd open -Project glance -Device fenix7x` | Any of the glance app's actions for another watch in its manifest (`fr165`, `fr165m`, `fenix7x`, `vivoactive6`); its builds go to `bin\<device>\` |
| `./Sim.cmd screens -Project glance -Device fenix7x` | Capture every screen of the screens tour on this PC into `tools\screens\bin\<device>\`, to look at another watch by hand (CI compares one watch per screen type, `tools/screens/compare.py`'s `SETS`) |
| `./Deploy-Watch.cmd -Project glance` | Put the dev build of the glance app (Tally Dev, `docs/CHANNELS.md`) on the watch, alongside the field and any store install, and create its `TALLY.TXT` log (on a watch that had the spike, it logs to `ReconSpike.TXT` instead). Unplug to install |
| `py tools/gen_shared.py` | Regenerate the glance app's annotated copies of `shared/source/*.mc` and its `Build.mc`, which says dev and the commit (`--channel beta\|release` for the store; the builds do this) |
| `py tools/quality_report.py --builds watch_data\logs` | Write `BUILDS.txt`: which build wrote each pulled log (the watch pull does this) |
| `py tools/store/launcher_icon.py --dev` | Redraw the dev build's badged launcher icons from the plain ones (`apps\glance\channel\dev\`) |
| `py tools/store/launcher_icon.py --beta` | Redraw the store beta's green BETA-badged launcher icons from the plain ones (`apps\glance\channel\beta\`) |
| `py tools/store/rings_icon.py --write` | Redraw Weekly Points' and its widget's two-ring icons (`apps\weekly\icons\`, `apps\weekly-widget\icons\`) and their store icons (`tools\store\assets\weekly-icon.png`, `weekly-icon-beta.png`) |
| `py tools/quality_report.py` | Quality report (#032): rebuilt sessions against the FIT files, the calibration ledger (`watch_data\quality\sessions.csv`), capture and health (reads a store install's `TALLYSTORE_<name>*` once it has logged, else the dev build's `TALLYDEV_*`; `--source dev\|store\|<name>` picks one, and the first line says which build it read; or `TALLYWIDGET*` with the widget's wider band when that's the only log; `--app glance\|widget` overrides). Ledger rows say which app rebuilt them, and each app is calibrated apart |
| `py tools/test_quality_report.py` | Tests for the quality report and the generated shared files |
| `py tools/store/assets.py` | Make the store page's icon, the beta listing's icon (`icon-beta.png`, with the green BETA badge), two on-watch icons (128 px: 24-bit and 64-colour), banner and five screenshots into `tools/store/assets/`: the approved screens and `tools/store/screens/` in the simulator's watch pictures (`--approved <folder>` for another set; needs Pillow, numpy and the SDK's device files and fonts). The banner's tagline leaves out the programme's name; `--upload` writes the banner to upload, naming it, to `dist\store\banner.png` (gitignored), taking the name from `PROGRAMME_SHORT` (else `PROGRAMME`) in `%USERPROFILE%\.garmin\store-vars.env` as `Fill-Store.cmd` does (`--vars` for another file); `py tools/test_store_assets.py` checks them against the store's limits |
| `py tools/personal_api.py token\|fetch\|probe\|watch` | Garmin's Personal API, on the PC (`personal-api`): `token` checks the key (`~/.garmin/personal_api_key` or `GARMIN_PERSONAL_API_KEY`, never printed), `fetch` stores the pulled workouts' summaries so the quality report adds an API average HR column (Check-Watch runs it when a key exists), `probe` measures response sizes and history depth, `watch` (run right after saving a workout) times how long it takes to appear, into `watch_data\personal_api\arrival.csv` |
| `py tools/test_personal_api.py` | Tests for the Personal API script, offline |
| `py tools/alert_report.py` | Weekly Points' alerts, and its workout estimates beside Garmin's figures (Check-Watch.cmd runs it) |
| `py tools/test_alert_report.py` | Tests for the alert report |
| `./Check-Repo.cmd` | Run the CI checks locally, with a compile of the Monkey C the branch touches (`-MonkeyC` runs both apps' simulator unit tests instead) |
| `py tools/ci/compile_check.py local` | Just the compile: the strict test build of each app the branch touches, the screens build, and the glance app's other watch models, with no simulator (`all` for both apps) |
| `./CI-Test.cmd` | Run the unit tests and screens in GitHub's CI (`fast-test-loop`): push, use the PR's run for HEAD or start a manual one, wait, then print each app's result, failed tests and the screens line; full log in `bin\ci\<run>.log`. Exit 0 passed, 1 failed, 2 only the screens changed. `--no-push`, `--new` (a fresh run, for example after a flaky one), `--watches` (a fresh run that also checks every listed watch and its screens, as a release does), `--run <id>` |
| `gh workflow run ci.yml --ref <branch> -f weekly-watches=types` | Check Weekly Points on many watches in GitHub's CI (#022, only when this asks): one of each kind of screen, `all` for every watch it lists, or IDs like `fr255,venu3`. `older:` in front, as in `older:types` or `older:vivoactive4`, checks the build for older watches (`apps\weekly-widget\`) instead. The run's `weekly-watches-page` artifact is one page of pictures |
| `./Catalogue.cmd` | The screen catalogue (`screen-catalogue`): push, capture every glance-app screen on every watch in CI (only when this asks), and open one page showing each with what it should show. A number the app gets differently is marked red. `--new`, `--run <id>`, `--from <dir>`, `--no-open`. Situations and their expected numbers are in `tools\screens\catalogue\states.json` |
| `./Approve-Screens.cmd` | After a red Screens run: download its screens (every screen set that changed), list the changes, open each contact sheet, approve and commit (`-Yes -NoOpen` for agents after a look, `-Run <id>`) |
| `./Build-Kit.cmd` | Build the friends' kit (#042) into `dist\Tally-kit-<version>.zip`: `Tally.prg` per watch in `tools\kit\models.json` (`TallyWidget.prg` for a model whose `app` is `widget`), the installer, and *How to install.html*. Only from a clean, tagged release (`git checkout v<version>` first); `-Draft` builds anyway to try it out, as `<version>-<commit>-DRAFT` |
| `./Build-Store.cmd` | Build the store upload file (`build-store`) into `dist\store\release\Tally.iq` from the tag `v<version>` (`-Tag v1.0.0` for another), with the store's app ID from `tools\store\app_ids.json` swapped into a temporary copy of the manifest, and Settings' Health and Write log turned off in that copy's `DevItems.mc` (`hide-dev-settings`; every other build keeps them). `-Beta` builds `dist\store\beta\Tally.iq` with the beta's own ID, from a beta version only. Takes only a tag GitHub has (as `Release.cmd -Tag` pushes it) on a commit merged into `origin/main`; refuses a dirty tree and the wrong kind of version for the form; reads the ID back out of the file and prints the version to type into the upload form (a beta's numbers only: `1.0.0-b5` is `1.0.5`). It builds the store's look (`dev-channel`: strips `channel/dev` from the jungle, `Build.mc` says beta or release) and deletes a file whose `.prg` still holds "Tally Dev". A release needs a `v<version>-bN` tag on GitHub first; `-SkipBeta` builds one without, only on the user's own say-so for that release (`docs/CHANNELS.md`). Tests in `py tools/ci/test_ci.py` |
| `./Fill-Store.cmd` | Fill the store words' placeholders (`app-rename`, D-042): writes each text box of `tools\store\listing.md`, and `privacy.md`, to its own .txt in `dist\store\text\` (clearing the old ones), from the `KEY=value` lines in `%USERPROFILE%\.garmin\store-vars.env` (`--vars` for another file). Writes nothing if the file is missing or a placeholder has no value, names the missing keys, never prints a value, and refuses < or > in the listing's boxes. Tests in `py tools/test_fill_listing.py` |
| `./Release.cmd -Beta` | Release the next version (#046): sets it in `shared\source\Version.mc` and the README on a `release/v<version>` PR (`-Here` commits it on the current branch instead, for that branch's PR to carry; `-Final` for the store release, `-Patch`/`-Minor`/`-Major` to start a new version's betas, `-DryRun`). Merge it, then `./Release.cmd -Tag` tags the release |
| `py tools/version.py` | Print the apps' version (`next --beta`, `check`); tests in `py tools/test_version.py` |
| `dist\Tally-kit-...\Install-Tally.cmd -Show 4` | Draw one installer screen without a watch (`1`–`10`, `ready`, `installing`, `done`); add `-ReportDir <folder>` when trying a real failure, so the report doesn't land on the Desktop |
| `py tools/kit/capture_screens.py` | Capture the installer's screens into `tools\kit\howto\`, for the how-to (after changing their words) |
| `powershell -NoProfile -File tools\kit\test_kit.ps1` | Tests for the installer's logic: model matching, each model's app, the unzipped check, the report, the problem words |
| `./Check-Repo.cmd -InstallHooks` | Turn on the Git hooks (`commit-msg`, `pre-push`), once per clone |
| `./New-Branch.cmd feat on-watch-settings` | Start `feat/on-watch-settings` from `origin/main` (`-Worktree` for a separate worktree) |
| `./Spec.cmd` | Show a feature spec as a read-only page in the browser: this worktree's spec, else pick from the specs in progress (`Spec.cmd 048` or `Spec.cmd install-cutoff` for one, `--list`, `--no-open` to only print the page's path) |
| `py tools/test_spec.py` | Tests for the spec viewer |
| `py tools/settings_preview.py` | Rewrite `docs/phone-settings-preview.html`, the preview of the phone settings page, after changing the glance app's settings (`--check` only compares; tests in `py tools/test_settings_preview.py`) |
| `./Ship-Docs.cmd <slug> "<subject>"` | Ship uncommitted doc changes as a `docs/<slug>` PR in one step (`-Scope`, `-Body`, `-DryRun`, `-KeepLocal`). Merge it when green |
| `gh pr create --fill` | Open a PR for the pushed branch |
| `gh pr merge --squash --delete-branch` | Merge it once CI is green |
| `./tools/setup_github.ps1` | Apply the GitHub merge settings and the `main` ruleset |

`-Project spike` still works as the old name for `-Project glance`, with a warning.

VS Code: the jungles are in `apps/<app>/`, so set `"monkeyC.jungleFiles": "apps/field/monkey.jungle"`
in `.vscode/settings.json` (or open `apps/field` as the folder).

## Linux and macOS (Docker)

The Windows shortcuts don't run here, but everything CI does does: the SDK, device files and
simulator come in a pinned Docker image (`TESTER_IMAGE` in `.github/workflows/ci.yml`), so you
need only Docker, Python 3 and Git. To start:

```bash
git config core.hooksPath .githooks          # the Git hooks, once per clone
python3 tools/ci/repo_checks.py              # the repo checks
python3 tools/ci/test_ci.py                  # the CI checks' own tests (the other tools/test_*.py likewise)
openssl genrsa -out /tmp/key.pem 4096 && openssl pkcs8 -topk8 -inform PEM -outform DER -in /tmp/key.pem -out /tmp/key.der -nocrypt
KEY=/tmp/key.der TESTER_IMAGE=$(grep -m1 'TESTER_IMAGE:' .github/workflows/ci.yml | awk '{print $2}')
python3 tools/gen_shared.py
docker run --rm -v "$PWD:/app" -v "$KEY:/key.der:ro" -w /app --entrypoint bash "$TESTER_IMAGE" tools/ci/monkeyc.sh glance
```

That throwaway key builds and tests; to put a build on your own watch, sign it with your own
developer key (README, Make it yours). A Claude Code cloud session does the setup itself:
`.claude/hooks/session-start.sh` starts Docker, turns on the hooks and installs CI's ruff.


| Command | What it does |
|---|---|
| `python3 tools/gen_shared.py` | Generate the glance app's copies of the rules (before building it) |
| `docker run --rm -v "$PWD:/app" -v "$KEY:/key.der:ro" -w /app --entrypoint bash "$TESTER_IMAGE" tools/ci/monkeyc.sh glance` | Build an app (`field`, `glance`, `widget` or `api`) and run its unit tests in the simulator. `$KEY` is any DER key, such as a throwaway made the way `ci.yml` makes one |
| `python3 -m ruff check tools` | Python lint, at CI's version |
| `python3 tools/ci/changes.py affected --paths <files>` | Which apps' simulator jobs CI runs for a change (only the apps those paths are built from) |
| `docker run --rm -e SCREENS=1 ... tools/ci/monkeyc.sh glance` | The same for the glance app, then capture its screens and compare them with `tools/screens/approved/` (the summary line says what changed; `tools/screens/bin/new/` has the images) |
| `python3 tools/screens/approve.py` | Accept the captured screens: copy them over the approved ones and rebuild the README's hero strip, to commit with the UI change. `--device fenix7x` (or another set in `compare.py`'s `SETS`) approves that watch's set from `bin/new/<watch>/` into `approved/<watch>/`. It refuses a set whose tour didn't finish (`INCOMPLETE.txt` in its folder) |
| `bash tools/ci/screen_sets.sh` | Inside the same image: build and tour every other screen set (VA6, FR165, fenix 7X), each compared with `tools/screens/approved/<watch>/`. Exit 1 when a build fails or a tour doesn't finish |
| `python3 tools/screens/hero.py [--check]` | Rebuild the README's hero strip from the approved screens (or only check it's current) |

`CONTRIBUTING.md` explains the branch, commit and PR conventions.
