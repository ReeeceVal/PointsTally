# Roadmap

Shallow on purpose. One or two lines per item, and this is the **only** file that changes when
priorities shift. Depth lives in `docs/features/NNN-*.md`, written just before implementation.
Direction lives in [VISION.md](VISION.md); the choices already made, in [DECISIONS.md](DECISIONS.md);
what the platform allows, in [PLATFORM.md](PLATFORM.md).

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
| 027 | now | platform | **Session reconstruction spike.** Decides the product's shape (D-028). A throwaway device app, with no data field, rebuilds each finished session from the watch's activity history and HR sensor history (woken by the activity-completed background event), scores it with the shared `Classifier`, and logs it next to the field's `SESSION` line and the FIT file. Pre-registered GO / CONDITIONAL GO / NO-GO criteria on a held-out set of sessions. The first wear week (20–27 Sep) recorded nothing usable, because of three spike bugs, not the platform: the gate's "failure" was the spike reading the oldest end of the history. Fixed 27 Sep, and the spike's glance now shows the week's points and steps so it's worth wearing. The gate is next. Spec: [027](features/027-session-reconstruction-spike.md). |
| 008 | next | docs | **One-week wear test.** Wear the field for a full week, diff its tally against the official one, and record every divergence. This is the Milestone 1 deliverable that validates our reading of the rules. |
| 024 | now | rules | **HR tier threshold rounding.** Wear-test finding: a 90+ min session (Sat 12 Sep) at avg HR 116 / max 196 = 59.2% was officially awarded the 60–69% tier, where we scored 0. **Assumed rule:** the HR percentage is always rounded UP to the nearest whole number (ceiling) before comparing it with the tier thresholds, so 59.01% counts as 60%. Recorded as assumed in D-024, with how to reverse it. Spec: [024](features/024-hr-tier-threshold-rounding.md). |
| 018 | next | rules | **Step points.** 5,000–9,999 steps = 50 a day, 10,000+ = 100, from `ActivityMonitor` (today plus up to 7 previous days, so a whole Saturday-to-Friday week needs no capture or storage). **Confirmed:** a day earns only the better of its step points and its best session, never both (D-027). 100 of the first 500 official points in the wear test came from steps. The pure rule part (tiers in `PointsConfig`, best-of-day across categories in `Classifier`) isn't blocked; where it is displayed is #016's, after #027. |

## Planned

| # | Status | Area | Item |
|---|---|---|---|
| 016 | planned | platform | **Glance + device app ("super app"), VA5 first.** Blocked on #027. A glance with the week's `total/goal` and a progress bar; opening it shows the Saturday-to-Friday breakdown per day (step points, best session, the points that count); on-watch settings such as the weekly goal. A device app can't read the field (D-026), so workouts come from reconstruction and steps from `ActivityMonitor`. Shape and conditions in D-028. Glance memory is 64 KB. |
| 028 | planned | tooling | **Monorepo restructure.** After #027: shared rule code in one folder, one folder per app (the field and #016), with jungle source paths instead of a barrel, and `Sim.cmd`, `Deploy-Watch.cmd`, `Check-Repo.cmd` and CI taught about both apps. Moves only, with no behaviour change, and the field's app ID unchanged. D-029, and it inherits D-031: a background app and a data field cannot share one annotated source file, so #027's generated `(:background)` copies (or some better answer) are part of this item. `source/shared/` and the `-Project` build options already exist. |
| 010 | planned | rules | **Profile-coverage check.** The brief's main correctness risk: a profile without the field scores zero, silently. Detect or warn, on-watch or in the PC tool. New lever (D-025): the activity-completed event and the activity history can reveal an activity the field never captured. |
| 011 | planned | rules | **Multisport legs.** Currently scored as one session. Confirm what the programme does and match it. |
| 012 | planned | rules | **Age groups beyond 18–64.** The HR tables differ by band; today every user is assumed 18–64. |
| 013 | planned | ci/cd | **Monkey C tests in CI.** `Sim.cmd test` runs locally only; CI builds but does not run the unit tests. |
| 014 | planned | docs | **Annual rule-refresh procedure.** A written, repeatable path from a new published table to a new CSV in `reference/` plus `PointsConfig` and boundary tests. |
| 021 | planned | platform | **Store publication.** The point of the product, not an afterthought: `.iq` bundle, screenshots, review. Expect branding, permissions and device-support scrutiny. With D-028 that is likely two listings, the field and the glance app. |
| 022 | planned | platform | **Device breadth.** A store app on one watch model has almost no audience. The Vivoactive 5 is the proving ground; each further target costs layout and memory work. |
| 023 | planned | docs | **Public-repo readiness.** Licence, an unaffiliated / no-warranty disclaimer, a README written for strangers, and a history scan for anything predating the brand-word hook. Gates 021. |

