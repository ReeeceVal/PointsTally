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
| 032 | next | tooling | **Quality monitoring and durable instrumentation.** How we know the glance app is right without the field. On the watch: a health screen (last background run, crashes, activities seen but not rebuilt, tentative and unknown sessions). On the PC: the spike report, made permanent, comparing every rebuilt session with its FIT file and the field's `SESSION` line, and recalibrating the band per session length (D-033, D-036) from the measured errors. The log that survives rotation and the health counters were built in #016 (`Journal`, `Health`, `HEALTH` lines); this item shows and reports them. Unblocked now #016 is done. **From the 11 Oct pull:** the report's `LOST LOG` alarm is false, because its gap check counts only the spike's line kinds and not `HEALTH`, `WEEK`, `RECON` or `NOTIFY`; the log is `ReconSpike.TXT` on the VA5, not `TALLY.TXT`, yet `Deploy-Watch -Project glance` creates `TALLY.TXT`; and the rebuilt average read low on all 9 sessions against the FIT file (mean −1.7, worst −4.0 bpm, a 30-minute row), inside D-036's bands, which a steady bias could narrow. Spec: [032](features/032-quality-monitoring.md), agreed 11 Oct: part A (the PC report and ledger), then part B (the health screen). |
| 033 | next | ui | **Field: current workout only (D-032).** Strip the field to the session in progress: the points it would earn now, time to the next tier, the HR scale with tier ticks, and speed progress on run, swim and ride. No week total, goal or ring. Tag the week-related code `archive/field-week-view` before removing it. A clean, accurate in-activity screen, and less memory. |

## Planned

| # | Status | Area | Item |
|---|---|---|---|
| 010 | planned | rules | **Profile-coverage check.** Less critical since D-032: the glance app rebuilds activities from every profile. Still useful: tell the user which profiles lack the field, so the live view is there when they want it. **Some profiles can't take a Connect IQ field at all** (Soccer on the VA5, found 1 Oct), so: list which ones, never tell the user to add the field where it's impossible, and fix `check_sessions.py`'s MISSING advice, which currently says to add it to the soccer profile. |
| 011 | planned | rules | **Multisport legs.** Currently scored as one session. Confirm what the programme does and match it. |
| 012 | planned | rules | **Age groups beyond 18–64.** The HR tables differ by band; today every user is assumed 18–64. |
| 013 | planned | ci/cd | **Monkey C tests in CI.** `Sim.cmd test` runs locally only; CI builds but does not run the unit tests. |
| 014 | planned | docs | **Annual rule-refresh procedure.** A written, repeatable path from a new published table to a new CSV in `reference/` plus `PointsConfig` and boundary tests. |
| 021 | planned | platform | **Store publication.** The point of the product, not an afterthought: `.iq` bundle, screenshots, review. Expect branding, permissions and device-support scrutiny. Two listings (D-032): the glance app, and the current-workout field. |
| 022 | planned | platform | **Device breadth.** A store app on one watch model has almost no audience. The Vivoactive 5 is the proving ground; each further target costs layout and memory work. Researched 11 Oct in [DEVICE_SUPPORT.md](DEVICE_SUPPORT.md): every API 5+ watch builds today; API 3 watches need a 9-argument fix, a `widget` manifest and a 32 KB diet. |
| 023 | planned | docs | **Public-repo readiness.** Licence, an unaffiliated / no-warranty disclaimer, a README written for strangers, and a history scan for anything predating the brand-word hook. Gates 021. |

## Later

