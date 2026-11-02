# goal-met-colour — Purple tiles when the goal is met

**Issue:** #117
**Roadmap:** `goal-met-colour` · **Area:** ui · **Branch:** `feat-goal-met-colour`

## In short

- Once the week's goal is met, the glance's tiles turn purple.

## Where it sits

- Needs first: nothing
- Affects: the glance's tiles, and the vívoactive 4 widget's ring
- Next: you check the screenshots, then the widget on a vívoactive 4

## Changes

- Goal met: the glance's filled tiles go purple, not green
- One purple for every filled tile, today's included
- The glance's total stays green
- The vívoactive 4 widget: its ring goes purple at the goal
- The widget's second lap goes purple too; its total stays green
- The app's week view stays as it is, ring included

## Your call

1. What turns purple: the tiles or the glance's panel? **Decided (2 Nov):** the tiles
2. Today's tiles a lighter purple than earlier days? **Decided (2 Nov):** no, one purple
3. Which purple? **Decided (2 Nov):** the manual entries' purple
4. The app's week view ring turns purple too? **Decided (2 Nov):** no, it stays green
5. The vívoactive 4 widget follows? **Decided (2 Nov):** yes, its ring only
6. The widget's second lap? **Decided (2 Nov):** the same purple

## Not doing

- Recolouring the glance's panel (the watch's preset, already purple)
- The week view's ring, total, goal line or sparks
- The tiles before the goal is met (blue, as now)

## Risks

- Sessions and scoring: none; colour only, no rule code touched
- Memory: none worth measuring; one colour swapped, no new code in the glance
- Existing installs: none; nothing stored changes
- Purple tiles on a purple panel may read faintly; checked in the screenshots

## Done when

- A week past its goal shows purple tiles and a green total
- A week short of its goal still shows blue tiles
- The vívoactive 4 widget's ring is purple past the goal

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**Glance**

- [ ] Goal reached: every filled tile (earlier days and today) is `Palette.MANUAL` (screens: `goal-glance.png`).
- [ ] Goal reached: the total stays `Palette.GOAL_TODAY` (screens: `goal-glance.png`).
- [ ] Goal not reached: tiles unchanged, `WEEK` / `TODAY` (screens: `midweek-glance.png` unchanged).
- [ ] Pending outlines and the track unchanged in both states (screens).
- [ ] The fenix 7X (MIP) capture shows the purple tiles distinct from the panel (`Sim.cmd screens -Project glance -Device fenix7x`).

**Widget (vívoactive 4)**

- [ ] Goal reached: the ring's first lap and its second lap are `Palette.MANUAL` (simulator, `vivoactive4`).
- [ ] Goal reached: the widget's total stays `SECOND_LAP` and its goal line unchanged (simulator).
- [ ] The glance app's `WeekView` ring stays `GOAL` / `SECOND_LAP` (screens: `goal-week.png` unchanged).

**Both**

- [ ] Compiles for every model in `tools/kit/models.json`; `Check-Repo.cmd -MonkeyC` passes; CI's Screens check approved.

### Approach

- `apps/glance/source/Palette.mc`: add `const GOAL_MET = MANUAL;`, commented as the glance's tiles and the
  widget's ring once the goal is met. Keeping a name rather than using `MANUAL` directly lets
  the two diverge later without hunting call sites. `GOAL_TODAY` stays: the glance's total uses it.
- `apps/glance/source/TallyGlance.mc` (tile loop, ~line 142): when `reached`, the colour is
  `Palette.GOAL_MET` for every filled tile; drop the `before` split there. Update the class
  comment ("Past the goal the tiles turn green" → purple).
- Widget ring: `WidgetView extends WeekView` and inherits `drawRing`. Add a small hook in
  `WeekView`, `function goalColours() as Array<Number>` returning `[GOAL, SECOND_LAP]`,
  used by `drawRing` for the first lap when reached and for the second lap; `WidgetView`
  overrides it to return `[GOAL_MET, GOAL_MET]`. Rejected: copying `drawRing` into `WidgetView`
  (duplicates the pending arc and lap logic); a flag on `WeekData` (data, not presentation).
- The burst/celebration (`Celebrate.mc`, `sparks`) stays green: the user kept the week view as is.
- Contrast: the panel is `GLANCE_THEME_PURPLE`, a dark purple fading to black. `0xAA66FF` is
  brighter; if the capture shows it washing into the panel, raise it with the user before
  choosing another shade (they chose the manual purple). On MIP, `0xAA66FF` rounds to `0xAA55FF`,
  which manual entries already show there.
- Colour is never the only signal (#040): "goal met" is also carried by the green total and the
  tiles reaching the right-hand end, so no extra mark is needed.
- No README change expected beyond any wording that says the glance turns green; check it.

### Rollback

Revert the PR: three files, no Storage or settings change, so existing installs are unaffected.

### Verification

- 2 Nov: `compile_check.py local` built the glance app (tests, screens, fr165, fr165m, fenix7x) and the widget (tests, vivoactive4s) in 68 s.
