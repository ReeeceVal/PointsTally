# first-open-prompt — First-open prompt

**Issue:** #163
**Roadmap:** `first-open-prompt` · **Area:** ui · **Branch:** `feat-first-open-prompt`

## In short

- The first open asks once for goal and birth date.

## Where it sits

- Needs first: nothing
- Affects: the first open on every watch, the widget too
- Unblocks: the store listing, which needs it first
- Next: you agree this, then it gets built

## Changes

- First open goes straight into the settings pickers
- Goal, then birth year, month and day
- Leaving the year or month unset skips the rest
- Each opens on its current value
- After the last OK, a welcome screen with the goal burst
- It says you're all set and settings can change any time
- A tap or any button then opens the week
- It never appears again; Settings still changes them

## Your call

1. What shows first? **Decided (9 Nov):** the pickers, nothing before them
2. How much birth date? **Decided (9 Nov):** year, month and day
3. Pressing back partway? **Decided (9 Nov):** finished, never asked again
4. Who gets asked? **Decided (9 Nov):** everyone once, widget and updates too
5. Picks made before backing out? **Decided (9 Nov):** kept
6. App closed or timed out partway? **Decided (9 Nov):** same as backing out
7. Workouts already scored before answering? **Decided (9 Nov):** left as scored
8. On the widget, when does it ask? **Decided (9 Nov):** first tap into the week
9. What does the welcome screen say? **Decided (9 Nov):** you're all set; change settings any time
10. Is it animated? **Decided (9 Nov):** yes, the goal burst, no vibration
11. How does it end? **Decided (9 Nov):** a tap or any button
12. Who sees it? **Decided (9 Nov):** only after OK, not after backing out

## Not doing

- Asking about max HR override or alerts
- Re-scoring stored workouts (its own roadmap item)
- Anything on the glance or the data field

## Risks

- Sessions and scoring: a workout scored before answering keeps its points
- Memory: none on the glance or background; app only
- Existing installs: asked once, and OK keeps each value

## Done when

- A fresh install asks all four, welcomes you, never asks again
- The goal picked shows on the week screen and glance
- Backing out at any step lands on the week and stays done
- Updating over an existing install asks once, showing your values

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**Asked once** (unit tests in `apps/glance/test/FirstOpenTest.mc`; the widget compiles the same `FirstOpen.mc`)
- [x] With no `prompted` key, `FirstOpen.due()` is true; after `FirstOpen.mark()` it is false.
- [x] `FirstOpen.nextIndex` walks `weeklyGoal`, `birthYear`, `birthMonth`, `birthDay`, then -1, and stops early at a year or month left unset, because `MaxHr` would ignore what came after it.
- [x] A value saved through `saveSetting` reaches `Week.currentGoal()` (goal) and `Store.KEY_MAX_HR` (birth date), the same as a Settings pick.

**The flow** (simulator, glance app and `-Project` widget build)
- [x] Fresh Storage: opening the app shows the four pickers in order, then the welcome screen, then on a tap the week screen with the chosen goal.
- [x] The welcome screen plays the burst, then rests, and a tap leaves it for the week.
- [ ] Any button or swipe leaves it once too, with no vibration from the burst, and an unset year or month reaches it early, all on a real watch.
- [ ] Back on each of the four pickers lands on the week screen, keeps earlier picks, and the next open doesn't ask.
- [ ] Widget: swiping past asks nothing; the first tap into the week asks; the next tap doesn't.
- [ ] A week already at the goal plays the burst after the pickers, not behind them.

**Nothing else moves** (CI)
- [x] The glance and background peaks are unchanged within 1 KB (`HEALTH`).
- [x] The screens tour and the catalogue show no picker, their other images are unchanged, and the tour has one new screen, `midweek-welcome`, at rest.

### Approach