| # | Status | Area | Item |
|---|---|---|---|
| 035 | idea | rules | **Dynamic weekly goal.** The programme moves the goal up or down from recent weeks' performance, between the published caps. Rule unknown: the user is finding out. Once known, add it to `PointsConfig` and work out the goal from the stored past weeks (D-035) instead of the setting. The goal moved from 600 to 650 by 11 Oct; the user is pulling the goal history to work out the algorithm. |
| 036 | idea | rules | **Re-score stored sessions when max HR changes.** Today a change to the birth date or the max HR override affects only sessions rebuilt afterwards: rebuilt rows keep the points scored at the time, so the open week can be scored against two different max HRs. Re-score the editable weeks' rebuilt rows from their stored average and band. (Rows with a #029 answer already re-score: the answer is a window of bpm, which `Confirm.reapply` applies with the current max HR, and asks again if it no longer settles them.) Raised in #029. |
| 015 | idea | rules | **Selectable and custom point schemas.** Programme categories (at-risk / standard / endurance) selectable by the user; the `Schema` layer already has the shape for a second scheme later. |
| 019 | idea | ui | **Streaks.** Weekly streak from the stored past weeks (D-035). The past-week breakdown itself is part of #016. |
| 020 | idea | ui | **Goal notifications.** Alert when the weekly goal is reached, close or missed, when today's steps pass a target (or a step tier), and as a nudge to confirm a tentative session's HR so the tally is accurate (#029). Deliberately late: noisy if the tally is not yet trusted, so "goal reached" fires only on the low end (D-033). **Feasible (researched 2 Oct):** `Toybox.Notifications.showNotification` (API 5.1, `Notifications` permission) works from the background service, and the VA5 is at Connect IQ 5.2. The hook point is after `Week.update()` in `Rebuild.mc`, with a stored once-per-week or once-per-day flag. Risks: up to 60 min of delay outside activity-completed wakes (temporal minimum 5 min, at a battery cost); vibration and sound vary by device; one reported case of showing in the simulator but not on a Venu 3S; the simulator dismisses these notifications instantly; background memory. Before the spec: a throwaway build that sends one notification from a temporal wake, checked on the VA5. |
| 039 | idea | capture | **Location prompt for manual sessions.** The user saves a few common places (a gym, say) as coordinates; when the watch is at one, a notification offers to add a manual session (#029) there. Depends on #020's notification work, which is the priority. Not researched yet: whether the background service can read or watch the position on the VA5, and at what battery cost. Raised 2 Oct. |
| 040 | idea | ui | **UI refresh.** From the 12 Oct design rounds (mock-ups at Vivoactive 5 scale). **Picked:** keep the current launcher icon; a brighter colour system based on the Okabe–Ito colour-blind-safe set, where colour is never the only cue (pending blocks outlined, today underlined, the counted item marked `✓ COUNTS` in words); the glance "Sharpened" (bold total, small goal, 50-point tiles with today lighter and pending outlined) plus a **Ring** style (progress ring with the tally mark) chosen by a new `Glance style` setting, both drawn from the same stored summary; the day view with the number first, what it could become if checked, a colour bar per source and a check button; the check question with the HR line as the headline, a small strip showing the watch's estimate against it, and Yes/No on screen with what each earns; a "Tally burst" goal-reached animation, once a week on the first open after the goal. **Open:** the this-week menu should list the achievement behind each day's points (11,240 steps, a 42-minute run at 78% of max HR, a gym class) instead of repeating the week view's columns, today first with what would earn more; three options were mocked (achievement log, badges, next up). Also open: which glance style a new install starts with. Needs a spec before code; may split into glance, colours and in-app screens. |
| 026 | idea | rules | **Duration rounding (HIGHLY QUESTIONABLE, to be confirmed).** Raised alongside 024: does the programme also round duration in the user's favour, so 29 min 40 s counts as 30 min? No evidence yet. The user will check it against the official tally before anything is built. We floor to whole minutes today. |

## Parked

| # | Status | Area | Item |
|---|---|---|---|
| 017 | parked | platform | **Cross-app storage bridge.** Ruled out: data fields can't publish complications and device apps can't subscribe to them, and there is no other on-device channel (D-026). #027 tests the alternative, rebuilding sessions without the field. Revisit only if Garmin adds a channel a data field can write and a device app can read. |
| — | parked | platform | **Recording workouts inside our own app.** Rejected by the user: Garmin's own activity profiles are non-negotiable (D-030). |
| — | parked | platform | **Garmin Activity API / backend, Strava, watch-side internet, intensity-minutes proxy.** Rejected with reasons in [DECISIONS.md](DECISIONS.md) D-018 to D-021. Do not revisit without a new reason. |
| 031 | parked | ui | **Week view in the field before the activity starts.** Superseded by D-032: the field now shows the current workout only, and the glance app owns the week. |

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
| 028 | done | tooling | **Monorepo restructure.** Shared rule code in `shared/` (source and tests), one folder per app (`apps/field`, `apps/glance`), and `Sim.cmd`, `Deploy-Watch.cmd`, `Check-Repo.cmd` and CI taught about both apps. Moves only, with no behaviour change, and the field's app ID unchanged. Inherits D-031 (generated `(:background)` copies). Merged 1 Oct in #11. Spec: [028](features/028-monorepo-restructure.md). |
| 030 | done | platform | **Activity history freshness on the VA5.** Resolved: the history does update. The spike was reading its oldest end (#027, 27 Sep). Recorded in PLATFORM. |
| 024 | done | rules | **HR tier threshold rounding.** Wear-test finding: a 90+ min session (Sat 12 Sep) at avg HR 116 / max 196 = 59.2% was officially awarded the 60–69% tier, where we scored 0. **Assumed rule:** the HR percentage is always rounded UP to the nearest whole number (ceiling) before comparing it with the tier thresholds, so 59.01% counts as 60%. Recorded as assumed in D-024, with how to reverse it. Merged in #7. Spec: [024](features/024-hr-tier-threshold-rounding.md). |
| 027 | done | platform | **Session reconstruction spike.** Closed by decision on 1 Oct, not by the pre-registered verdict: the spike's glance showed the week of 26 Sep at 450 points, including a soccer game the field missed, so the user made the glance app the product (D-032, superseding D-028). Calibration recorded in the spec; its code went to #028 and #016. Merged in #10. Spec: [027](features/027-session-reconstruction-spike.md). |
| 016 | done | platform | **Glance app v1, the product (D-032).** The spike promoted to a production device app: background rebuild of every activity (resumable, no watchdog crashes), the glance (`total/goal`, bar), a Saturday-to-Friday day breakdown, tentative sessions shown as ranges (D-033, D-036), the last 12 weeks' final tallies (D-035), on-watch settings, and #032's durable log and health counters. Merged 1 Oct in #12; in use on the VA5 since. The wear checks under the spec's **On the watch** carry over to the next log pull. Spec: [016](features/016-glance-app-v1.md). |
| 018 | done | rules | **Step points.** 5,000–9,999 steps = 50 a day, 10,000+ = 100, from `ActivityMonitor`; a day earns only the best of its steps and its sessions (D-027). Folded into #016, which shows it and journals each day's final count (`STEPS`). Still open, for #008: whether the watch's daily totals match the programme's (spike Q8). |
| 029 | done | capture | **Manual sessions and HR confirmation.** Manual entries (a day, 50/100/200/300 points, a preset label) compete for the day like any session (D-034); a tentative session is settled with yes/no questions, asked only when the answer changes the day (D-033). Answers live in a foreground-only `answers` key. Merged 2 Oct in #13 and tried on the VA5. A log pull to check the `CONFIRM` / `MANUAL` lines, a last-week answer before the freeze, and peak memory carry over to the next pull. Spec: [029](features/029-manual-sessions-and-hr-confirmation.md). |
| 037 | done | ui | **Glance app icon.** The glance app has its own launcher icon (the tally-mark ring) instead of borrowing the field's, so the two apps look different in the app list. Checked on the VA5. Merged 2 Oct in #18. Spec: [037](features/037-glance-app-icon.md). |
| 038 | done | ui | **Glance UI: 50-point blocks and rule labels.** The glance bar and the week view's day columns in blocks of 50; a thick, square-ended achieved bar over a thin track, moved up, with `points` spelled out; taller day columns without the count line; the day list newest first, each day labelled with the rule that earned it (`10k+ steps`, `30min+, 60% HR`, `Speed`, `Gym`). Worn on the VA5 on 2 Oct. More UI polish to come in later items. Spec: [038](features/038-glance-ui-blocks.md). |
| 008 | done | docs | **Wear test against the official tally.** The glance app's week, compared with the official tally. 26 Sep–2 Oct and 3–9 Oct were both 650, the same as the official figures, covering a soccer game the field couldn't see, two speed runs, manual entries, step days and two confirmed sessions. The 4 Oct walk scored 0 officially, as rebuilt and confirmed: the whole session is scored, a pause doesn't split it, and its first 80 minutes alone (200 then) don't count. Later divergences get rows of their own. |

Items 001–004 predate this process; their build notes live in the frozen
[NEXT_FEATURES.md](NEXT_FEATURES.md). Everything from 008 onward gets a spec in
`docs/features/` before it is built.
