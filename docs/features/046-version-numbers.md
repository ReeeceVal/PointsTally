# 046 — Visible version numbers

**Status:** shipped (merged 29 Oct 2026, #75)
**Roadmap:** `046` · **Area:** tooling · **Branch:** `feat-version-numbers`

## In short

- One version number for all three apps, shown on the watch and in logs.

## Where it sits

- Stage: shipped; 1.0.0-b3 released and its kit built 2 Nov
- Needs first: nothing
- Affects: the friends' kit, the README, and later the store listing
- Next: nothing

## Changes

- Settings ends with a line like "Version 1.0.0-b2"
- Every build before the store is a numbered beta of 1.0.0 (b1, b2…)
- The health screen shows the version too
- The workout field shows it only in its log
- Every log pull says which version wrote each line
- The quality report names the version each session was rebuilt by
- A release command bumps the number and opens its pull request
- The friends' kit is named by version instead of by date
- The README shows the current release, checked automatically

## Your call

1. One number for all three apps? **Decided (28 Oct):** yes, one shared number
2. Who bumps it? **Decided (28 Oct):** a release command, not every change
3. Beta builds marked as betas? **Decided (28 Oct):** yes, every release until the store
4. Where on the watch? **Decided (28 Oct):** Settings and the health screen
5. What is today's build called? **Decided (28 Oct):** 1.0.0-b1; the store release is 1.0.0
6. What does each part mean? **Decided (28 Oct):** after the store, last digit fixes, middle features
7. Betas after the store too, before each release? **Decided (28 Oct):** yes, same way
8. Mark each release in the history, so any version's code can be found? **Decided (28 Oct):** yes
9. Kit builds only from a release, never from loose changes? **Decided (28 Oct):** yes, unless marked draft
10. A build from unreleased changes, on your own watch? **Decided (28 Oct):** last beta's number, unmarked

## Not doing

- A separate marking for unreleased builds on your own watch
- A version on the glance itself: its memory is too tight
- The field's on-watch settings: it shows the version only in its log

## Risks

- Sessions and scoring: none; nothing about scoring changes
- Memory: a few bytes in each app, the glance included
- Existing installs: none; the app keeps its ID and stored data
- Two different builds can share a number between releases (your choice 10)

## Done when

- Settings → Version on the watch matches the release you installed
- The health screen shows the same version
- A log pull shows that version on its health lines
- The kit's zip and installer window show the same number

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**One source**
- [x] The version lives only in `shared/source/Version.mc` as `const VERSION = "1.0.0-b1";`
      in a `Version` module, and `tools/version.py` reads it (regex, stdlib only). No other file
      in the repo holds the number by hand. Repo check.
- [x] The format is `MAJOR.MINOR.PATCH` with an optional `-bN` (N ≥ 1, no leading zero),
      for example `1.0.0-b3`. Repo check rejects anything else (unit test in `tools/ci/`).
- [x] Until #021 ships, the version must carry `-bN`: the repo check rejects a plain
      version while `docs/ROADMAP.md`'s 021 row isn't `done`. Unit test.

**On the watch** (glance app and widget, which share `Settings.mc` and `HealthView.mc`)
- [x] Settings' last item is `Version` with the number as its sublabel; selecting it does
      nothing. Simulator, and both apps' screens tours (approve the new screens).
- [x] The health screen's last row is `Version` / the number. Simulator and screens.
- [x] `HEALTH` lines end with the version as their last column (appended, so old parsers that
      read by position still work). Unit test on `Health.line()`.
- [x] The field prints `VERSION,1.0.0-b1` once before its `SESSION` CSV header. Unit test or
      simulator log; `check_sessions.py` still passes its tests.
- [x] Glance memory stays under the 95% warning (#045). Screens check.

**PC tools**
- [x] `quality_report.py` reads the version from `HEALTH` / `VERSION` lines and adds a
      `version` column to the ledger (appended, blank for old rows). `test_quality_report.py`.
- [x] `check_sessions.py` ignores `VERSION` lines and prints the versions seen. Its tests.
- [x] `build_kit.ps1` names the kit `Tally-kit-<version>` and writes it to `version.txt`, so
      the installer window and the Desktop report show it. Without `-Draft` it refuses unless
      `HEAD` carries the tag `v<version>`; with `-Draft` the name is
      `<version>-<commit>-DRAFT`. `test_kit.ps1`.

**Release command**
- [x] `Release.cmd -Beta` (`tools/release.ps1`): the next beta of the same version
      (`1.0.0-b2` → `1.0.0-b3`). From a plain version it needs `-Patch|-Minor|-Major`
      too, and starts that version's `b1` (`1.0.0` + `-Minor` → `1.1.0-b1`).
      `Release.cmd -Final` drops the suffix (`1.0.0-b3` → `1.0.0`); refused while the
      #021 rule above applies. Unit-test the bump logic in `tools/test_version.py`.
- [x] Each of those, from a clean checkout, bumps `Version.mc` and the README line on a `release/v<new>` branch from `origin/main` in a
      temporary worktree (as `ship_docs.ps1` does), commits `release: v<new>`, pushes, opens
      the PR, prints the next step. `-DryRun` stops before pushing.
- [x] `Release.cmd -Tag`, after the user merges: tags `main`'s squash commit `v<version>` and
      pushes the tag only. Refuses if `main`'s `Version.mc` doesn't match or the tag exists.
- [x] Never pushes a branch to `main`, never merges.

**README**
- [x] One line under the badges: `Current release: 1.0.0-b1`. The repo check fails when it
      differs from `Version.mc`.

### Approach

- **Why `shared/source/Version.mc`, not a root `VERSION` file.** Monkey C can't read files, so
  a text file would need a generator in every build, and the field has none today. A constant
  in `shared/source/` is compiled directly by the field and copied by `gen_shared.py` for the
  glance app and the widget, so it reaches all three apps with no new build step. Tools read
  it by regex, as `quality_report.py` already reads `PointsConfig.mc`.
- **Scope.** `Health.line()` is `(:background, :glance)`, so the glance app's copy of
  `Version.mc` needs both annotations. Teach `gen_shared.py` a per-file override (only
  `Version.mc` gets `(:background, :glance)`), keeping the others `(:background)` only, so
  the rules stay out of glance scope. Check the SDK 9.2.0 string-hash bug if the compiler
  complains.
- **The field.** It gets no on-watch line (the user's call), only the log line. Its memory is
  tight; one short string costs a few bytes.
- **Versioning rule.** Every release before the store is a beta of 1.0.0 (`1.0.0-bN`),
  and the store's first release is `1.0.0` (#021). After that, patch for fixes, minor for
  features, each tried as betas first (`1.1.0-b1`) before its plain release. Ordering:
  `1.0.0-b9` < `1.0.0-b10` < `1.0.0`. Plain SemVer would sort `b10` before `b9` (it compares
  `b10` as text), so `tools/version.py` compares N as a number. Documented in
  `CONTRIBUTING.md`, with the release steps in `COMMANDS.md`.
- **Why `-bN`, not `-beta.N`.** Decided 28 Oct: short enough to fit the Settings sublabel and
  the health row on every screen (`1.0.0-b10` is 9 characters, the same form on screen, in the
  log and in tags), and nothing to shorten for display.
- **The store (#021).** The Connect IQ manifest has no version attribute that we use; the
  store asks for a version when the `.iq` is uploaded. Confirm that at #021 and type the same
  number. Don't add one to the manifests now.
- **Betas until the store.** Decided 28 Oct (first plain numbers, reversed the same day). The
  store's version field may not accept a suffix; only plain versions are ever uploaded, so it
  doesn't matter. Confirm at #021.
- **Commit type.** `release` already exists in `tools/ci/conventions.py` ("version bumps and
  store releases"); the scope is `repo`, or whatever `conventions.py` allows.
- Rejected: a version per app (three numbers to track, and the log and kit could disagree); a
  bump in every PR (parallel PRs conflict on the file); the commit hash on the watch
  (unreadable to friends, and needs a generated file).

### Rollback

- Revert the PR. The `HEALTH` column and ledger column are appended, so older tools and old
  logs still read. Tags can stay.

### Verification

- 28 Oct: every app and watch model compiles (`compile_check.py local`, 11 builds).
- 28 Oct: `Check-Repo.cmd -MonkeyC` passed: the field's, glance app's and widget's simulator
  tests (including `health_lineEndsWithTheVersion`, `health_textReadsPlainly`'s Version row and
  `sessionLog_versionLineNamesTheBuild`), the Python tests (`test_version.py` new) and the kit
  tests (`Get-KitVersion`).
- 28 Oct: PR #75's CI green. The Screens check passed unchanged: the screens tour shows neither
  Settings nor the health screen, so the new Version rows are checked by the unit tests only.
- 29 Oct: `1.0.0-b2` released and tagged (#77); Settings → Version and the health screen seen
  on the VA5.
- 2 Nov: a VA5 log pull shows `1.0.0-b2` as the `HEALTH` lines' last column, and the quality
  report reads it. `Release.cmd -Beta` opened #120 (`1.0.0-b3`), merged with CI green, and
  `Release.cmd -Tag` tagged it. `Build-Kit.cmd` from the tag gave `Tally-kit-1.0.0-b3`: its
  `version.txt` and all six `.prg` files carry `1.0.0-b3`.
