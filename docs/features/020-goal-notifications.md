# 020 — Goal notifications

**Issue:** #100
**Roadmap:** `020` · **Area:** ui · **Branch:** `feat-goal-notifications`

## In short

- Four new watch alerts about points, beside the step alerts.

## Where it sits

- Needs first: nothing; it builds on the step alerts
- Affects: the background wake, Settings, and the step alerts' switch
- Next: you agree this, then it's built and worn for a week

## Changes

- A workout that raises the day: "+100 points", "45 min workout"
- A workout that's unsure: a nudge to answer its question
- Goal reached: "Goal reached", "612 / 600 this week"
- Goal reachable only if a workout scores high: a nudge too
- Saturday after 9:00: "Goal met" or "Goal missed", "612 / 600"
- Settings: "Step alerts" becomes "Alerts" and covers them all

## Your call

1. Which alerts? **Decided (4 Nov):** workout, goal, nudge, Saturday recap
2. Goal and step or workout at once? **Decided (4 Nov):** the goal alert only
3. Switches? **Decided (4 Nov):** one "Alerts" switch, step alerts included
4. Goal only at the high end? **Decided (4 Nov):** send the nudge
5. Recap wording and time? **Decided (4 Nov):** met or missed, total, after 9:00
6. Workout alert when? **Decided (4 Nov):** only if it raises the day
7. Unsure workout? **Decided (4 Nov):** the nudge instead of points
8. Nudge how often? **Decided (4 Nov):** once per workout, if it matters
9. Workout alert's second line? **Decided (4 Nov):** its length, "45 min workout"
10. Nudge wording? **Decided (4 Nov):** "+50 or +100?", "Check your workout"
11. A workout with no heart rate at all? **Decided (4 Nov):** nudge it too
12. Recap missed on Saturday? **Decided (4 Nov):** skipped, never sent later
13. Alerts already due when the update installs? **Decided (4 Nov):** marked, not sent
14. One build or two? **Decided (4 Nov):** one, all four together

## Not doing

- "Close to goal" alerts
- Anything on the vívoactive 4 widget or the data field

## Risks

- Sessions and scoring: none; alerts only read what's stored
- A wrong "+100" if a workout is unsure; those get the nudge instead
- Memory: small, in the background only; the health screen shows it
- Existing installs: the setting carries over; old alerts aren't sent

## Done when

- A workout that raises the day gives its points alert
- Reaching the goal gives one "Goal reached"
- An unsure workout gives one nudge, then nothing more
- Saturday morning brings last week's recap
- Alerts off: nothing at all, steps included

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**Workout alert**

- [ ] A newly written row that is settled (not `FLAG_TENTATIVE`, not `HR_NONE`) and raises its
      day's low end alerts `+<gain> points` / `<minutes> min workout`, gain = the day's low with
      the row minus without it. Unit test.
- [ ] A settled row that adds nothing to its day (steps, a manual entry or another session already
      scored as much) is marked, with no alert. Unit test.
- [ ] A row for yesterday (ended past midnight, or rebuilt the next morning) is judged against
      yesterday's day. Unit test.
- [ ] Each session start is handled at most once, even when rewritten (re-rebuilt, `Confirm.reapply`). Unit test.

**Nudge**

- [ ] A tentative or unknown row whose answer could change its day (the day's high with it > the
      day's low) alerts `+<low> or +<high>?` / `Check your workout`, once per session start. For an
      unknown row the title is `+0 or +<high>?`. Unit tests.
- [ ] A tentative row that can't change its day (another entry already scores its high) is marked,
      with no alert. Unit test.
- [ ] Every nudged session appears in the app's to-check list (`Confirm.pending`). Unit test on the same rows.

**Goal reached**

- [ ] Once per week, when the week's low total (days before today + today's best of steps, sessions and
      manual) first reaches `Week.currentGoal()`: `Goal reached` / `<total> / <goal> this week`. Unit test.
- [ ] Not again that week, even if the goal setting is raised and reached again. Unit test.
- [ ] When the low total is below the goal but the high total reaches it: one nudge per week,
      `Goal in reach` / `Check your workouts`. Not sent once the low total reaches it. Unit test.
- [ ] When one wake has a goal alert and a step or workout alert, only the goal alert is shown; the
      others are marked. Unit test.

**Saturday recap**

- [ ] On the first wake from Saturday 09:00 until Sunday 00:00, local time, once per week: last
      week's stored record, `Goal met` or `Goal missed` / `<low> / <goal>`, from `KEY_WEEKS`
      (`P_LOW`, `P_GOAL`). Unit tests at 08:59, 09:00 and Sunday 00:00.
- [ ] No recap for a week with no stored record (before the install). Unit test.

**Shared**

- [ ] App open (`TRIGGER_OPENED`): every alert is marked silently. Unit test.
- [ ] Alerts off: every alert, step alerts included, is marked silently. Unit test.
- [ ] Settings shows one toggle, **Alerts**, on the existing `stepAlerts` property; its value carries
      over. Simulator.
- [ ] The first wake on this version marks every existing row, this week's goal and last week's
      recap as handled, so nothing old fires. Unit test.
- [ ] Each decision journals a `NOTIFY` line (see Journal below). Unit tests on the line.
- [ ] Background peak memory (`H_BG_PEAK`) stays within the VA5's background limit with room left;
      recorded in Verification from the health screen.
- [ ] Shown on the VA5 for each of the four alerts during a week's wear. On the watch.
- [ ] Both apps build for every model in `tools/kit/models.json`; `Check-Repo.cmd -MonkeyC` passes;
      the widget's build and tests are unchanged.

