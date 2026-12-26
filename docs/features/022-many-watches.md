# 022 — Weekly Points on many watches

**Issue:** #94
**Roadmap:** `022` · **Area:** platform · **Branch:** `br/project-thread-uzv8km`

## In short

- Weekly Points runs on every recent Garmin watch, not only the vivoactive 5.

## Where it sits

- Needs first: Weekly Points (#256), which is merged.
- Affects: the vivoactive 5 keeps its look; its lists gain two rows.
- Next: a private beta on these watches. Older watches are #258.

## Changes

- The app works on the newer watches: Forerunner, fenix, epix, Venu, vivoactive, Instinct.
- Every screen sizes itself to the watch and its fonts.
- On a small glance the gradient goes first, then the signs, then the bars.
- Both rows, their numbers and their goals always stay.
- Up and Down move between last week, this week and sleep.
- Start opens the page's list, with Update now at the top.
- Back returns to this week, then closes the app.
- Both weekly goals can be set on the watch.
- Every watch shows page dots on the left; ones with Up and Down also get a mark by Start.

## Your call

1. Which watches? **Decided (25 Dec):** the newer ones, about 70.
2. What gives way when it's tight? **Decided (25 Dec):** gradient, signs, then bars.
3. Buttons? **Decided (25 Dec):** a sensible structure, thought through for button users.
4. When do the checks run? **Decided (24 Dec):** only by hand, on GitHub.

## Not doing

- Older watches without glances or with half the memory (#258).
- A tuned design for each model.

## Risks

- Real watches: only the vivoactive 5 has been worn; the rest are simulator checks.
- Existing installs: none affected; settings and data stay as they are.

## Done when

- Every listed watch builds, starts and shows every screen with nothing cut off.
- One page of pictures shows each kind of watch.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Navigation

One column of pages, the same for buttons and touch. This week is home.

| Where | Up / swipe down | Down / swipe up | Start / tap | Back / swipe right |
|---|---|---|---|---|
| Last week | stays | this week | last week's list | this week |
| This week | last week | sleep, with a sleep goal | this week's list | closes the app |
| Sleep | this week | stays | the nights' list | this week |
| A list | up a row | down a row | opens the row | the page |
| A night | - | - | - | the nights' list |

- This week's list: Update now, the days (each opens its manual points), Settings.
  The nights' list: Update now, this week's nights, last week's total and nights, Settings.
  Settings (the user's ask, 26 Dec): Exercise goal, Sleep goal, Exercise alerts, Sleep alerts, Key guide (#261), Version.
- So each thing is Start plus rows of one list: no hidden long press. Holding Up (the menu
  action) opens the same list as Start, since some users try that first.
- Before this, Back closed the app from last week but not from sleep.
- Page dots show on every watch, as in Garmin's own Sleep Score (the user's ask, 25 Dec): down the
  left edge, filled for this page and hollow for the rest, two without a sleep goal and three with.
- The Start mark shows only on watches with an Up button (`BUTTON_INPUT_UP`), as Garmin's own
  apps do there. Many of those also have touch, so touch isn't the test.

### Approach

- `apps/weekly/manifest.xml` lists the 69 watches on Connect IQ 5 or later with 64 KB for the
  glance and the background. The three with 32 KB stop with a system error at launch.
- `Page.mc` holds the layout of the week, last week and sleep: rows take their height from the
  watch's fonts, and what lies on a round screen is kept inside the ring. On a rectangle a straight
  bar at the top stands in for the ring, which would cut through the corners' text.
- `WeeklyGlance.mc` measures its rows against the glance's height, then drops the signs, then the
  bars. The gradient is off on 64-colour screens, chosen when it's built (`screen/mip`).
- `Draw.mc` is the only place that draws words, so the check can swap in one that reports them.
- Alerts are left out where the watch has no notifications (`Alert.on`).
- Each watch gets the launcher icon in its own size (`monkey.jungle`, `icons/`).

### Checking many watches

- `tools/watches/check.py` builds the release app and a tour of made-up weeks for each watch, runs
  both, and fails on a crash, a missing screen, words cut off or touching, a scaled icon, or under
  12 KB free in the glance. It runs only by hand on GitHub (`weekly-watches` in `ci.yml`).
- It can't judge looks: the page of pictures is for that.

### Acceptance criteria

- [x] All 69 watches build, start and show every screen, with no text cut off or touching (simulator).
- [x] The glance keeps over 12 KB free on each (simulator: about 22 KB).
- [x] Each has a launcher icon in its own size (compiler).
- [x] The vivoactive 5 looks as before, but for the new list rows (simulator).
- [ ] The buttons feel right on a watch with Up and Down (on a watch; none has been tried).

### Existing paths this mirrors

- The exercise goal on the watch does what the sleep goal's row did: saves the setting, updates the
  glance's stored figures and redraws (`Goals.mc`). As a manual entry does, an exercise goal marks a
  week it already reaches as told, so no alert follows it.

### Rollback

- Take the watches back out of the manifest; the vivoactive 5 needs nothing undone.

### Verification

- 25 Dec: the unit tests pass. The first check of all 72 watches built every one; three crashed at
  launch (left out) and about 20 had text cut off, which the new layout fixed.
- 25 Dec: the simulator shows neither the feel of the buttons nor a round screen's true edge at the
  glance, which it draws at the top of the list, so it clips the first row's corner on some.
