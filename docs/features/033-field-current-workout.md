# 033 — Field: current workout only

**Status:** shipped (merged 2026-10-23, #53; worn on the VA5; the 1–4-field layouts are still to check)
**Roadmap:** ROADMAP.md #033 · **Area:** ui
**Branch:** `feat-field-current-workout`

## Goal

Cut the data field down to the workout in progress: what it is worth now, and what would earn
more. The glance app owns the week (D-032), and the field can't see the app's week (D-026), so
every week figure on the field (`total/goal`, the ring, the bar, `(today: 200)`) can only
disagree with it. VISION's "close but wrong is worse than no number" says to take them off. What
stays is principle 4's actionable number: the session's points, the time to the next tier, the
heart-rate scale and, new, how the average speed compares with the speed-workout line on a run,
swim or ride. Less code and no Storage also means less of the field's memory.

## Not in scope

- Scoring. `Classifier`, `PointsConfig` and the session the field scores are unchanged; the
  shared code only gains one pure lookup for the speed row.
- The `SESSION` and `EVENT` log lines. Same columns, same stop and reset commits (D-022), so
  `check_sessions.py` and `quality_report.py` keep reading them unchanged.
- The glance app. Nothing in `apps/glance/` changes.
- Multisport legs (#011), the profile-coverage check (#010), store publication (#021).
- Adding the field to the `tools/screens` capture. Worth an idea row if the field keeps changing.

## Acceptance criteria

### What the field shows

- [ ] No week total, goal, ring, week bar or `today:` hint at any field size. Simulator.
- [ ] The headline is the session's points as scored now (`LivePreview.result.points`), labelled
  as this session's. It equals what the `SESSION` line logs at the end (same `classify`).
  Simulator `-Demo` at 20, 35 and 65 minutes; unit test that the preview and the commit agree.
- [ ] The heart-rate row (`142 avg  75%`), the 40–100% scale with tier ticks, and the hint
  (`200 pts in 7:42`, `Max for this HR`) are as today. Unknown max HR still says
  `Set birth date`, missing HR `No heart rate`.
- [ ] **Speed row**, only when the activity's sport has a speed tier (run, swim, ride): the
  average speed against the tier's line, `5.8 / 5.5 km/h`, green when on pace and ticked only
  once it pays (the tier's 30 minutes reached, so the tick never reads as earned early), plain
  when not. No distance yet (or indoors without one) shows `-- / 5.5 km/h`, never 0.
  The time countdown to a speed tier keeps coming from the hint row. Simulator
  `-Demo -DemoKmh 6` (met), `-DemoKmh 4` (not met), and a walk (`-DemoSport 11`: no row).
- [ ] Before the timer starts: `Start timer to preview` at full screen, and a short
  `Start timer` in smaller fields. Simulator.
- [ ] Nothing reads as a reason to stop or ease off (D-037). A falling average just shows the
  lower tier; there is no `stop now to keep` wording.
- [ ] Every row fits at full screen and in the VA5's 1-, 2-, 3- and 4-field layouts, rows dropped
  in this order when short: speed, hint, scale, HR. The points never drop. Simulator, each
  layout; screenshots shown to the user.

### What goes

- [ ] The field no longer reads or writes Storage. On first run it deletes the old `sessions` key
  once, so an upgraded install frees it.
- [ ] The **weekly goal** setting is gone from `properties.xml`, `settings.xml`, the strings and
  `SettingsMenu`. Birth date and the max HR override stay, with their ranges unchanged. An old
  `.SET` holding `weeklyGoal` loads without error. Simulator, then on the watch.
- [ ] The field label (`FieldLabel`) says `Session pts`, not `Week pts`.
- [ ] Tag `archive/field-week-view` points at the last `main` commit with the week code, and is
  pushed, before the removal is merged.

### Tooling and docs

- [ ] `Sim.cmd open -Demo` still fakes a live session (its patch anchor in `tools/sim.ps1`
  moves off the removed `_dayEndEpoch` line).
- [ ] `./Check-Repo.cmd -MonkeyC` passes for both apps; the field's dropped tests are only the
  ones for removed code (`SessionLog` upsert and week maths, the goal range).
- [ ] The field's peak memory in the simulator (View Memory) is recorded before and after, and
  is lower.
- [ ] README and CLAUDE.md describe the field as the current workout only.
- [ ] On the watch: one workout on a run profile and one on a walk/gym profile, with the speed
  row shown only on the run, and the `SESSION` lines matching the FIT files
  (`check_sessions.py`).

## Approach

- **`PointTallyField.mc`**: drop `_weekTotal`, `_weeklyGoal`, `_todayBest`, `_dayEndEpoch`,
  `refreshTotal()` and the midnight check in `compute()`. Call `Classifier.preview(…, 0, …)`:
  with no day's best to beat, the gain is the session's points, and the shared preview stays
  untouched (the glance doesn't use it). `onSettingsChanged` only clears the cached max HR.
- **`SessionLog.mc`**: keep `CSV_HEADER`, `toCsv`, `captureCsv` and a `commit` that only logs.
  Remove `load`, `upsert`, `indexOfStart`, `weekTotal`, `bestOnDay` and the day/week helpers.
  The stop and reset commits stay as two lines (D-022): the checker relies on the pair to spot a
  reset that never fired.
- **`FieldDisplay.mc`**: `DisplayData` loses `weekTotal`, `gain`, `goal`, `todayBest`; gains the
  speed figures. Remove `drawRing`, `drawBar`, `sweep`, `fraction`, `ROW_BAR`, `totalRow`'s goal.
  Full screen without the ring gets the inset back for a larger points number.
- **Speed line**: a pure `speedTierFor(sport, schema)` in the field's `PointTallyField.mc`
  returning the sport's lowest speed tier (or null), looked up once per activity with the sport,
  and tested in the field's `test/`. Not in `shared/`: the glance app compiles all of that into
  its background code, which has no use for it (review of PR 53). The field shows km/h to one
  decimal from `avgSpeedMph`, the value the classifier compares, so `5.5 / 5.5` is always met.
- **Rejected:** keeping the week from the field's own Storage (it misses every profile without
  the field, which is why D-032 happened); a session-progress ring at full screen (no agreed
  meaning yet, and the tiers already show on the scale); swim pace in min/100 m (the rule is in
  km/h, and one unit keeps the comparison exact).

## Settled with the user (23 Oct)

1. **Display name.** Both apps were called PointTally in the watch's lists (#016 left this to
   #033). The field becomes **PointTally Live**; the app ID and the `PointTally.prg` file name
   stay, so its log stays `POINTTALLY.TXT`.
2. **Speed units for swimming.** km/h for all three sports, as the rule is written.
3. **Speed row when HR already pays more.** A 75% run earning 200 still shows `5.8 / 5.5 km/h`:
   always shown on those sports, since it is the 100-point floor if HR drops out.

## Risks and rollback

- **Lost sessions:** none from this change. The glance app rebuilds every activity, and the field
  still logs the same `SESSION` lines; Storage was only ever used for the week figures.
- **Upgrade:** the stale `sessions` key is deleted; the `weeklyGoal` property is just ignored.
  Rollback is the `archive/field-week-view` tag, rebuilt and sideloaded.
- **Users who read the week off the field** lose it there. The glance is one swipe away on the
  watch face, and is the number that's right.

## Verification

- **Archive:** tag `archive/field-week-view` at `797c58f` (the last `main` commit with the week
  code), pushed with the branch.
- **Compile:** `tools/ci/compile_check.py all` builds the field tests, the glance tests and the
  glance screens build (strict, `-l 3`).
- **Field unit tests:** `Sim.cmd test` 40/40 passed, including the new
  `field_speedTierForSport`, `sessionLog_csvColumnsUnchanged` (the `SESSION` columns are
  byte-for-byte what the stored-entry code printed) and `display_kmhRoundsDown`. Dropped: the
  `SessionLog` upsert and week tests and the goal range test, whose code is gone.
- **Glance unit tests:** local runs were cut off by another session's simulator captures
  (no failing test reported); CI runs them.
- **Size:** the release `PointTally.prg` went from 140,204 to 135,740 bytes (−4.4 KB; most of
  the file is the launcher icon and resources).
- **Simulator, full screen (VA5, 23 Oct):** `-Demo` run at 6 km/h shows `100 pts`, `140 avg 74%`,
  the scale, `200 pts in 10:00` and a ticked green `6.0 / 5.5 km/h`; at 4 km/h `3.9 / 5.5 km/h`
  in plain text, no tick (4 km/h is 3,999 m/h after the float distance, rounded down); a walk
  (sport 11) has no speed row; before the timer, `Start timer to preview` alone. Memory in use
  (the simulator's status bar) with the run demo: **25.6 KB**, against **27.8 KB** for the
  `archive/field-week-view` build with the same demo (27.5 → 25.2 KB before the timer), of the
  field's 252.5 KB. The 1–4-field layouts are still to check.
- **On the watch (VA5, 23 Oct):** the user wore the PR's first build and confirmed the field works
  well in a real workout.
- **Review fixes (PR 53):** the speed tick waits for the tier's minutes; the speed line moved out
  of `shared/`; the compact HR text is back to `FONT_TINY`; the 24 px full-screen margin is round
  screens only; the speed line is looked up once per activity; the old `sessions` key is deleted
  without being read first.
