# 023 — Public-repo readiness: README, licence, disclaimer

**Status:** draft (13 Oct 2026)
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

- [ ] `LICENSE` at the root holds the unmodified GPL-3.0 text, and GitHub's sidebar detects it as
  GPL-3.0. Chosen 13 Oct over PolyForm Noncommercial, CC BY-NC-SA and all rights reserved:
  real open source, and anyone who ships a modified version must publish their source.
  **GPL-3.0 does not forbid commercial use**; it makes closed commercial copies impossible,
  which is the protection accepted.
- [ ] The README's Licence section names it (`GPL-3.0-only`, see Open questions) with
  "Copyright (C) 2026 Reece Valentine", and a licence badge sits at the top.
- [ ] `CONTRIBUTING.md` says contributions are accepted under the same licence (inbound = outbound).
- [ ] A disclaimer, in the README and repeated in the friends' kit how-to (#042): PointTally is
  an independent project, not affiliated with, endorsed by or connected to the wellness rewards
  programme, its operator or Garmin; the points are an estimate and the programme's own tally is
  the authority; no warranty (pointing at GPL-3.0 sections 15–16). Garmin, Connect IQ and
  vívoactive are named as Garmin's trademarks. No brand words anywhere (repo checks).

### B. README

- [ ] One page in this order (users first, then a rule, then developers):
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
- [ ] Nothing in it goes stale on its own: no dates, no "status: milestone N" line, no numbers that
  change with the rules. Progress lives in `ROADMAP.md`, which the README links to.
- [ ] Readable by a non-developer down to "For developers": no file paths, decision numbers or
  jargon above that line except in links.
- [ ] Renders correctly on GitHub in light and dark themes (checked on the PR's rendered view).

### C. Screenshots that update themselves

- [ ] **Gallery**: the README links the images in `tools/screens/approved/` directly. CI already
  fails a UI change until they are re-approved (#041), so the gallery can't fall behind.
- [ ] **Hero strip**: `tools/screens/hero.py` composes `docs/images/readme-hero.png` from
  approved screens: the glance (cropped to its drawn band), the week, a day and the check
  question, side by side, all from the mid-week and to-check states. Stdlib only, through
  `tools/screens/png.py`. The corners outside each round face are transparent, so it looks right
  on both GitHub themes.
- [ ] `approve.py` regenerates the hero after copying the screens, so approving a UI change
  updates the README in the same commit with no extra step.
- [ ] `repo_checks.py` rebuilds the hero in memory and fails if the committed file's pixels
  differ ("README hero is stale: run tools/screens/hero.py"). It needs no simulator, so it runs
  on the docs fast path too.
- [ ] A screen the hero uses that is renamed or removed fails the check with its name, rather
  than producing a hero with a gap.
- [ ] Tests for `hero.py` and the check in the style of the other `tools/` tests.
- [ ] The hero stays small (target ≤ 60 KB) and shows demo data only (`GlanceDemo`).

### D. History scan (before going public)

- [ ] Every commit on every branch is scanned for the brand words, private file patterns and
  secrets, with the same rules as `repo_checks.py`, plus a manual look for personal data (names,
  dates of birth, watch logs) in commits that predate the hooks. Findings are reported to the
  user; any history rewrite is the user's decision, not part of this item.

## Approach

Three PRs, in order:

1. **This spec** (docs fast path).
2. **Tooling** (`ci(hooks)`): `hero.py`, the `approve.py` hook, the `repo_checks.py` check,
   tests, and the first `docs/images/readme-hero.png`.
3. **README, `LICENSE`, `CONTRIBUTING.md`** (`docs`), and the ROADMAP row moved on. Part D is
   run and reported in that PR's description.

Rejected:
- **A separate screenshots job or bot commit** that regenerates images on `main`. It would need
  write access for CI and commits nobody reviewed; the approve-then-commit flow already exists.
- **Copying screens into `docs/`** for the gallery. Duplicated images drift; linking can't.
- **A short README plus `DEVELOPING.md`.** One page was chosen (13 Oct); `CLAUDE.md` and
  `COMMANDS.md` stay the deep reference.
- **Non-commercial licences** (PolyForm Noncommercial, CC BY-NC-SA). They would forbid commercial
  use but aren't open source, and CC advises against its licences for software. GPL-3.0 chosen.

## Open questions

- **`GPL-3.0-only` or `GPL-3.0-or-later`?** "Or later" lets anyone use a future GPL version the
  FSF publishes. Assumed **`-only`**, which keeps that choice with the copyright holder.
- **Relicensing later.** Under inbound = outbound, each contributor keeps the copyright in their
  code, so relicensing (for example to sell a closed version) would need their consent. Assumed
  fine: no contributor agreement. If that changes, it goes into `CONTRIBUTING.md` before the
  first outside PR.
- **Which screens make the hero.** Assumed the four above; #040's UI refresh will change how they
  look, and the hero follows automatically.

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

<!-- Filled in as the work happens. -->
