# weekly-alerts — Prompt step and workout alerts in Weekly Points

**Issue:** #256
**Roadmap:** `weekly-alerts` · **Area:** ui · **Branch:** `br/project-thread-30l4ze`

## In short

- Weekly Points tells you about points as you earn them, not after a sync.

## Where it sits

- Needs first: nothing; Weekly Points is already merged.
- Affects: the current points alert, the privacy page and the store text.
- Next: a private beta is built and the user wears it.

## Changes

- Reaching 5,000 or 10,000 steps alerts within moments: "Steps: 50 points".
- Finishing a workout alerts within moments: "45 min: est. 200 pts", then "142 bpm (75%)".
- Every alert ends with the week's new total out of the goal: "Week: 300 / 700",
  after an empty line unless the news takes three lines. An app can't pin text to the bottom.
- The estimate counts in your total at once, drawn as hollow blocks.
- The app asks Garmin 5, 10 and 15 minutes later, instead of up to 30.
- Garmin's figure always replaces the estimate.
- You hear again only if Garmin changes your total ("Corrected higher" or "Corrected lower", with its
  own minutes and heart rate), or you reach your goal.
- No questions, ever. A workout worth points that adds none to its day says "Still 300 / 700".
- Steps that pass a tier as a workout ends, and beat it, are told first, then the workout.
- The watch logs every alert and estimate; a report compares them with Garmin.

## Your call

1. Does an estimate count before Garmin's figure? **Decided (25 Dec):** yes, until Garmin replies.
2. Can an estimate turn the goal green? **Default:** no, only Garmin's figures.
3. Do today's steps count at once? **Default:** yes, whichever is higher, watch or Garmin.
4. Too little heart rate to estimate? **Default:** stay silent; Garmin's alert follows.
5. One switch or two? **Decided (26 Dec):** one for exercise, which covers both and the goal, and one for sleep.
6. What does an alert say? **Decided (26 Dec):** the week's new total and goal, never "+150", which was
   unclear when a workout replaced that day's steps. Its heading is "Exercise Goal" or "Sleep Goal"
   after the first word of the app's own name, not the app's name.

## Not doing

- Heart-rate questions, or estimates for older workouts.
- Alerts on the six watches that can't show them.

## Risks

- Sessions and scoring: a wrong estimate shows in the total until Garmin replies.
- Memory: low; about 27 KB of 64 was free, and this adds a little.
- Existing installs: a new heart-rate permission; Garmin may ask to approve it.

## Done when

- 5,000 steps and a finished workout each alert within a minute.
- The total matches Garmin once the workout has synced.
- The report shows each estimate beside Garmin's figure.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

- [ ] A step tier that raises the day alerts once, at the tier (unit test, on the watch).
- [ ] A sync that later brings those same steps doesn't alert again (unit test).
- [ ] A finished workout worth points alerts once with "est." (unit test, on the watch).
- [ ] Garmin's matching activity is silent when the points agree and alerts when they don't (unit test).
- [ ] An estimate counts in the total, drawn hollow, until Garmin's row comes (unit test, simulator).
- [x] Only Garmin's figures reach the goal, in the alert and in green (unit test).
- [ ] Every alert and estimate is logged, with Garmin's answer beside it in the report (unit test, on the watch).
- [ ] After a workout Garmin is asked at 5, 10 and 15 minutes, then every 30 again (unit test, on the watch).
- [ ] At least 15 KB stays free in every background wake (simulator, on the watch).
- [ ] The release build starts on all 69 watches (`weekly-watches` in `ci.yml`, by hand).

### What is known

- **Memory.** The 24 Dec logs of 0.2.184 on the VA5 show 27.6 KB free at the end of a wake that
  asked Garmin with sleep on, and 31.7 KB with no phone. The glance app did both alerts, plus the
  rebuild jobs, journal and questions, in the same 64 KB with a peak near 50 KB used. The size of
  the new code isn't measured yet. The new wakes make no web request, so they never hold a reply.