### Approach

- **One new module.** `Alerts.mc` (module `Alerts`, `(:background)`) holds the four new alerts and
  reuses `StepAlert`'s enabled check, `show` and `thousands`. `StepAlert` stays as it is, so its
  tests and its steps-event path don't move; it gains `checkAfter(foreground, taken)`, with
  `check(foreground)` kept as `checkAfter(foreground, false)`. (Built 4 Nov; the first draft
  renamed `StepAlert` into `Alerts`, which moved more code for no gain.)
- **Hook.** `Rebuild.wakeWith` calls `StepAlert.checkAfter(opened, Alerts.check(opened))` after
  `Week.update()`. `Alerts.check` takes candidates in priority order (recap, goal, goal nudge,
  workouts newest first), shows the first and marks them all; it returns whether one was shown,
  so a step tier that wake is only marked (`skipped`).
  One notification per wake keeps the "one at a time" rule simple; a second candidate (e.g. two
  workouts rebuilt in one wake) is marked, journalled `skipped`, and not sent later. The recap
  ranks first because it's about a finished week; the goal next (Your call 2).
- **Storage.** One new key, `KEY_ALERTS = "alerts"`: `[goal week, goal-nudge week, recap week,
  handled starts…]` in an `AL_*` enum. Handled starts are the session starts already alerted, nudged
  or marked, pruned to `Store.KEEP_SEC` like answers. `KEY_STEP_ALERT` stays as it is. A missing key
  means a first run: mark everything (criterion above) and write it.
- **Which rows are new.** A row is a candidate when its start is not in the handled list. Settled vs
  unsure is read from the row (`FLAG_TENTATIVE`, `HR_NONE`). A tentative row that the user later
  answers is already handled, so answering never triggers a points alert (they're looking at it).
- **"Could change the day"** in the background: `Week.day()` for the row's day with the row in, and
  test `D_HIGH > D_LOW` contributed by this row (compare with the row left out, as
  `Confirm.dayWith` does). `Confirm.question()` is foreground only (its `hrLines` search must not run
  in the background), and the day-range test asks the same thing in effect; the to-check criterion
  above holds the two together.
- **Goal totals.** The summary has `W_PREV_LOW/HIGH` and today's best low and high; the week's low is
  `W_PREV_LOW + max(stepPoints(W_TODAY_STEPS), W_TODAY_LOW)`, as `TallyGlance` computes it; the high
  likewise. Goal from `Week.currentGoal()` (the background already reads it for past weeks).
- **Recap timing.** No new temporal registration: the hourly wake lands within an hour of 09:00.
  Rejected: registering a moment at 09:00, since `registerForTemporalEvent` holds one registration
  and the job's 5-minute cadence uses it; juggling the two isn't worth an hour's precision (user
  chose ~9:00, 4 Nov).
- **Setting.** Relabel the toggle `Alerts` in `Settings.mc`; keep the `stepAlerts` property id and
  `KEY_STEP_ALERTS_ON` so the stored choice carries over. `AppTraits.STEP_ALERTS` (false on the
  widget) gates everything, so the widget stays silent and journals `off`, as it does now.
- **Notification call.** `AppTraits.notify` as is. `:dismissPrevious => true` means a new alert
  replaces an unread one, which suits one-at-a-time.
- **Minutes** in the workout alert: `S_DURATION / 60`, rounded down (timer time, as the row holds).
- **Strings** built in code (background), as step alerts do.
- **README:** the Step alerts line becomes Alerts, listing what they cover.

### Journal

`NOTIFY,<epoch>,<kind>,<key>,<a>,<b>,<outcome>`, where `kind` is `steps`, `workout`, `nudge`,
`goal`, `goalnudge` or `recap`; `key` the day, session start or week start; `a`/`b` the figures in
the alert (gain and minutes, low and high, total and goal); `outcome` one of `sent`, `silent`,
`off`, `fail`, `none`, `skipped`, `first`. The step alert's existing line keeps its layout. `tools/quality_report.py` only lists
`NOTIFY` among the known tags (for the journal's sequence check), so new fields don't break it.

### Known so far (from the issue)

- `Toybox.Notifications.showNotification` (API 5.1, `Notifications` permission) works from the
  background on the VA5 (Connect IQ 5.2), proven by step alerts (`043`).
- Delays: up to 60 min outside activity-completed and steps wakes. A session's row may need several
  5-minute job wakes, so its alert comes when the row is written, not at the save.
- Vibration and sound follow the watch's own settings. The simulator dismisses notifications at
  once, so tests use `sentForTest`.

### Rollback

Revert the PR. `KEY_ALERTS` is then unused and harmless; the `stepAlerts` property never changed,
so the toggle's value survives either way.

### Verification

- 4 Nov: spec agreed in chat (Your call 1–14). Built `Alerts.mc`, `StepAlert.checkAfter`, the hook,
  `KEY_ALERTS`, the Alerts label and 14 `alerts_*` tests in `apps/glance/test/AlertsTest.mc`.
  `compile_check.py local`: glance (tests, screens, fr165, fr165m, fenix7x) and widget (tests,
  vivoactive4s) built in 57 s. Unit tests run in CI (user's preference, 4 Nov).
- 4 Nov: CI run 1: glance and widget unit tests passed, the new `alerts_*` included. Screens failed
  on memory only (0 screens changed): the glance peaked at 40.2 KB against #016's 40 KB budget
  (36.9 before), because the glance loads the background's code too. The user chose to raise the
  screens budget to 48 KB, three quarters of the 64 KB limit every supported watch has
  (`tools/screens/compare.py`).
