# 041 — Simulator screenshots, and faster CI

**Status:** agreed (12 Oct 2026)
**Roadmap:** ROADMAP.md #041 · **Area:** tooling
**Branch:** `ci-simulator-screens`

## Goal

Check the glance app's screens in the **real** Connect IQ simulator, headless, in CI and in cloud
sessions: capture each screen in set states, compare it with an approved image, and check memory.
UI work (#040 first) then has something checkable before it reaches the watch. The same item
makes CI **faster**, not slower: the simulator job is the slow part today, and the screenshots
must ride on it rather than add another.

Measured on a code PR (run 38151148744, 11 Oct): about 2.5 min end to end. The field step took
90 s, most of it pulling the ~1 GB simulator image, then the glance step 33 s, one after the other.
Each simulator start waits a fixed 8 s.

## Not in scope

- Our own simulator or renderer. The real simulator has the watch's fonts, clipping and memory
  limits; a copy would only approximate them (decided 12 Oct).
- The data field's screens. Its display is being cut down (#033); add it once that settles.
- Touch and button testing. Screens are reached by a scripted tour, not simulated input.
- Running the screenshots on Windows through `Sim.cmd`. They run in the Linux simulator image
  (CI and cloud sessions); a local Windows path can follow if it's wanted.
- The on-watch check. AMOLED, the glance's visible width and touch still need the VA5.

## Acceptance criteria

### Faster CI

- [ ] A code PR's CI finishes in **≤ 1.5 min** wall time (from ~2.5), measured on three PRs.
- [ ] The field and the glance app build and test **in parallel**, not one after the other. The
  required check `Build and unit tests (vivoactive5)` keeps its name and still fails if either does.
- [ ] A change only runs the app it touches: `apps/field/**` runs the field, `apps/glance/**` and
  `tools/glance_demo/**` the glance app; `shared/**`, `tools/ci/**`, the workflow or an unknown
  path runs both. `tools/ci/changes.py` decides, with tests, like the docs fast path.
- [ ] The simulator start waits until the simulator is ready, not a fixed 8 s.
- [ ] Pulling the simulator image is timed; if caching it is faster than pulling, it's cached.
- [ ] The docs fast path is unchanged: a docs-only PR still finishes in under a minute.
- [ ] A docs-only **push to `main`** takes the same fast path (added 12 Oct). Today it runs the
  full simulator job, about 2.5 min, after every docs merge: `changes.py` compares the push's
  before and after commits as it compares a PR's base and head.

### Screenshots

- [ ] A screens build of the glance app (the release code plus a tour, compiled only with a
  `screens` annotation, like the demo) seeds each state and shows each screen in turn, printing
  `SCREEN,<state>,<screen>,<used memory>` as each one is drawn.
- [ ] States: mid-week, a session to check, goal reached, not updated, new week. Screens: the
  glance (Bars, and Ring once #040 adds it), the week view, the day list, a day, the question.
- [ ] The harness captures the simulator's framebuffer at each `SCREEN` line (Xvfb `-fbdir`, no
  extra tools in the image), crops the watch face and writes one PNG per screen.
- [ ] Each PNG is compared with an approved image in `tools/screens/approved/`. A difference
  over a small tolerance fails the check and uploads the new image and a diff as a CI artifact.
- [ ] Memory: each `SCREEN` line's figure is checked against a budget (glance ≤ 40 KB, #016); over
  budget fails.
- [ ] Approving a change is one command that copies the new images over the approved ones, to
  commit with the UI change. Approved images show demo data only (nothing personal, public repo).
- [ ] The screenshots run inside the glance job, after the unit tests, reusing the running
  simulator, and add **≤ 20 s**. They run only when the glance job runs.
- [ ] Stdlib Python only for the crop, PNG writing and comparison, like the other CI scripts.
- [ ] **Text first, images only when needed** (agreed 12 Oct, to keep agent costs down). The
  harness ends with one text line per run (`SCREENS,12 checked,0 changed,glance peak 29.1 KB`)
  and one line per failing screen; that is all an agent reads on a pass. An agent opens an image
  only for a screen that changed, and then one side-by-side PNG (approved | new | diff) of that
  screen, not the full simulator window. Crops are the watch face only (390 × 390), and a
  review of every screen at once is a single contact sheet, not one image each.
- [ ] People review images in the CI artifact or the PR, in the browser; nothing requires an
  agent to look. Approved images stay small (crops, PNG-compressed, a few KB each) so the
  repo's history doesn't grow much with each approval.

### Cloud sessions

- [ ] A session-start hook starts Docker in a cloud session, so `tools/ci/monkeyc.sh` and the
  screenshots run there without manual steps. Documented in `COMMANDS.md`.
- [ ] The same hook turns on the repo's Git hooks (`git config core.hooksPath .githooks`), so
  commits made in a cloud session are checked as on the PC (added 12 Oct: without them, unwrapped
  commit bodies went unnoticed).

## Approach

- **`ci.yml`**: split `monkeyc` into a matrix over `field` and `glance`, each gated by the new
  `changes.py affected` output, plus a small job with the old required name that needs both.
  Time the image pull; try `docker save` into `actions/cache` and keep whichever is faster.
- **`tools/ci/monkeyc.sh`**: poll for the simulator (retry `monkeydo` until it connects, capped)
  instead of `sleep 8`. With `SCREENS=1`, after the tests, run the screens build and the harness.
- **`tools/screens/`**: `ScreenTour.mc` (`(:screens)`) seeds `Store` with each state (reusing
  `GlanceDemo`'s seeding) and pushes each view on a timer; `capture.py` follows the simulator's
  output, snapshots the framebuffer file at each `SCREEN` line, crops and writes PNGs;
  `compare.py` diffs against `approved/` and checks memory budgets; `approve.py` promotes.
- Rejected: our own renderer (above); OCR of the simulator's memory readout (the app prints its
  own); simulated taps with `xdotool` (not in the image, and installing it costs time on every run).

## Open questions

- **Glance and app views in one run.** The simulator starts the glance app in glance mode. If
  the tour can't reach the app's views from there, the harness launches the screens build twice
  (once as a glance, once as an app). Assumed workable within the 20 s budget; measure.
- **Tolerance.** Font anti-aliasing should be identical run to run in the same image, so start
  at zero differing pixels and loosen only if runs disagree.
- **Image cache.** Whether `actions/cache` beats a pull from GHCR is measured, not assumed.

## Risks and rollback

- A flaky screenshot would block PRs. Mitigation: deterministic seeded data, fixed clock in the
  screens build, and the tour waits for each `SCREEN` line before capturing.
- Approved images must be updated with every intended UI change; the one-command approve keeps
  that cheap.
- Rollback: the matrix split and the screenshots are separate commits; reverting the screenshots
  leaves the faster CI.

## Verification

### Faster CI (PR 1, `ci/faster-ci`, 12 Oct)

Split from the screenshots into a PR of its own (agreed 12 Oct), so the faster CI lands first.

- **Where the time went.** Each app job is now mostly the image pull, 43 to 62 s on GitHub's
  runners. Before #041 the simulator's own wait was fixed at 8 s, and `monkeydo` spent another
  11 s on every launch: it pushes the PRG and its debug XML over the simulator's shell
  transport at about 23 KB/s, holding each push of 100 KB or more for 5.5 s.
- **`tools/ci/simrun.py`** copies both files into the simulator's file system instead, and
  sends the three commands `monkeydo` sends after its pushes (`openDevice`, then
  `runAllTests` or `startApp`). Tests start in under a second. This relies on the simulator's
  undocumented shell protocol, which is pinned with the image; `monkeydo` still works when an
  image update breaks it.
- **The simulator is polled** on port 1234, not given a fixed 8 s, and it starts while the
  apps build, which takes longer than the simulator does. The release and test builds run side
  by side (3 s faster per app on 4 cores). The simulator crashes if it starts before Xvfb's
  display exists, so the script waits for the display first.
- **Image cache, measured, rejected.** Restoring a `docker save` of the image from
  `actions/cache` took 20 s and `docker load` another 45 s, 65 s in all, against 43 to 62 s
  for the pull. The image is 4.5 GB unpacked, two layers of 1.3 GB and 0.9 GB.
- **The app jobs start at once.** The first version waited for "What changed" and had two
  aggregate jobs after it: 1:54 end to end. Each app job now runs `changes.py ci <app>` itself
  and finishes in seconds when its app isn't touched. "CI passed" reads the app jobs directly.
- **Docs-only pushes to `main`** compare the push's before and after commits
  (`changes.py ci`), so a docs merge takes the fast path.
- Local, in a cloud session: field 23 s to 12 s, glance app 30 s to 17 s, from `docker run` to
  the result. Failing test: `FAILED (passed=43, failed=1, errors=0)` and exit 1.
- CI, on the PR (end to end, to "CI passed"): 1:54 (matrix only), 1:47 (app jobs started at
  once), 1:33 (`simrun.py`, with a 62 s pull).
