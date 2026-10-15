# 048 — Pace line on the glance

**Status:** draft
**Roadmap:** ROADMAP.md #048 · **Area:** ui
**Branch:** `feat-glance-pace-line`

## Goal

The glance shows how far the week has got towards the goal, but not whether that is enough for
the day of the week. An optional **pace line** over the tiles marks where the total should be by
now to reach the goal on time, so the user can try to stay ahead of it all week rather than
finding out on Thursday that 300 points are still missing. It serves VISION principle 4 (show
the actionable number): "am I ahead or behind?" answered at a glance, with no new text.

## Not in scope

- The week view's ring or day columns. The glance only; the week view could take the same
  marker later as its own small change.
- Any text on the glance line (`+40 ahead`, `−60`): the line has no room for it (#047).
- A notification when falling behind (#020's territory).
- A smarter target than a straight line, for example one that knows step points come daily or
  that the user rests on Sundays.
- Changing how the goal is worked out (#035). The line follows whatever goal the glance shows.

## Acceptance criteria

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
- [ ] Once the goal is reached the marker is hidden (assumed, see Open questions).
- [ ] The glance stays within its 40 KB budget in CI's capture build, with the line on.
- [ ] On the VA5: the marker is visible and in the right place on a weekday morning and evening.

## Approach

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
- **Rejected:** a step per day (the line jumps to the end of today's share at midnight). Simpler
  to read as "today's target", but it says "behind" every morning until something is earned, and
  a straight line already moves only about 4 points an hour at a 650 goal. Kept as an open
  question in case the user prefers it.

## Open questions

- **Smooth or stepped?** Assumed smooth through the week. The alternative is the end-of-today
  target described under Approach.
- **Hide past the goal?** Assumed hidden once the low total reaches the goal: the tiles turn
  green and the line has nothing left to say.
- **Default?** Assumed off, since the user asked for it as an option. On would make it
  discoverable for friends (#042).
- **Shown while stale?** When the glance says `since 14:20` the total is old but the line keeps
  moving, so it may look further behind than the user is. Assumed: still drawn, since the stale
  warning is already on screen.

## Risks and rollback

- **Glance memory.** The tightest budget in the app: the Ring style was cut in #040 for 1.4 KB.
  This should be a few hundred bytes (one property read, a division, one line). CI's budget check
  catches an overrun; if it does, this waits for room as the Ring style does.
- **Daylight saving.** Seven days of seconds is an hour off across a clock change. At most a
  quarter of a tile's width at the end of the week; acceptable, noted for #022's other regions.
- Nothing stored changes, and the setting defaults to off, so existing installs look the same.
  Rollback is removing the setting and the draw call.

## Verification
