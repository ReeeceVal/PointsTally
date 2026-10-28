# 023 — Public-repo readiness: README, licence, disclaimer

**Status:** shipped (merged 13 Oct 2026, #36; closed 28 Oct: the user decided not to rewrite history)
**Roadmap:** ROADMAP.md #023 (gates #021) · **Area:** docs
**Branch:** `docs/public-repo-readiness`

## Goal

Make the repo ready to flip to public: a README a stranger understands in a minute, with
screenshots that stay current without anyone remembering to update them, a licence, and a
disclaimer. The README serves both readers on one page: casual users first (what it does, what it
looks like, how to get it), then developers (build, test, layout, where the docs are). It is also
the base for the friends' kit how-to (#042) and the store listing (#021).

## Not in scope

- The store listing and its screenshots (#021). This item makes the images reusable for it.
- The friends' kit installer and how-to (#042). The README links to it once it exists.
- SPDX headers in every source file. The root `LICENSE` covers the repo; headers can follow.
- Rewriting `CLAUDE.md` or `COMMANDS.md`. The README links to them for depth and doesn't copy them.
- Flipping the repo to public. That's the user's call, after part C.

## Acceptance criteria

### A. Licence and disclaimer

- [x] `LICENSE` at the root holds the unmodified GPL-3.0 text, and GitHub's sidebar detects it as
  GPL-3.0. Chosen 13 Oct over PolyForm Noncommercial, CC BY-NC-SA and all rights reserved:
  real open source, and anyone who ships a modified version must publish their source.
  **GPL-3.0 does not forbid commercial use**; it makes closed commercial copies impossible,
  which is the protection accepted.
- [x] The README's Licence section names it (`GPL-3.0-only`, agreed 13 Oct) with
  "Copyright (C) 2026 Reece Valentine", and a licence badge sits at the top.
- [x] `CONTRIBUTING.md` says contributions are accepted under the same licence (inbound = outbound).
- [x] A disclaimer, in the README and repeated in the friends' kit how-to (#042): PointTally is
  an independent project, not affiliated with, endorsed by or connected to the wellness rewards
  programme, its operator or Garmin; the points are an estimate and the programme's own tally is
  the authority; no warranty (pointing at GPL-3.0 sections 15–16). Garmin, Connect IQ and
  vívoactive are named as Garmin's trademarks. No brand words anywhere (repo checks).

### B. README

- [x] One page in this order (users first, then a rule, then developers):
  1. **Title, pitch, badges**: one line on what it does; CI and licence badges.
  2. **Hero strip**: the generated image (below), with alt text.
  3. **What it does**: steps, workouts and manual entries each earn points, and only the day's
     best counts; the week starts Saturday; a goal you set. Plain words, no rule tables.
  4. **How it works**: the glance app rebuilds each finished workout from the watch's activity and
     heart-rate history; the data field shows the workout in progress. One short paragraph.
  5. **Screenshots**: a collapsed `<details>` gallery of every approved screen, grouped by the
     five demo states (mid-week, a session to check, goal reached, not updated, new week), each
     with a one-line caption.
  6. **Install**: honest status. Today it's a sideload (link to `COMMANDS.md`); the friends' kit
     (#042) and the store (#021) are coming. Vivoactive 5 only for now.
  7. **Using it**: add the glance, set the goal and birth date, what a "check" question is and why
     it's asked.
  8. **Accuracy and limits**: rebuilt sessions near a tier line are tentative until confirmed
     (D-033); the programme's tally lags 24–48 h; it's measured against the official tally (#032).
  9. **For developers**: the layout (`apps/field`, `apps/glance`, `shared`, `tools`,
     `reference`); build and test (`Sim.cmd`, `Check-Repo.cmd`, CI in Docker); the screenshots
     (#041); the docs map (VISION → ROADMAP → features, plus DECISIONS, PLATFORM, CONTRIBUTING).
  10. **Disclaimer** and **Licence**.
- [x] Nothing in it goes stale on its own: no dates, no "status: milestone N" line, no numbers that
  change with the rules. Progress lives in `ROADMAP.md`, which the README links to.
- [x] Readable by a non-developer down to "For developers": no file paths, decision numbers or
  jargon above that line except in links.
- [x] Renders correctly on GitHub in light and dark themes (checked on the PR's rendered view).
- [x] A **Supported watches** table (added 13 Oct): each watch, whether the app and the data field
  run on it, and its model ID. `repo_checks.py` ("readme watches") fails when its model IDs
  differ from the products in `apps/glance/manifest.xml` or `apps/field/manifest.xml`, so adding
  a watch to an app means adding it to the README too.

### C. Screenshots that update themselves

- [x] **Gallery**: the README links the images in `tools/screens/approved/` directly. CI already
  fails a UI change until they are re-approved (#041), so the gallery can't fall behind.
- [x] **Hero strip**: `tools/screens/hero.py` composes `docs/images/readme-hero.png` from
  approved screens: the glance (cropped to its drawn band), the week, a day and the check
  question, side by side, all from the mid-week and to-check states. Stdlib only, through
  `tools/screens/png.py`. The corners outside each round face are transparent, so it looks right
  on both GitHub themes.
- [x] `approve.py` regenerates the hero after copying the screens, so approving a UI change
  updates the README in the same commit with no extra step.
- [x] `repo_checks.py` rebuilds the hero in memory and fails if the committed file's pixels
  differ ("README hero is stale: run tools/screens/hero.py"). It needs no simulator, so it runs
  on the docs fast path too.
- [x] A screen the hero uses that is renamed or removed fails the check with its name, rather
  than producing a hero with a gap.
- [x] Every image the README shows is a tracked file (`repo_checks.py`, "readme images"), so a
  renamed or removed screen breaks the check, not the gallery.
- [x] Tests for `hero.py` and the checks in the style of the other `tools/` tests.
- [x] The hero stays small (target ≤ 60 KB) and shows demo data only (`GlanceDemo`).

### D. History scan (before going public)

- [x] Every commit on every branch is scanned for the brand words, private file patterns and
  secrets, with the same rules as `repo_checks.py`, plus a manual look for personal data (names,
  dates of birth, watch logs) in commits that predate the hooks. Findings are reported to the
  user; any history rewrite is the user's decision, not part of this item.

## Approach

One PR (agreed 13 Oct, instead of the three first planned): this spec, `hero.py`, the
`approve.py` hook, the `repo_checks.py` checks and their tests, the first
`docs/images/readme-hero.png`, then the README, `LICENSE`, `CONTRIBUTING.md` and `COMMANDS.md`.
Part D is run and reported in Verification.

Rejected:
- **A separate screenshots job or bot commit** that regenerates images on `main`. It would need
  write access for CI and commits nobody reviewed; the approve-then-commit flow already exists.
- **Copying screens into `docs/`** for the gallery. Duplicated images drift; linking can't.
- **A short README plus `DEVELOPING.md`.** One page was chosen (13 Oct); `CLAUDE.md` and
  `COMMANDS.md` stay the deep reference.
- **Non-commercial licences** (PolyForm Noncommercial, CC BY-NC-SA). They would forbid commercial
  use but aren't open source, and CC advises against its licences for software. GPL-3.0 chosen.

## Decided

- **`GPL-3.0-only`** (13 Oct), not "or later": the choice of a future GPL version stays with the
  copyright holder.
- **No contributor agreement.** Contributions come in under the same licence (inbound =
  outbound), so relicensing later would need each contributor's consent. If that changes, it
  goes into `CONTRIBUTING.md` before the first outside PR.
- **Hero screens:** the glance, the week, a day and the check question (13 Oct). #040's UI
  refresh will change how they look, and the hero follows.

## Risks and rollback

- A stale-hero failure on a UI PR adds a step. Mitigated: `approve.py` regenerates it, so the
  approve step contributors already run covers it.
- Large images grow the history. Crops are already small; the hero has a size target.
- The GPL covers the code in this repo, not the Connect IQ SDK, which isn't vendored. Compiled
  apps call the watch's own libraries, which are normally read as GPL-3.0 "System Libraries"
  and so don't need to be published.
- Rollback: delete the hero, its check and the `approve.py` call; the README falls back to the
  gallery links alone.

## Verification

- **Hero** (`python3 tools/screens/hero.py`): 1628 × 390 RGBA, 31 KB, built in about 0.5 s.
  Composited on white and on GitHub's dark background (#0d1117) and looked at: the round faces
  and the glance card have clean anti-aliased edges on both.
- **Checks:** `repo_checks.py` passes with the new `readme hero` and `readme images` checks.
  `tools/ci/test_ci.py` adds `HeroTest` (tile shapes and transparent corners, write then check,
  stale after a screen changes, a missing screen named, the PNG alpha round trip, the committed
  hero current) and `test_readme_images`; all 40 tests pass, and `ruff check tools` is clean.
- **Flaky screen found and fixed.** CI run 93 failed on `newweek-glance` with 5,095 pixels
  changed, exactly the difference between the approved `stale-glance` and `newweek-glance`: the
  capture took the previous glance's frame. The glance tour printed its `SCREEN` line inside
  `onUpdate`, before the simulator had shown the frame, and an unchanged old frame passes
  `grab`'s settle check. The glance tour now prints a tick after the draw and holds a tick, like
  the app tour. Three local runs in CI's image: 13 checked, 0 changed; capture 10.4 → 11.4 s.
- **`LICENSE`:** the unmodified GPL-3.0 text (MD5 `1ebbd3e34237af26da5dc08a4e440464`, the
  FSF's `gpl-3.0.txt`).
- **README:** no brand words (repo checks); the rendered view is checked on the PR.

### Part D: history scan (13 Oct, all 53 commits on all 7 branches)

Scanned with `repo_checks.py`'s own patterns over every diff and commit message, every file name
ever committed, and every blob's size.

- **Private files:** none ever committed. **Secrets:** none. **Blobs over 512 KB:** none.
- **Brand words: found.** The first commit (`e2106e7`, 11 Sep, "Scaffold PointTally milestone 1
  data field") added the rule itself to `CLAUDE.md` and `README.md`, naming both brand words;
  `2817181` (#2, the same day) removed them when the brand-word hook arrived. They stay readable
  in those two commits' diffs.
- **Personal data: one finding.** 10 commits from 11 Sep (`e2106e7` to `a0e6599`) carry a
  university email address as author and committer. Every later commit uses the GitHub
  no-reply address. No birth dates, settings, logs or watch data were found in any diff.
- The docs quote real workouts (dates, durations, average heart rates) as test evidence. They
  identify no one on their own; left as they are.

Rewriting history to remove the two findings is the user's decision (Not in scope), taken
before the repo goes public.
