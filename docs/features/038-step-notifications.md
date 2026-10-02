# 038 — Step notifications

**Status:** building
**Roadmap:** ROADMAP.md #038 (the first slice of #020) · **Area:** ui
**Branch:** `feat-step-notifications`

## Goal

The glance app tells the user when today's steps earn points: one quiet watch notification when
a step tier (5,000 or 10,000) raises the day's points. It is also the on-watch test of
`Toybox.Notifications`, which #020's other alerts will reuse. It serves "know a session's worth
while there is still time to act on it", for steps.

## Not in scope

- The other #020 alerts: weekly goal reached, close or missed, and the nudge to confirm a
  tentative session.
- Extra wakes. The check rides on the wakes that exist today (hourly, activity completed, app
  opened). A delay of up to an hour is accepted, to save battery.
- Vibration, tones or the backlight from our code (`Toybox.Attention`). The watch's own
  notification settings decide how the alert shows.
- Notification actions (buttons) and `registerForNotificationMessages`.
- The data field. It does not change.

## Acceptance criteria

- [ ] When today's steps reach a tier **and** that tier raises the day's points, the background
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
- [ ] Settings has a **Step alerts** item, On or Off, default On. Off means no notifications,
      and tiers passed while Off are marked as announced, so turning it On later doesn't fire
      old ones. Simulator and on the watch.
- [ ] A tap on the notification opens the app. A swipe dismisses it. On the watch.
- [ ] Each decision is journalled as a `NOTIFY` line, so a log pull shows what happened.
      On the watch.
- [x] Both apps build and all tests pass (`Check-Repo.cmd -MonkeyC`).

## Approach

1. **Manifest:** add the `Notifications` permission to `apps/glance/manifest.xml`. Keep
   `minApiLevel` at 3.3.0. Guard the call with `Toybox has :Notifications`, so a watch below
   API 5.1 skips it instead of crashing.
2. **`StepAlert.mc`** (new, `(:background)`), with two parts:
   - A pure `gain(steps, bestLow, announced, schema)`. It returns the points to announce, or 0.
     `stepPoints = Classifier.stepPoints(steps, schema)`, and the gain is
     `stepPoints − max(bestLow, announced)` when positive. `bestLow` is today's best session or
     manual entry without steps (the summary's `W_TODAY_LOW`). `announced` is the step points
     already announced today.
   - `check(foreground)`, called in `Rebuild.wakeWith` just after `Week.update()`. It reads the
     summary, the stored alert state and the setting. Then it shows the notification, or only
     marks the tier, and journals the result.
3. **Storage** (`Store.mc`): `KEY_STEP_ALERT = "stepalert"` holds `[day start, points
   announced]`. A new day start resets it. `KEY_STEP_ALERTS_ON` mirrors the setting, because
   the background may not read Properties (the same reason as `KEY_MAX_HR`). The foreground
   writes the mirror when the app opens and when the setting changes. A missing key means On.
4. **The call:** `Notifications.showNotification("+50 points", "5,000 steps today",
   {:dismissPrevious => true})`. There's no `:icon`, so the app icon is used. There are no
   `:actions`, so the watch's default launch and dismiss apply. The strings are built in code,
   because background code can only load resources marked `scope="background"`. A failed call is
   caught and journalled as a problem. The tier still counts as announced, so it can't retry
   every hour.
5. **Setting:** `stepAlerts`, a boolean in `properties.xml`, default `true`. Settings gets a
   `ToggleMenuItem` labelled `Step alerts`.
6. **Journal:** `NOTIFY,<epoch>,<day start>,<steps>,<step points>,<gain>,<sent|silent|off|fail>`.
7. **Tests** in `apps/glance/test/`: the cases in the criteria, run on `gain` and on `check` with
   `Week.stepsForTest`, with the notification call stubbed out.

**Rejected:**

- *Always fire at 5,000 and 10,000.* On a workout day `+50 points` could be false (VISION: a
  close-but-wrong number is worse than none).
- *A shorter temporal wake near a tier.* It costs battery, and the user accepts a delay.
- *`Background.requestApplicationWake`.* It asks the user to open the app, which is more
  intrusive than a notification.

## Open questions

- Does the VA5 vibrate for a Connect IQ notification, and does it obey Do Not Disturb and sleep
  mode? Reports differ by device (the FR955 had no vibration, the Epix 2 Pro had it). Assumed:
  the watch's own settings decide, and we accept what it does. The on-watch test records it.
- Is a notification sent from the background shown at all on the VA5? One report says a Venu 3S
  showed it in the simulator only. If the VA5 doesn't show it, this spec stops at a
  `PLATFORM.md` finding, and #020 is re-planned.

## Risks and rollback

- No effect on scoring, sessions or stored weeks. The feature only reads the summary.
- Background memory (64 KB): one small module and two short arrays. The `HEALTH` peak memory
  line shows the cost.
- The simulator dismisses these notifications at once, so only the watch can prove the
  display. The `NOTIFY` line proves the decision.
- The new permission matters for the store (#021): reviewers judge permissions.
- To roll back, revert the PR. The two new Storage keys are then unused and harmless.

## Verification

- 2 Oct: `Check-Repo.cmd -MonkeyC` passed. Both apps built. The glance tests passed
  (81, none failed), including the 11 `stepAlert_*` tests in
  `apps/glance/test/StepAlertTest.mc`. They cover each criterion except the on-watch ones:
  gain arithmetic, once per tier, 5,000 then 10,000, both tiers in one wake, a session that
  already scored more, a partial gain, app open, the setting off, a new day, a stale summary,
  and a real wake.
- On the watch: not yet checked.
