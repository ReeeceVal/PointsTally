# 045 — CI reliability

**Status:** building (agreed 13 Oct, with both open questions settled as assumed). Criteria 1–4,
6 and 7 merged in #43 and #45; 5, 8 and 9 are left.
**Roadmap:** ROADMAP.md #045 · **Area:** ci/cd
**Branch:** `ci-reliability`

## Goal

Stop failed runs from interrupting work. Between 1 and 13 Oct, 12 CI runs failed, and about a
third of PRs had at least one red run. Most failures came from gaps in the process, not broken
code. Every check that can fail in CI should fail locally first, in seconds, without the
simulator. A red result should say whether the code is broken or something is just waiting for
a look.

## What the logs showed (1–13 Oct)

| Class | Runs | Cause | Status |
|---|---|---|---|
| A. `main` red after a merge | 4 | Squash body (commits or PR description) broke the main-push message check, which can't be fixed after the merge | **Fixed in P0** (#41): blank squash body, header-only check on `main` |
| B. Intended screen changes | 4 (#40) | Screens are captured only in CI's Linux container. Every UI PR fails at least once, then needs a manual artifact download, approval and push | This spec, 1–3 |
| C. Strict type error in test code | 1 (#40) | `pre-push` builds no Monkey C. `-MonkeyC` opens the simulator, so it gets skipped | This spec, 4 |
| D. Windows passes, Linux fails | 1 (#27) | Windows ignores filename case | This spec, 5 |
| E. Screen capture race | 1 (#36) | The capture read the frame before it was drawn. Fixed by waiting a tick, but still depends on timing | This spec, 6 |
| F. Branch name / title length | 2 | Cloud `br/*` branch; a 73-char title | Caught in ~10 s before merge; this spec, 8 |

Also: the glance's memory peak was **39.2 KB of 40 KB** on #40's last run, so the next UI
addition is likely to fail the screens step on memory (7).

## Not in scope

- Speeding up the simulator jobs themselves (#041 did that).
- Running the screens capture on Windows without Docker. The capture reads Xvfb's
  framebuffer and is Linux-only.
- Approving #40's current screens. That's #040's own work, done by hand.
- Requiring PRs to be up to date with `main` before merging. No incident so far, and it adds a
  rebase to every PR.

## Acceptance criteria

1. **Screens is its own check.** The glance job's screens step reports as a separate
   **Screens** check (its own job, or a status the glance job posts). **CI passed** still
   requires it, so the gate is no weaker. A screens-only red leaves the build-and-tests check
   green. Checked in CI on a PR that changes one screen.
2. **One command approves screens.** `Approve-Screens.cmd` (`tools/screens/fetch.ps1`) finds
   the current branch's latest run with a `screens` artifact and downloads it with `gh`. It
   prints the changed and new list, opens `contact.png`, and after a yes runs `approve.py` and
   commits `tools/screens/approved/` and the hero as `test(glance): approve the screens (#NNN)`.
   It doesn't push. Checked by hand on a UI PR.
3. **UI branches push once.** CONTRIBUTING and CLAUDE.md say: build locally, push a UI branch
   when it's ready for a look, expect one Screens red, approve with 2, push.
4. **`pre-push` compiles Monkey C.** When the pushed commits touch `apps/`, `shared/`,
   `tools/glance_demo/`, `tools/screens/*.mc|*.jungle` or `tools/gen_shared.py`, the hook runs
   `gen_shared.py` and then, side by side, the `-l 3 --unit-test` build of each affected app
   (`changes.py affected`), plus the screens build for the glance. No simulator. It takes about
   16 s on this PC (measured 13 Oct: glance 16 s, field 12 s). It skips with a warning when
   `monkeyc` isn't on PATH (cloud sessions build in Docker). Docs-only pushes do nothing extra.
   Tested by a type error in a test file that is blocked locally.
5. **Case-sensitive tests.** Python tests that list or open files by name go through a small
   case-sensitive fake (`tools/testing.py`), so a case bug fails on Windows too. The #27 bug,
   put back, fails `test_quality_report.py` locally.
6. **Stable capture.** `capture.py` keeps a screen only when two frames in a row match. That
   check already existed. **Found while building:** it doesn't catch #36's race, because the
   stale frame is itself stable; the tour printing after the draw (#36) fixed that. The real
   hole was that a screen still changing at the 0.4 s limit was saved anyway. Now the limit is
   1.5 s and an unsettled screen is a problem line, not an image. Test: `CaptureGrabTest`.
7. **Memory early warning.** `compare.py` prints a `NEAR BUDGET` line, and CI a `::warning`
   annotation, when a budgeted peak (the glance's) is over 95% of its budget. Over 100% still
   fails. The app views have no budget yet, so nothing warns for them.
8a. **Commit headers count every character** (found 13 Oct, building 2–4). The `commit-msg`
   hook removed any trailing `(#NNN)` before measuring, as if GitHub had added it, so a
   74-character subject ending `(#045)` passed locally and failed the PR title check. Only a
   merged commit (`--merged`) gets that allowance now.
8. **Cloud branch names.** The session-start hook (`COMMANDS.md`, Cloud sessions) prints the
   branch name to push as, and `conventions.py branch` suggests a name for `br/*` branches
   (`<type>/<slug>` from the PR title, when given one).
9. **Tracking.** `tools/ci/ci_health.py` groups failed runs from `gh run list` and `--log-failed`
   into the classes above, with counts per week. Run it after a fortnight to check B to E have
   stopped.

## Approach

- 1 (as built): the capture stays in the glance job, which already has the simulator running;
  a second job would pull the image and start a simulator again (about a minute). With
  `SCREENS_RESULT` set, `monkeyc.sh` writes the outcome to a file and doesn't fail on a
  screens difference. The glance job uploads it as `screens-result`, and a small **Screens**
  job reads it with `gh run download` and passes or fails. No result means the glance wasn't
  needed (pass) or failed earlier (pass, with a notice: build-and-tests is already red).
  Rejected: a commit status posted from the job (needs `statuses: write`), a matrix job output
  (both legs write the same key), a `screens-pending` label (an extra manual step), and making
  Screens non-required (that lets unapproved UI reach `main`).
- 2: PowerShell, matching the other root `.cmd` shortcuts. `gh run list --branch <remote
  branch> --workflow CI` and `gh run download <id> -n screens -D tools/screens/bin/new`.
- 4: the hook is POSIX sh. It calls `monkeyc` directly in the same way `tools/ci/monkeyc.sh`
  does, and runs the builds as background jobs with `wait`. The key comes from
  `~/.garmin/developer_key.der`.
- Order: 4 and 2 first (they remove most of the cost), then 1, 7, 6, 5, 8, 9. Each is small
  enough for one PR, or 1+2 and 5–8 can go together.

## Decided

- **No Docker Desktop on this PC** (13 Oct). 1–3 make the screens round trip cheap instead.
- **The compile gate also runs in `Check-Repo.cmd`** without `-MonkeyC` (13 Oct). It covers
  the branch since `origin/main`, uncommitted and untracked files included. With `-MonkeyC` the
  simulator run builds everything anyway, so the compile is skipped there.

## Risks and rollback

- 4 adds about 16 s to pushes that touch app code, and a broken local SDK would block pushes.
  The skip-with-warning when `monkeyc` is missing covers cloud sessions. Rollback: remove the
  block from `.githooks/pre-push`.
- 1 adds a job, so about 20 s more wall-clock on glance PRs for the artifact hand-off. Accepted
  for a clear signal.
- Nothing ships to the watch, so there's no risk to sessions, memory or stored data.

## Verification

**P0** (#41, 13 Oct): squash body set to `BLANK`, and the first two merges after it (#41, #42)
landed with no body beyond GitHub's co-author line. `commits 8336db4~1..6f4550b` reports the
three body failures from #26, #28 and #29; with `--merged` it passes.

**2–4** (first build PR, 13 Oct):
- 4: `compile_check.py all` built field tests, glance tests and glance screens in 18 s on this
  PC. A test file passing a nullable array to an `Array<Number>` parameter (#40's error class)
  failed locally in 16 s with the same `ERROR:` line CI gives. Path selection is unit-tested
  (`CompileCheckTest`): Python tools, docs, PNGs and `.ps1` changes compile nothing, and
  `shared/` compiles both apps.
- 2: `Approve-Screens.cmd -Run 38449354072` (#40's last red run) downloaded the artifact and
  listed the same 18 lines as CI's log, then stopped at the prompt with nothing changed. With no
  run for HEAD it says so and stops.
- 3: CONTRIBUTING (Screens, Git hooks, Checks table), CLAUDE.md (Git workflow step 3) and
  COMMANDS.md describe pushing a UI branch once and approving with the command.

**1, 6, 7, 8a** (second build PR, 13 Oct):
- 8a: `test_commit_header_counts_a_trailing_roadmap_number`. Replayed over `main`, `--merged`
  flags only #19 (before #21's fix).
- 7: `ScreensCompareTest`: #40's 39.2 KB peak warns `NEAR BUDGET,glance,39.2 KB of 40 (98%)`
  and passes; 36 KB is quiet; 41 KB fails.
- 6: `CaptureGrabTest`, with fake framebuffers that settle late or never.
- 1: in CI on #45. With one pixel of `stale-week.png` flipped in a temporary commit (run
  38462512596), **Screens** failed with `CHANGED,stale-week,1 pixels` while both apps'
  build-and-tests passed, and the run uploaded `screens` and `screens-result`.
  `Approve-Screens.cmd` found that run from HEAD by itself and listed the one change. With the
  commit reverted, every check passed, Screens included. No `NEAR BUDGET` fired: after #40's
  last changes the glance peaks at 36.9 KB (92%).