- **Steps event.** In the glance app's logs it fired 0 to 93 steps past the tier. The
  one tier both apps alerted for came 21 minutes sooner than Weekly Points' alert from Garmin.
- **Estimates.** In the 14 workouts of the quality ledger (27 Sep to 21 Oct, one person) the
  minute samples gave Garmin's points in 13. The miss was low, at a tier line. Every average was
  low, by 1.8 bpm on average (0.4 to 4.4), so adding 2 bpm gets all 14. It was chosen on those same
  14, so new workouts have to confirm it.
- **Read at once or not at all.** A run read a day late came out far below the same run
  read at once (`api-watch-spike`), so a workout is estimated only in its own completed event.
- **Notifications** need Connect IQ 5.1. Six of the 69 watches are on 5.0: Venu 2, 2 Plus, 2S,
  Sq 2, Sq 2 Music and D2 Air X10. `Alert.on` already leaves them out.

### Approach

- `WeeklyApp.onStart` registers the steps and activity-completed events beside the temporal one,
  each behind a `has` check and its own registered check.
- `WeeklyService.onSteps` stops at once unless today's steps pass a tier not yet told.
- `Live.mc`: `Tally.week` takes the higher of the watch's and Garmin's steps for today and the days
  in the watch's history (about 7), or a day would drop after midnight until the phone syncs.
- `Estimate.mc`, from `onActivityCompleted`: the newest entry of the watch's history, if it ended
  within 3 hours; the plain mean of its `SensorHistory` samples, at most 500, plus `ADD_BPM`. Under
  `REBUILT_MIN_COVERAGE_PCT` samples, heart rate is unknown and only its speed can score. The
  history has timer time only, so a paused workout's length is taken low, and it's averaged to the
  moment it was saved.
- An estimate is a row like Garmin's under its own Storage key. `Tally.activities` puts those
  Garmin hasn't answered (no start within 60 s) after Garmin's own, so every screen and alert scores
  them the same way. `D_FACTS` is the day without them, and the goal reads only that.
- `Estimate.settle`, after each sync: drops an answered estimate, and one a complete list still
  lacks 6 hours after a complete list first did (deleted). With no phone, an estimate stands.
- `Alert.check`: every wake that scores ends there. Order: goal, a workout, a step tier, a day
  Garmin brought down. A tier is marked in `told` whichever wake saw it first.
- `Wakes`: 5 minutes is the system's minimum. Each sooner wake is counted before its work, so
  one that dies can't keep them going.
- **The log.** `Data.alert` keeps the last 40 ALERT lines apart from the sync log, which would push
  them out in a day; the app prints both as it opens. `tools/alert_report.py` (run by
  `Check-Watch.cmd`) keeps every line seen in `watch_data/alerts/alerts.csv` and prints estimates
  beside Garmin's figures, how long Garmin took, and the least memory left.
- New permission: `SensorHistory`. How an update that adds one arrives on a phone isn't known, so
  check it in the private beta first.
- No estimate without a key: Garmin would never answer it.
- Rejected: alerting without counting it (the user's call, 25 Dec).

### Existing paths this mirrors

- The glance app's `StepAlert` (told once a tier, silent when it adds nothing or the app is open,
  marked while alerts are off) and `Alerts.workouts`, but with the week's total, not the gain.
- `Rebuild.readHistory` walks oldest first, at most 400. Without its jobs, journal or bands.
- A manual entry's and a goal's silent `Alert.check`, which also marks today's step tier.

### Rollback

- Take out the two event registrations and call their `delete` functions once; no stored
  activity, step or manual entry changes shape.

### Verification

- 25 Dec: the figures above, read from the watch logs and the quality ledger on the PC.
- 25 Dec: 86 unit tests pass in CI. A high-effort code review found six problems, five about a phone
  that is away for long; all fixed, with tests for the estimates that stay and go.
