# 043 — Step notifications

**Status:** shipped (merged 2026-10-13, #20; in use on the VA5 since 2 Oct)
**Roadmap:** ROADMAP.md #043 (the first slice of #020) · **Area:** ui
**Branch:** `feat-step-notifications`

## Goal

The glance app tells the user when today's steps earn points: one quiet watch notification when
a step tier (5,000 or 10,000) raises the day's points. It is also the on-watch test of
`Toybox.Notifications`, which #020's other alerts will reuse. It serves "know a session's worth
while there is still time to act on it", for steps.

## Not in scope

- The other #020 alerts: weekly goal reached, close or missed, and the nudge to confirm a
  tentative session.
- A shorter temporal wake. The steps event (below) gives a prompt alert for much less battery.
- Vibration, tones or the backlight from our code (`Toybox.Attention`). The watch's own
  notification settings decide how the alert shows.
- Notification actions (buttons) and `registerForNotificationMessages`.
- The data field. It does not change.

## Acceptance criteria

- [x] When today's steps reach a tier **and** that tier raises the day's points, the background
      shows one notification: title `+50 points`, subtitle `5,000 steps today` (or
      `10,000 steps today`). The title is the gain in the day's points, not the tier's value.
      Unit tests and on the watch.
- [x] No notification when the tier adds nothing. Example: a session already scored 100 today
      (its **low** end, D-033), so 5,000 or 10,000 steps add nothing. Unit test.
- [x] Example of a partial gain: a session scored 50, then 10,000 steps → `+50 points`,
      `10,000 steps today`. Unit test.
- [x] Each tier fires at most once per day. If one wake sees both tiers passed, it shows one
      notification for the higher tier only. The 10,000 notification replaces the 5,000 one
      (`:dismissPrevious`). Unit tests.
- [x] If the app is open in the foreground when it first sees the new tier, it shows no
      notification. It marks the tier as announced. Unit test.
- [x] The alert comes soon after the tier is reached, not at the next hourly wake. The watch's
      steps event wakes the background at every 1,000 steps. Unit tests and on the watch.
- [x] A steps event that finds no new tier stops at once, with no rebuild work, and so does one
      while the alerts are off. A tier that adds nothing is still marked, so the events after
      it stay cheap. Unit tests.
- [ ] Settings has a **Step alerts** item, On or Off, default On. Off means no notifications,
      and tiers passed while Off are marked as announced, so turning it On later doesn't fire
      old ones. Simulator and on the watch.
- [ ] A tap on the notification opens the app. A swipe dismisses it. On the watch.
- [x] Each decision is journalled as a `NOTIFY` line, so a log pull shows what happened.
      On the watch.
- [x] Both apps build and all tests pass (`Check-Repo.cmd -MonkeyC`).

## Approach

1. **Manifest:** add the `Notifications` permission to `apps/glance/manifest.xml`. Keep
   `minApiLevel` at 3.3.0. Guard the call with `Toybox has :Notifications`, so a watch below
   API 5.1 skips it instead of crashing.
2. **`StepAlert.mc`** (new, `(:background)`), with three parts:
   - A pure `gain(steps, bestLow, announced, schema)`. It returns the points to announce, or 0.
     `stepPoints = Classifier.stepPoints(steps, schema)`, and the gain is
     `stepPoints − max(bestLow, announced)` when positive. `bestLow` is today's best session or
     manual entry without steps (the summary's `W_TODAY_LOW`). `announced` is the step points
     already announced today.
   - `check(foreground)`, called in `Rebuild.wakeWith` just after `Week.update()`. It reads the
     summary, the stored alert state and the setting. Then it shows the notification, or only
     marks the tier, and journals the result. It marks a tier that adds nothing as well.
   - `onSteps()`, for the steps event. It compares today's live steps with the stored alert
     state. Only a tier not yet announced or marked, with the alerts on, runs a full wake
     (`Rebuild.wake(TRIGGER_STEPS)`, journalled as `STEPSWAKE`). Every other event returns at
     once.
3. **Steps event** (added 3 Oct, at the user's request): `onStart` registers
   `Background.registerForStepsEvent()` (API 2.3), which fires at every multiple of 1,000
   steps. The tiers are multiples of 1,000, so the event fires at each tier.
   `TallyService.onSteps` calls `StepAlert.onSteps()`. The hourly wake stays as the fallback.
4. **Storage** (`Store.mc`): `KEY_STEP_ALERT = "stepalert"` holds `[day start, points
   announced]`. A new day start resets it. `KEY_STEP_ALERTS_ON` mirrors the setting, because
   the background may not read Properties (the same reason as `KEY_MAX_HR`). The foreground
   writes the mirror when the app opens and when the setting changes. A missing key means On.
5. **The call:** `Notifications.showNotification("+50 points", "5,000 steps today",
   {:dismissPrevious => true})`. There's no `:icon`, so the app icon is used. There are no
   `:actions`, so the watch's default launch and dismiss apply. The strings are built in code,
   because background code can only load resources marked `scope="background"`. A failed call is
   caught and journalled as a problem. The tier still counts as announced, so it can't retry
   every hour.
6. **Setting:** `stepAlerts`, a boolean in `properties.xml`, default `true`. Settings gets a
   `ToggleMenuItem` labelled `Step alerts`.
7. **Journal:** `NOTIFY,<epoch>,<day start>,<steps>,<step points>,<gain>,<outcome>`, where the
   outcome is `sent`, `silent`, `off`, `fail` or `none`. A steps event that runs a full wake
   adds `STEPSWAKE,<epoch>,<steps>`.
8. **Tests** in `apps/glance/test/`: the cases in the criteria, run on `gain` and on `check` with
   `Week.stepsForTest`, with the notification call stubbed out.

**Rejected:**

- *Always fire at 5,000 and 10,000.* On a workout day `+50 points` could be false (VISION: a
  close-but-wrong number is worse than none).
- *Only the existing wakes.* This was the first version. On the watch, an alert could come up
  to an hour late, and the user asked for a prompter one (3 Oct).
- *A shorter temporal wake (15 or 30 minutes).* Every wake runs the full rebuild work, so it
  costs more battery than the steps event, and it still leaves a delay.
- *`Background.requestApplicationWake`.* It asks the user to open the app, which is more
  intrusive than a notification.

## Open questions

- Does the VA5 vibrate for a Connect IQ notification, and does it obey Do Not Disturb and sleep
  mode? Reports differ by device (the FR955 had no vibration, the Epix 2 Pro had it). Assumed:
  the watch's own settings decide, and we accept what it does. The on-watch test records it.
- Is a notification sent from the background shown at all on the VA5? One report says a Venu 3S
  showed it in the simulator only. If the VA5 doesn't show it, this spec stops at a
  `PLATFORM.md` finding, and #020 is re-planned.
- Does the steps event fire on the VA5, and at every 1,000 steps? The SDK docs say so, and the
  VA5's device file has it, but we haven't measured it. `STEPSWAKE` lines and the alert's time
  will show it. If it doesn't fire, the hourly wake still delivers the alert.

## Risks and rollback

- No effect on scoring, sessions or stored weeks. The feature only reads the summary.
- Background memory (64 KB): one small module and two short arrays. The `HEALTH` peak memory
  line shows the cost.
- The simulator dismisses these notifications at once, so only the watch can prove the
  display. The `NOTIFY` line proves the decision.
- Battery: the steps event adds about one background start per 1,000 steps, so 10 to 15 on a
  typical day. Each one reads one Storage key and stops. At most two a day run a full wake.
- The new permission matters for the store (#021): reviewers judge permissions.
- To roll back, revert the PR. The two new Storage keys are then unused and harmless.

## Verification

- 2 Oct: `Check-Repo.cmd -MonkeyC` passed. Both apps built. The glance tests passed
  (81, none failed), including the 11 `stepAlert_*` tests in
  `apps/glance/test/StepAlertTest.mc`. They cover each criterion except the on-watch ones:
  gain arithmetic, once per tier, 5,000 then 10,000, both tiers in one wake, a session that
  already scored more, a partial gain, app open, the setting off, a new day, a stale summary,
  and a real wake.
- 2 Oct: the first build (existing wakes only) was deployed to the VA5 for a wear test.
- 3 Oct: the steps event was added. `Check-Repo.cmd -MonkeyC` passed, with 89 glance tests,
  including `stepAlert_stepsEventWakesOnlyForANewTier`,
  `stepAlert_aTierThatAddsNothingIsStillMarked` and `stepAlert_stepsEventAnnouncesAtTheTier`.
- 11 Oct: the log pull had `NOTIFY` lines (the #032 report's false `LOST LOG` alarm missed
  them, ROADMAP #032).
- 13 Oct: on the VA5 since 2 Oct, the notifications show and work well (user report). Not
  reported one by one: the steps event's timing, the Step alerts toggle, tap to open, and
  vibration. A later log pull's `STEPSWAKE` lines show the timing.
- 13 Oct: renumbered #043, since #040 went to the UI refresh, and its "now" and "today"
  moved to `Clock` (#041).
- 18 Oct log pull: **the steps event works on the VA5.** Five `STEPSWAKE` lines, each within
  about 100 steps of a tier, and each followed by its `NOTIFY` line within a second: 5,093 steps
  on 12 Oct (sent), 5,021 and 10,000 on 13 Oct (both sent, the second mid-run), 5,004 on 14 Oct
  (`none`: a manual entry had already scored 100 that day) and 10,002 on 17 Oct (sent, `+50`).
- 18 Oct log pull: from 15 to 17 Oct the 5,000 tier was marked `off` by ordinary hourly wakes,
  with no `STEPSWAKE` before it, which is how the code behaves with Step alerts Off. By 22:32 on
  17 Oct it was On again: the 10,000 tier sent `+50`, and the 5,000 tier marked that afternoon
  didn't fire late. Still to confirm with the user: that the setting was turned Off and On by
  hand, not reset by a deploy. Also still open: tap to open and swipe to dismiss.
