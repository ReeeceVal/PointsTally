# Roadmap

Shallow on purpose. One or two lines per item, and this is the **only** file that changes when
priorities shift. Depth lives in `docs/features/NNN-*.md`, written just before implementation.
Direction lives in [VISION.md](VISION.md); the choices already made, in [DECISIONS.md](DECISIONS.md).

**Bar for an entry:** an item earns a row if it is worth its own worktree, branch and PR. If it
is smaller than that, it is part of another item, not a row.

**Working rule for agents:** whenever a conversation surfaces a future feature, a risk, a
"we should probably…", or a decision deferred to later, stop and offer to add it here as an
`idea` row. Do not let it live only in the transcript.

**Status:** `done` · `now` (in flight) · `next` · `planned` · `idea` · `parked`
**Area:** `capture` · `ui` · `rules` · `tooling` · `ci/cd` · `platform` · `docs`

## Now / next

| # | Status | Area | Item |
|---|---|---|---|
| 008 | next | docs | **One-week wear test.** Wear the field for a full week, diff its tally against the official one, and record every divergence. This is the Milestone 1 deliverable that validates our reading of the rules. |
| 024 | now | rules | **HR tier threshold rounding.** Wear-test finding: a 90+ min session (Sat 12 Sep) at avg HR 116 / max 196 = 59.2% was officially awarded the 60–69% tier, where we scored 0. **Assumed rule:** the HR percentage is always rounded UP to the nearest whole number (ceiling) before comparing it with the tier thresholds, so 59.01% counts as 60%. Record it as an assumed decision and revisit if a divergence contradicts it. Supersedes the "float comparison, no rounding" behaviour in `Classifier`. |
| 025 | next | rules | **Speed-based workouts (placeholder).** Wear-test finding: a 30+ min run (Tue 15 Sep, 58% HR) earned 100 points as "30+ min workout (speed data only)", a separate speed-based category we don't model. Requirements to follow from the user. Detecting it may be harder, and it likely supersedes D-009 (no speed limits) and D-010 (every activity type scored the same). |

## Planned

| # | Status | Area | Item |
|---|---|---|---|
| 010 | planned | rules | **Profile-coverage check.** The brief's main correctness risk: a profile without the field scores zero, silently. Detect or warn, on-watch or in the PC tool. |
| 011 | planned | rules | **Multisport legs.** Currently scored as one session. Confirm what the programme does and match it. |
| 012 | planned | rules | **Age groups beyond 18–64.** The HR tables differ by band; today every user is assumed 18–64. |
| 013 | planned | ci/cd | **Monkey C tests in CI.** `Sim.cmd test` runs locally only; CI builds but does not run the unit tests. |
| 014 | planned | docs | **Annual rule-refresh procedure.** A written, repeatable path from a new published table to a new CSV in `reference/` plus `PointsConfig` and boundary tests. |
| 021 | planned | platform | **Store publication.** The point of the product, not an afterthought: `.iq` bundle, screenshots, review. Expect branding, permissions and device-support scrutiny. |
| 022 | planned | platform | **Device breadth.** A store app on one watch model has almost no audience. The Vivoactive 5 is the proving ground; each further target costs layout and memory work. |
| 023 | planned | docs | **Public-repo readiness.** Licence, an unaffiliated / no-warranty disclaimer, a README written for strangers, and a history scan for anything predating the brand-word hook. Gates 021. |
| 018 | planned | rules | **Step points.** The step-based tier from `ActivityMonitor`; needs no data field. Raised from `idea`: 100 of the first 500 official points in the wear test came from steps (5,000–9,999 steps = 50 a day). Outside the Milestone 1 scope rule in `CLAUDE.md`, so that rule changes before this is built. |

## Later

| # | Status | Area | Item |
|---|---|---|---|
| 015 | idea | rules | **Selectable and custom point schemas.** Programme categories (at-risk / standard / endurance) selectable by the user; the `Schema` layer already has the shape for a second scheme later. |
| 016 | idea | platform | **Glance + device app.** A card in the carousel showing weekly progress, opening into a fuller screen. Verify the right app type for a System 5 device first. |
| 017 | idea | platform | **Cross-app storage bridge.** `Application.Storage` is per-app-ID, so a device app cannot read the field's data. Complications (CIQ 4.1+) are the leading option. Blocks 016. |
| 019 | idea | ui | **Streaks and history.** Weekly streak, past-week breakdown. |
| 020 | idea | ui | **Goal notifications.** Alert when the weekly goal is close or missed. Deliberately late — noisy if the tally is not yet trusted. |
| 026 | idea | rules | **Duration rounding (HIGHLY QUESTIONABLE, to be confirmed).** Raised alongside 024: does the programme also round duration in the user's favour, so 29 min 40 s counts as 30 min? No evidence yet. The user will check it against the official tally before anything is built. We floor to whole minutes today. |

## Parked

| # | Status | Area | Item |
|---|---|---|---|
| — | parked | platform | **Garmin Activity API / backend, Strava, watch-side internet, intensity-minutes proxy.** Rejected with reasons in [DECISIONS.md](DECISIONS.md) D-018 to D-021. Do not revisit without a new reason. |

## Done

| # | Status | Area | Item |
|---|---|---|---|
| 001 | done | capture | **Session capture data field.** Captures elapsed time and average HR during an activity, classifies against the tier table, stores the session and logs it as CSV. Verified against the watch's own FIT files. |
| 002 | done | ui | **Live points preview.** In-activity display of `total/goal`, session gain, avg HR, an HR scale with tier ticks, and time to the next tier. |
| 003 | done | ui | **On-watch settings menu.** Weekly goal, birth date and max-HR override, editable on the watch — necessary because sideloaded apps get no phone settings. |
| 004 | done | tooling | **Missed-workout check.** `Check-Watch.cmd` pulls logs and FIT files over MTP and reports missing, mismatched and orphaned sessions per week. |
| 005 | done | tooling | **Build, sideload and simulator scripts.** `Sim.cmd`, `Deploy-Watch.cmd`, `Check-Repo.cmd`, documented in `COMMANDS.md`. |
| 006 | done | ci/cd | **CI, commit conventions and Git hooks.** PR checks in a pinned SDK container, conventional commits, branch-and-squash-merge workflow. |
| 007 | done | rules | **Brand-word guard.** `tools/ci/repo_checks.py` blocks the programme's brand names in code, docs, commits and PR titles. |
| 009 | done | capture | **Fallback commit at timer stop.** The session is committed at timer stop as well as reset, and saved sessions are matched by start time so a second commit replaces the first instead of adding a duplicate. The checker keeps only the last `SESSION` line per start (D-022, #4). |

Items 001–004 predate this process; their build notes live in the frozen
[NEXT_FEATURES.md](NEXT_FEATURES.md). Everything from 008 onward gets a spec in
`docs/features/` before it is built.
