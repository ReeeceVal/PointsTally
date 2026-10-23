# 048 — Pace line on the glance

**Status:** draft
**Roadmap:** #048 · **Area:** ui · **Branch:** `feat-glance-pace-line`

## In short

- An optional marker on the glance: where your total should be by now.

## Where it sits

- Stage: draft, waiting for you to agree
- Needs first: nothing
- Affects: the glance only
- Next: you settle the choices below, then an agent builds it

## Changes

- New Pace line setting, off by default
- When on, a marker crosses the glance's points bar
- The marker is where the total should be by now
- Filled tiles past the marker means you're ahead
- No new text on the glance

## Your call

1. Smooth through the week, or a step per day? **Default:** smooth
2. Hide the marker once the goal is reached? **Default:** hide it
3. On or off for new installs? **Default:** off
4. Draw it while the glance is out of date? **Default:** yes, it already warns

## Not doing

- The week view's ring and day columns
- Ahead or behind text on the glance
- Alerts when falling behind
- A smarter target, such as rest days
- Changing how the weekly goal is worked out

## Risks

- Sessions and scoring: none, it only draws
- Memory: the glance is near its limit; the build checks it
- Clock changes: up to an hour off, barely visible
- Existing installs: none, it's off by default

## Done when

- With the setting off, the glance looks exactly as today
- With it on, the marker sits where expected on the watch
- Ahead and behind both read clearly at a glance

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

**Why:** the glance shows how far the week has got towards the goal, but not whether that is
enough for the day of the week. Staying ahead of a pace line all week beats finding out on
Thursday that 300 points are missing. VISION principle 4 (show the actionable number): "am I
ahead or behind?" answered at a glance, with no new text.

### Acceptance criteria

- [ ] A **Pace line** toggle in the app's Settings (on/off), **off by default**, stored as the
      `paceLine` property. Off, the glance is unchanged pixel for pixel (CI's screens).
- [ ] On, a vertical marker crosses the tile bar at the pace for the current moment:
      `goal × (now − week start) / 7 days`, 0 at Saturday 00:00 and the goal at Friday 24:00
      (unit test of the pure pace function at the week's start, middle and end, and clamped
      outside it).
- [ ] The marker sits on the same scale as the tiles (one tile = 50 points), so it lines up
      with the tile boundaries at multiples of 50 (unit test or screens).
- [ ] It stands out over filled tiles, outlined pending tiles and the thin track alike: taller
      than the bar and a contrasting colour. Ahead or behind is read from whether the filled
      tiles reach past it; colour is never the only cue (#040). Checked in the screens build
      with one state **ahead** and one **behind**.
- [ ] Ahead or behind is judged on the **low** total only; pending points stay outlined and may
      cross the line, which reads as "ahead if confirmed" (D-033).
- [ ] Once the goal is reached the marker is hidden (Your call 2).
- [ ] The glance stays within its 40 KB budget in CI's capture build, with the line on.
- [ ] On the VA5: the marker is visible and in the right place on a weekday morning and evening.

### Approach

- `apps/glance/source/TallyGlance.mc`: after drawing the tiles, if `paceLine` is on and the goal
  isn't reached, draw a 2–3 px vertical line at `x = width × pace / (tiles × BLOCK)`, extending
  a few pixels above and below the bar. Reads only what the glance already has: the goal setting,
  the stored `W_WEEK_START`, and `Clock.now()` (never `Time.now()`, so the screens build can fix
  it). No rule code is loaded (#016's glance rule).
- The current week's start comes from `W_WEEK_START` stepped on by whole weeks when the stored
  week is old, the same staleness test `tally()` already makes. Saturday as the week's start
  stays in `PointsConfig` via `Week.update`, never a literal in the glance.
- A small pure function (`pace(goal, weekStart, now)`) so it can be unit-tested in
  `apps/glance/test/` without a `Dc`.
- `Settings.mc`: a `ToggleMenuItem` beside Step alerts. `resources/settings/properties.xml`:
  `paceLine`, boolean, `false`.
- `tools/screens/ScreenTour.mc` and `GlanceDemo`: two new glance states with the line on (ahead,
  behind), approved through `Approve-Screens.cmd`. Existing screens don't change.
- **Your call 1, the alternative:** a step per day, the line jumping to the end of today's share
  at midnight. Simpler to read as "today's target", but it says "behind" every morning until
  something is earned, and a straight line already moves only about 4 points an hour at a 650
  goal.
- **Your call 2:** past the goal the tiles turn green and the line has nothing left to say.
- **Your call 3:** off because the user asked for it as an option; on would make it
  discoverable for friends (#042).
- **Your call 4:** when the glance says `since 14:20` the total is old but the line keeps
  moving, so it may look further behind than the user is. The stale warning is already on
  screen, so it is still drawn.

### Rollback

- Glance memory is the tightest budget in the app: the Ring style was cut in #040 for 1.4 KB.
  This should be a few hundred bytes (one property read, a division, one line). CI's budget check
  catches an overrun; if it does, this waits for room as the Ring style does.
- Daylight saving: seven days of seconds is an hour off across a clock change, at most a
  quarter of a tile's width at the end of the week. Acceptable; noted for #022's other regions.
- Nothing stored changes, and the setting defaults to off. Rollback is removing the setting and
  the draw call.

### Verification
