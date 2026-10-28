# 047 — UI refresh corrections

**Status:** shipped (merged 14 Oct 2026, #47; closed 28 Oct with the rounded tiles and blocks and the old colours still to check on the watch)
**Roadmap:** ROADMAP.md #047 · **Area:** ui
**Branch:** `fix-ui-refresh-corrections`

## Goal

Correct #040 after a day of wear (14 Oct 2026). The glance and the week view showed `✓ +200`
and `✓ +200 on the second lap` on a day that earned 100, which read as today's points. The
number was right but misleading: it was the week's total minus the goal (850 − 650 in the
user's week). Most of #040 stays. The glance goes back to its original line. The colours go
back to the pre-#040 set, except the purple glance panel. The blocks become rounded, and the
day view and this-week list lose their extra wording. Agreed from the comparison page
"PointTally Tweaks" on 14 Oct. It serves VISION principle 4 (show the actionable number): no
figure on the screen may read as something it isn't.

## Not in scope

- Scoring, the background rebuild, Storage or what is journaled. Drawing and wording only.
- The week view's layout, the Tally burst, the check question's layout and the day view's
  layout: unchanged apart from colours and the items below.
- The launcher icon, and the purple glance panel (`GLANCE_THEME_PURPLE`), which stays.
- The Ring glance style (still the idea row #049).
- The data field (#033).

## Acceptance criteria

### The "+200"

- [x] Nowhere in the app or the glance shows the points past the goal as a bare `+N`. The
  ring's second lap still shows them, as before #040. Simulator, `goal` state.
- [x] Week view, once the goal is reached: the total in the second-lap green, and under it a
  tick and `Goal reached (650)` (the weekly goal in brackets), then the doubt in amber as now
  (`+100?`). When the line is too wide, ` (650)` goes before the doubt does (D-033).
  Below the goal: `of 650 pts`, as now. Simulator.

### Glance

- [x] The original line returns, flowing left to right: the total, the goal, the doubt in amber
  (`+100?`, `+100+?`, `+?`), then ` points` in grey, or ` since 14:20` in amber when the
  rebuild has stalled. No status at the right edge: no `today +50`, no `pts`, no tick. Once the
  goal is reached the total turns green; nothing else is added. Simulator.
- [x] The total stays larger than the goal but smaller than #040's: `FONT_SMALL` instead of
  `FONT_NUMBER_MILD` (`FONT_MEDIUM`, tried first, left no room for anything after the goal).
  The goal stays small and grey (`/650`, `FONT_XTINY`), 2 px after the total.
- [x] When the line is too wide, words shrink before the doubt goes: first ` points` goes (or
  ` since 14:20` becomes ` 14:20`), then the doubt and the time drop to the goal's small font,
  then only `?` is left, then the time becomes `!` (as before #040). The `?` never goes (D-033).
  The line may run to 78% of the glance's width, the visible edge measured on CI's captures.
  In practice the doubt shows as a bare `?` (`400/600 ?`) and `points` is dropped mid-week:
  the total and the goal leave about 80 px. Kept that way by choice (14 Oct), rather than
  hiding the goal or making the total the goal's size.
- [x] Tiles, one per 50 points as now, with real gaps so the panel shows through: **22 px
  high** (was 14) with **rounded corners**. Earlier days dark blue, today light blue; once the
  goal is reached, green and light green (as before #040, not all one green). Pending tiles stay
  **hollow outlines** in amber. The rest a thin rounded track.
- [x] Still no background painted, still no rule code; glance peak memory stays ≤ 40 KB (#016),
  checked by CI's capture build.

### Week view

- [x] Day blocks have rounded corners; pending blocks stay outlined in amber; today keeps the
  bar under its letter. Simulator.

### Colours

- [x] `Palette.mc` stays the one place colours are defined, with the pre-#040 values:

  | Use | #040 | Now |
  |---|---|---|
  | Steps (columns, list icon) | `0x38B6FF` | `0x3399FF` |
  | Earlier days (glance tiles), the ring | `0x38B6FF` | `0x0077CC` |
  | Today (glance tile, the list's step hint) | `0xA6E0FF` | `0x55BBFF` |
  | Session | `0xFF5A1F` | `0xFF8800` |
  | Manual | `0xE77BD0` | `0xAA66FF` |
  | Pending and warnings (outlines, `?`, stale, buttons) | `0xFFD12E` | `0xFFAA00` |
  | Goal (ring, glance tiles before today) | `0x19E3A0` | `0x00AA44` |
  | Goal, today's part (glance tile, glance total) | `0x19E3A0` | `0x55DD88` |
  | Second lap (ring, week total and line once reached) | `0x9BF5D6` | `0x88EEAA` |
  | Track | `0x1E252E` | `0x2A2A2A` |
  | Grey text | `0x8D99A8` | `0x999999` |

  Before #040 the week view used `0x222222` for its ring track and `0x888888` for grey; those
  differences were too small to see, so one track and one grey are used everywhere.
  The pending outline is the old amber (`0xFFAA00`), not the old dark fill (`0x8A6400`), which
  is too dim as a 2 px outline (chosen 14 Oct).

### Day view

- [x] `✓ COUNTS` is gone, with no dot or other mark in its place. Every row is the same height
  again. Everything else as built. Simulator.

### This-week list

- [x] Each day's title names the kind of activity, in the same font as now: `Steps`, the sport
  (`Run`, `Ride`, `Walk`, …) for a session, the label (`Gym`) for a manual entry. The line under
  it is unchanged (`Sat 10 · 10k+ steps`, `Sun 11 · 30min+, 70% HR`). Unit test.
- [x] The `This week` title at the top in the small grey font (`FONT_XTINY`), like the week
  view's title. Simulator.

## Approach

- **`Palette.mc`**: the values above. `STEPS_TODAY` is renamed `TODAY`, `GOAL_PAST`
  `SECOND_LAP`, and `WEEK` and `GOAL_TODAY` come back, so each use names what it draws.
- **`TallyGlance.mc`**: the pre-#040 `onUpdate` text logic (tag `glance-blocks-v1`), with the
  total in `FONT_SMALL` and the goal in `FONT_XTINY`, and without `dc.clear()`. #040's
  per-tile loop stays, drawing `fillRoundedRectangle` / `drawRoundedRectangle`. `status()`,
  `statusWidth()` and the glance's own tick go, which also saves glance code.
- **`WeekView.mc`**: the reached line becomes `Goal reached (650)` after `Marks.tick`; the
  `on the second lap` / `on lap 2` wording goes. Blocks drawn rounded (radius 3).
- **`DayView.mc`**: the `counts` row height and the `COUNTS` line go.
- **`WeekData.mc`**: `achievementText` returns the kind (`Steps`, `sportName`, the manual
  label); `sessionTitle` goes if nothing else uses it. **`DayList.mc`**: the title font.
- **`QuestionView.mc`, `Celebrate`**: colour names only.
- `tools/screens/approved/`: all 13 screens change and are re-approved through CI
  (`Approve-Screens.cmd`), with the README's hero strip.
- One PR with the spec, as agreed 14 Oct.

Rejected: removing the tick from the week view as well (the user wants `✓ Goal reached`); the
old dark-amber pending (too dim as an outline); keeping #040's large total (the user wants it a
size smaller).

## Risks and rollback

- No scoring or stored data changes, so nothing can be mis-scored.
- Glance memory: the glance loses its status and tick code, so it should drop a little from
  #040's 36.9 KB (capture build); CI's budget check confirms.
- Rollback: revert the PR; #040's screens come back unchanged.

## Verification

### Simulator and unit tests (14 Oct 2026)

**The "+200", from the watch.** The 14 Oct log pull: weekly goal 650 (`WEEK` lines), 300 for
Sunday's 60-minute session, 300 for Tuesday's 70-minute run, and Wednesday's manual gym entry
(100) beating its 5,004 steps. The `+200` was 850 − 650, not a scoring error.

**The glance line, measured on CI's captures.** The VA5's glance area is 260 × 141 at x = 120
(`simulator.json`); at the text's height the screen's edge leaves about 202 px. `FONT_MEDIUM`
made `400` 70 px and `/600` 52 px, so `+100?` fitted in neither font; `FONT_SMALL` makes the
total 62 px. On the VA5 `FONT_XTINY` is almost as wide as `FONT_GLANCE`, so dropping to it
saves little. The stale time fits (`500/600 15:00`); the doubt shows as `?` and `points` goes
mid-week.

**Screens.** All 13 approved from CI's run 38624085699 after the user saw the contact sheet.
Glance peak 36.6 KB of 40 (36.9 before), app peak 80.6 KB.

**Unit tests.** 99 passed in the glance app (CI). `dayList_titleIsTheAchievement` became
`dayList_titleIsTheKindOfActivity`.

### Still to check on the VA5

- The glance line on the watch, where a focused glance may have more room than the simulator's.
- The rounded tiles and blocks, and the old colours beside the purple panel.

### On the VA5 (18 Oct 2026)

- The glance line fits on the watch (user report).
- The purple panel is right beside Garmin's glances (user report, also #040).