- **Hook:** `WeekView.onShow`, at its top: if `FirstOpen.due()`, mark, push the first picker, return. `onShow` runs again when the pickers leave, which reloads `WeekData` with the new goal and lets `Celebrate` run then. `WidgetView` overrides `onShow` without calling up, so the widget's front screen never asks and its tap-pushed `WeekView` does, which is decision 8 with no widget code.
- **Don't push from `getInitialView`:** the watch has no view to push on yet. `pushView` inside `onShow` works on the Vivoactive 5 simulator (Verification). If a watch refuses it, start a one-shot `Timer` from `onShow` (as the burst does) and push from it.
- **Mark before showing:** the flag is written before the first picker, so a crash, a timeout or the watch closing the app can't loop the prompt (decisions 3 and 6). If that write throws, don't prompt on this open: an unwritable flag would otherwise ask on every show. If the push throws, nobody was asked, so the flag comes off for the next show. A push the watch ignores without an error would still lose the prompt, which is what the widget's unticked check is for.
- **The chain:** split `openSettingPicker` into `settingPicker(key, label)` (builds it) and the existing push. `SettingPickerDelegate` takes `_menu as SettingsMenu?`, null meaning the prompt. On accept it saves as now, then refreshes the menu and pops, or in the prompt saves through `FirstOpen.save` and `switchToView`s the next picker, or the welcome after the last. Because `switchToView` replaces the top view, the stack is only ever week view plus one picker, so Back from any picker is the existing `onCancel` pop, with no extra code (decision 3).
- **`FirstOpen.mc`**, foreground only: `due()`, `mark()`, `start()`, `save(key, value)`, `advance(key, value)`, `nextIndex(key, value)`. New key `Store.KEY_PROMPTED = "prompted"`, a Number set once, read nowhere else.
- **Welcome (`WelcomeView.mc`, decisions 9 to 12):** `FirstOpen.advance` replaces the last picker with it through `switchToView`, so Back from a picker never reaches it and leaving it is one pop to the week. It plays the burst's timing (`Celebrate.FRAMES`) without `Celebrate.vibrate`; `sparks` moves from `WeekView` to `Marks` so both draw the same ones. The screens tour builds it at rest, since a frame of the animation can't be compared. Touch watches can fire `onTap` and `onSelect` for one tap, so its delegate leaves once and waits 100 ms before the pop: the second event is ignored there, instead of a second pop closing the app or the week screen opening the day list. Input in the first 400 ms after the first draw is the end of the OK tap and is ignored. `BurstClock` (in `Celebrate.mc`) runs the frames for both this and the week view.
- **Titles and ranges:** the first four of `SETTING_KEYS` and `SETTING_TITLES`, unchanged, so the pickers add no strings. The welcome adds its own, and both its headline and its two lines step down a font when too wide.
- **Birth year:** the existing picker opens on the Garmin profile's year when none is set. OK then saves it as an explicit year, turning `birthYearFromProfile` off, as Settings does today. Accepted.
- **Scoring order:** `Lifecycle.opened` rebuilds before the first view, and the background can run before the first open (`onStart` registers it in every process). So a rebuild can always beat the answer, and moving the prompt earlier wouldn't fix it. Rows keep the low and high they were written with; nothing re-scores them until `036` (#97). Decision 7.
- **Screens and demo builds:** the simulator wipes Storage, so `ScreenTour` and `Sim.cmd open -Demo` would hit the prompt. Seed `prompted` in the tour's and `GlanceDemo`'s setup.
- **Rejected:** a separate setup menu (a new screen for something seen once); a screen before the first picker (one more step before anything useful); skipping users who already set something (a check that still asks anyone on all defaults); returning a picker from `getInitialView` (popping it would exit the app).

### Existing paths this mirrors

- **Settings menu picker** (`SettingPickerDelegate.onAccept`): `Switches.set`, `storeMaxHr()`, `_menu.refresh()`, `popView`. The prompt does the same first two through the same delegate, except that OK on a picker left where it opened saves nothing, so a goal typed off the list's steps (625) isn't rounded ("OK keeps each value"). `Lifecycle.opened` has already run `storeMaxHr()` for that case. There is no menu to refresh. It moves to the next picker or the welcome.
- **Phone settings** (`Lifecycle.settingsChanged`): also `snapSettings()`, `StepAlert.storeSetting()` and a reload of the view on show. Not needed: picker values are in range by construction, alerts don't change, and `WeekView.onShow` reloads when the pickers leave.
- **The goal:** `Week.currentGoal()` and `TallyGlance.weeklyGoal()` read the property live, so the summary needs no `Week.update()`, the same as a Settings change.

### Rollback

Revert the PR. A leftover `prompted` key is ignored. Values the user picked stay, as any Settings change would.

### Verification

- (9 Nov) Spec written; decisions 1 to 4 agreed with the user in chat, 5 to 8 agreed with the spec.
- (9 Nov) Vivoactive 5 simulator, a throwaway build calling the real delegates on a timer: the first picker opens from `WeekView.onShow` (no fallback timer needed), four accepts walk the pickers to the week screen and save each value, and `onCancel` on the second picker lands on the week with `due()` false. Not covered: real button presses, and the widget's tap path (the vívoactive 4 lacks `getCurrentView`, so the same script can't run there).
- (9 Nov) CI on the final code: glance 135, widget 45 and field 49 tests passed, 13 screens with 0 changed. Glance peak 41.9 KB against `main`'s 41.7 (the glance loads the background's code too), app peak 89.5 KB against 88.8.
- (9 Nov) The user tried the pickers on their Vivoactive 5 and asked for a welcome after them (decisions 9 to 12).
- (9 Nov) Vivoactive 5 simulator, the same throwaway script: the last accept shows the welcome; `onSelect` then `onTap` lands on the week and doesn't close the app; `onCancel` on a picker skips the welcome; a year of 0 reaches the welcome early and `onBack` leaves it. Not covered: real presses, how the burst looks in motion, and the welcome's fit on watches other than the Vivoactive 5.
- (9 Nov) CI with the welcome, on the PR merged with `main`: glance 138 and widget 45 tests passed, only `midweek-welcome` new. Glance peak 43.1 KB against `main`'s 43.0, app peak 92.1 KB against 89.9.
- (9 Nov) CI after the review fixes: glance 139 and widget 45 tests passed, 14 screens with 0 changed. Glance peak 43.1 KB, app peak 92.4 KB.
- (9 Nov) The user tapped through the pickers and the welcome on their Vivoactive 5 on the final code. Still open: the widget's tap path on a vívoactive 4, and the welcome's fit there.