## Later

| # | Status | Area | Item |
|---|---|---|---|
| 029 | idea | capture | **Manual session entry.** Add a session the watch missed (field not on the profile, a lost commit, a gym session without the watch) from the device app: date, duration, average HR or distance, scored by the same `Classifier` and marked as manual everywhere it is shown. A recovery path for VISION principle 3. Needs #016. |
| 031 | idea | ui | **Week view before the activity starts.** Check whether the field is drawn on the activity's data screens before the timer starts. If it is, opening Walk and backing out shows the week's `total/goal` with no recording and no second app: a zero-risk stand-in for the glance, and the fallback if #027 ends in a NO-GO. (From the offline-check branch, 27 Sep 2026.) |
| 015 | idea | rules | **Selectable and custom point schemas.** Programme categories (at-risk / standard / endurance) selectable by the user; the `Schema` layer already has the shape for a second scheme later. |
| 019 | idea | ui | **Streaks and history.** Weekly streak, past-week breakdown. |
| 020 | idea | ui | **Goal notifications.** Alert when the weekly goal is close or missed. Deliberately late — noisy if the tally is not yet trusted. |
| 030 | idea | platform | **Activity history freshness on the VA5.** First spike pull (20 Sep 2026) found `getUserActivityHistory()` frozen on 8 entries from May 2025 while the watch held 20 activities from Aug–Sep 2026. #027's gate settles whether it ever updates. If it does not, this row becomes the hunt for another after-the-fact source (or the end of the reconstruction shape); if it does, it becomes a note in PLATFORM and this row goes. |
| 031 | idea | platform | **Durable on-watch instrumentation.** The spike's own log is fragile: the watch's log file rotates (the first two days of `RECON` lines were lost), a background wake can only reach it through a 150-line Storage buffer, and a Storage write that throws takes the app down. Worth a small shared logging module with tiered eviction and a size budget if any later work depends on reading the watch back. |
| 026 | idea | rules | **Duration rounding (HIGHLY QUESTIONABLE, to be confirmed).** Raised alongside 024: does the programme also round duration in the user's favour, so 29 min 40 s counts as 30 min? No evidence yet. The user will check it against the official tally before anything is built. We floor to whole minutes today. |

## Parked

| # | Status | Area | Item |
|---|---|---|---|
| 017 | parked | platform | **Cross-app storage bridge.** Ruled out: data fields can't publish complications and device apps can't subscribe to them, and there is no other on-device channel (D-026). #027 tests the alternative, rebuilding sessions without the field. Revisit only if Garmin adds a channel a data field can write and a device app can read. |
| — | parked | platform | **Recording workouts inside our own app.** Rejected by the user: Garmin's own activity profiles are non-negotiable (D-030). |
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
| 025 | done | rules | **Speed-based workouts.** A 30+ min session scores 100 on average speed alone (run 5.5+ km/h, swim 1.5+ km/h, cycle 10+ km/h) when that activity type is recorded (assumed). It earns the higher of its speed and heart-rate scores, and the live preview counts down to either. Supersedes D-010 (D-023, #6). Spec: [025](features/025-speed-workouts.md). |

Items 001–004 predate this process; their build notes live in the frozen
[NEXT_FEATURES.md](NEXT_FEATURES.md). Everything from 008 onward gets a spec in
`docs/features/` before it is built.
