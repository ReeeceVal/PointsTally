# weekly-alerts — Prompt step and workout alerts in Weekly Points

**Issue:** #256
**Roadmap:** `weekly-alerts` · **Area:** ui · **Branch:** `br/project-thread-30l4ze`

## In short

- Weekly Points tells you about points as you earn them, not after a sync.

## Where it sits

- Needs first: nothing; Weekly Points is already merged.
- Affects: the current points alert, the privacy page and the store text.
- Next: the user agrees this, then it's built and worn.

## Changes

- Reaching 5,000 or 10,000 steps alerts within moments, with the points gained.
- Finishing a workout alerts within moments: "About +100 points", with its length.
- The app then asks Garmin about 5 minutes later, instead of up to 30.
- Garmin's figure always replaces the estimate.
- You hear again only if Garmin's points differ from the estimate.
- No questions, ever, and no alert for a workout that adds nothing.

## Your call

1. Does an estimate count in the total before Garmin's figure? **Default:** no, alert only.
2. Do today's steps count at once? **Default:** yes, whichever is higher, watch or Garmin.
3. Too little heart rate to estimate? **Default:** stay silent; Garmin's alert follows.
4. One switch or two? **Default:** the one Alerts switch covers both.

## Not doing

- Heart-rate questions, or estimates for older workouts.
- Alerts on the six watches that can't show them.

## Risks

- Sessions and scoring: an estimate can be wrong; it never enters the total.
- Memory: low; about 27 KB of 64 was free, and this adds a little.
- Existing installs: a new heart-rate permission; Garmin may ask to approve it.

## Done when

- 5,000 steps and a finished workout each alert within a minute.
- The total matches Garmin once the workout has synced.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

- [ ] A step tier that raises the day alerts once, at the tier (unit test, on the watch).
- [ ] A sync that later brings those same steps doesn't alert again (unit test).
- [ ] A finished workout that raises the day alerts once with "About" (unit test, on the watch).
- [ ] Garmin's matching activity is silent when the points agree and alerts when they don't (unit test).
- [ ] No stored total, day or goal alert ever reads an estimate (unit test).
- [ ] After a workout Garmin is asked again at 5 minutes, then the 30-minute wake returns (on the watch).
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
- `WeeklyService.onSteps`: compare `ActivityMonitor.getInfo().steps` with the points already told
  today and stop at once unless a new tier is passed.
- `Tally.day` takes the higher of the watch's and Garmin's steps **for today only**. A day that is
  over counts Garmin's figure alone. The glance's summary follows from `Tally.update`.
- `WeeklyService.onActivityCompleted`: the newest entry of `UserProfile.getUserActivityHistory()`,
  if it ended in the last few minutes; the plain mean of its `SensorHistory` samples, at most 500;
  plus the correction, a named constant in the app. Score it with `Tally.points`. Under
  `REBUILT_MIN_COVERAGE_PCT` samples, heart rate is unknown and only a speed score can alert.
- The history gives timer time only, so a paused workout is estimated low, never high.
- Store `[start, points told]` for the last estimate, only to compare when Garmin's row comes.
  Match on start within a few seconds. An estimate Garmin never confirms (a discarded workout) is
  dropped after two days and never shown.
- `Alert.earned` skips a gain already told, by tier or by estimate.
- Asking sooner: register the temporal event 5 minutes on (the system's minimum), and restore the
  30 minutes at the end of that wake whatever happens in it. No phone, or not synced yet: ask at
  the next ordinary wake.
- New permission: `SensorHistory`. How an update that adds one arrives on a phone isn't known, so
  check it in the private beta first.
- Rejected: counting the estimate in the total. It needs a second kind of row, a mark on the glance
  and a rule for estimates that are never confirmed, to cover a wait this shortens anyway.

### Existing paths this mirrors

- The glance app's `StepAlert` (told once a tier, silent when it adds nothing or the app is open,
  marked while alerts are off) and `Alerts.workouts` (the gain over the rest of the day).
- `Rebuild.readHistory` walks oldest first, at most 400. Without its jobs, journal or bands.

### Rollback

- Take out the two event registrations and call their `delete` functions once; no stored
  activity, step or manual entry changes shape.

### Verification

- 25 Dec: the figures above, read from the watch logs and the quality ledger on the PC.
