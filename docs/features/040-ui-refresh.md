# 040 — UI refresh

**Status:** shipped (merged 13 Oct 2026, #40; closed 28 Oct with the Yes/No buttons and the day-list swipe still to check on the watch). Partly reversed by
[#047](047-ui-refresh-corrections.md) (14 Oct): the glance's line, the colours, `✓ COUNTS`, the
points past the goal and the day list's titles.
**Roadmap:** ROADMAP.md #040 · **Area:** ui
**Branch:** `feat-ui-refresh`

## Goal

Make the glance app quicker to read and easier to act on, from the design rounds agreed on
12 Oct 2026: a brighter palette where colour is never the only signal, a glance whose total
leads, a this-week list that says **what earned** each day's
points, clearer day and question screens, and a short celebration when the weekly goal is
reached. It serves VISION principle 4 (show the actionable number) and 5 (don't pretend to
know): every tentative figure stays marked, now by shape as well as colour.

## Not in scope

- The launcher icon. It stays as it is (agreed 12 Oct).
- The data field. Its screen is being cut down separately (#033).
- Scoring, the background rebuild, or what is stored about sessions. This is drawing, labels
  and one Storage flag.
- The week view's layout: the ring, the total and the day columns stay where they are. Only
  their colours, the today marker and the goal-reached moment change.
- Past weeks, manual entry editing, Settings: unchanged apart from colours.
- **A Ring glance style, and the Glance style setting to choose it** (dropped 13 Oct). Measured,
  Ring was the largest new cost in the glance, the app's tightest memory budget: about 1.4 KB of
  code, with the capture build's glance at 39.2 KB of the 40 KB #016 allows (35.0 KB before
  #040). Bars, the default, is the only style. Ring is a roadmap idea, for when there's room.
- Custom fonts or bitmaps. Everything is drawn with system fonts and primitives.
- Watches other than the Vivoactive 5 (#022), but all new layout is in proportions of the
  screen, as now, not fixed pixels.

## Acceptance criteria

### Colours (glance and app)

- [x] One module holds every colour, used by the glance and the app (glance-safe, no rule code).
  Steps `0x38B6FF` (today's part `0xA6E0FF`), session `0xFF5A1F`, manual `0xE77BD0`, pending
  `0xFFD12E`, goal `0x19E3A0` (past the goal `0x9BF5D6`), track `0x1E252E`, dim `0x8D99A8`.
  No other file defines a colour.
- [x] Pending (the gap between a low and a high, D-033) is drawn **outlined**, never filled,
  everywhere: glance tiles, day columns, the week ring's pending arc (thin). The `?` stays.
- [x] Today's day column is marked by a bar under its letter, not a box round the column.
- [x] The item that counted for a day is marked `✓ COUNTS` in words, not by a dot alone.

### Glance

- [x] **Bars** ("Sharpened"): the total in a large bold font, `/600` small and dim
  beside it; at the right edge one of, in this order: `since 14:20` (stale, amber), `+100?`
  (pending, amber), `✓ +50` (past the goal, green), `today +50`, else `pts`. Below, one tile
  per 50 points up to the goal: earlier days in steps blue, today in the lighter blue, pending
  outlined, the rest a thin track. Past the goal every tile turns green. Simulator.
- [x] It draws only from the stored summary plus the live step count, as now: the glance
  still loads no rule code, and its peak memory stays ≤ 40 KB (`H_GLANCE_PEAK`, #016).
- [x] The doubt never disappears: when the line is too wide, words shrink before `?` goes (D-033).
- [x] **The watch's glance panel shows through, uncut** (added 13 Oct). The watch draws a
  rounded panel behind each glance that fades out to the right; ours stopped in a hard
  vertical line where our drawing area begins, because `onUpdate` cleared that area to black.
  The glance paints no background, and the 50-point tiles are drawn one by one with real gaps
  rather than a solid bar with black gaps painted over it. On the VA5, beside a Garmin glance.
- [x] **The panel is purple**: the app returns `GLANCE_THEME_PURPLE` from `getGlanceTheme()`
  (API 4.0), matching the launcher icon's ring. Connect IQ offers only eight preset themes, so
  the palette's exact colours can't be used here (chosen 13 Oct). On the VA5.

### This-week list (the day menu)

- [x] Drawn rows (a custom menu) instead of plain text items, today first, then back to
  Saturday, as now. "To check" stays on top, now an amber outlined row naming the session
  (`? 1 to check · Sun run`); Manual entries and Settings stay last.
- [x] Each day's row: a small source icon (steps, session, manual) drawn from circles and lines,
  the **achievement** in large type, the day and the rule underneath, points at the right:

  | Earned by | Title | Under it |
  |---|---|---|
  | Steps | `11,240 steps` | `Sat 3 · 10k+ steps` |
  | HR session | `Run 42 min` | `Sun 4 · 30min+, 70% HR` |
  | Speed session | `Run 35 min` | `Mon 5 · Speed` |
  | Manual entry | its label, `Gym` | `Tue 6 · Manual entry` (not `ruleText`, which would repeat the label) |
  | Tentative session | `Run 42 min` | `Sun 4 · 30min+, 60% HR?` (amber points `100-200?`) |
  | Nothing | `3,410 steps` | `Thu 8 · No points` |

  For steps and sessions the rule text is #038's `ruleText`, unchanged; #038 chose the rule over the raw figure, and
  this keeps the rule and adds the figure back as the title (agreed 12 Oct).
- [x] Today's row says `Today` instead of the day, and, when the next step tier would raise the
  day, adds `2,898 steps to 100` and a thin bar towards that tier. No hint when steps can't
  beat the day's best (a 200-point session already counts). Thresholds come from
  `PointsConfig`'s step tiers, never literals. Unit tests.
- [ ] Selecting a day still opens the day view.

### Day view

- [x] The day's points lead in a large font. A range reads `100` with `–200?` in amber beside
  it, and a line under it: `100 counts now · 200 if checked` (`day-view-trim` took that line
  out: the amber range says it).
- [x] Each item is a row with a colour bar for its source: title and points on the first line,
  the details on the second (`42 min · ~148 bpm`, `8,912 steps`). The counted one carries
  `✓ COUNTS`. Rebuilt heart rates keep their `~`.
- [x] When a session on the day is waiting for an answer, an amber button at the bottom reads
  `Check the run` (the sport's name) and does what tapping does today.

### Check question

- [x] The question is the headline: `Was your average` over `133+ bpm?` in a large font, with
  the day, sport and minutes above it in small capitals.
- [x] A strip shows the line (`133 = 70%`) and the watch's estimate with its band
  (`watch ~132`, ±3), so the reason for asking is visible. Unknown heart rate: no strip, the
  current wording.
- [ ] `No` and `Yes` buttons on the screen, each with what it earns (`100 pts`, `200 pts`).
  Tapping one answers; the select button still opens the answer list. A wrong answer is still
  fixed with "Answer again" (#029).

### Goal reached

- [x] The first time the app opens after this week's total reaches the goal, the week view
  plays the **Tally burst** once: the ring sweeps from the last total seen to the new one,
  sparks fly off the top, the tally mark snaps in above the total, and the total and
  `✓ Goal reached` turn green. About 1.5 s, then the resting screen.
- [x] It plays once per week: a Storage flag holds the week start it last played for. A second
  open, a past week, or the glance never plays it. Unit test on the flag.
- [x] Past the goal the resting screen keeps the second lap and labels it
  `+50 on the second lap`.
- [x] A short double vibration with it, if the watch's own vibration setting allows.

## Approach

- **`Palette.mc`** (`(:glance)`, in `apps/glance/source/`): the colour constants above. Every
  view drops its own `COLOR_*` and uses it. The field keeps its colours (#033 owns that screen).
- **`TallyGlance.mc`**: Bars only, with its own two-line tick, so the glance loads no drawing
  helpers beyond the palette. No `dc.clear()` and no black fills: the watch's panel is the
  background.
- **`Marks.mc`** (app only): the tick, the tally mark and the week ring's arcs, drawn from lines
  and arcs, for the day view, the week view and the burst.
- **`TallyApp.mc`**: `getGlanceTheme()` returns `GLANCE_THEME_PURPLE`, next to `getGlanceView`. It
  ships in the glance commit.
- **`DayMenu`** becomes a `WatchUi.CustomMenu` (API 3.0+; the app needs 3.3.0) with a
  `CustomMenuItem` per row that draws itself. Titles come from a new pure `achievementText`
  next to `ruleText` in `WeekData.mc`, which reuses `sportName`, `thousands` and `Manual.label`.
  The next-tier hint is a pure `nextStepTier(steps, dayLow, schema)` returning the steps still
  needed and the points, or null.
- **`DayView.mc`**: the same `items()` data, drawn as rows; the button is a filled rounded
  rectangle, and tapping it (or anywhere, as now) opens the day's actions.
- **`QuestionView.mc`**: new drawing; `onTap` checks which half of the button row was tapped and
  answers through the same path `AnswerMenu` uses, so `Confirm` and the journal see one route.
- **`WeekView.mc`**: a `Timer` at about 20 frames a second drives the burst for ~1.5 s, then
  stops. The flag is a new key in `Store.mc` (`KEY_CELEBRATED`, the week start), written only
  by the foreground, like `answers`.
- **Order of commits**, so each reverts cleanly: spec; palette; glance (as a `[glance trial]`
  commit, as in #038, with the old glance tagged `glance-blocks-v1`); day list; day view;
  question; goal reached. (The Ring style and its setting were built, measured and taken out
  again in the same PR.)

Rejected: a seven-day mini chart in the glance (needs 14 more stored numbers, and repeats the
week view); bars in the day list (repeats the week view's columns, the user's objection);
moving the answer menu entirely onto the screen (the menu stays for button users); a custom
font for the large numbers (costs glance memory).

## Open questions

- **The measured HR % in the list.** The mock-up showed `78% max HR` under a session; the spec
  uses #038's rule label there instead and leaves the measured figures to the day view, so the
  label and the score can't disagree. Assumed fine unless the user wants both.
- **Vibration.** Assumed wanted, short and once per week; drop it if it annoys on the wrist.
- **Tap targets on the question.** Two buttons in the lower third of a round screen; if they
  prove easy to hit by mistake on the VA5, fall back to tap-to-open-menu, as now.

## Risks and rollback

- No scoring or session data changes, so nothing can be mis-scored. The new Storage keys are
  additive; an old install reads them as unset (never celebrated).
- Glance memory: the palette and the new Bars drawing. Budget ≤ 40 KB peak, checked on the next
  log pull (`HEALTH` line).
- A custom menu is more code than `Menu2` and must scroll smoothly with the watch's buttons and
  swipes; check both on the VA5.
- Rollback: revert commits in reverse order. The glance trial commit reverts alone.

## Verification

### Simulator and unit tests (13 Oct 2026)

**Why the panel was cut off.** The VA5's device file (`simulator.json`, `glance`) puts the glance's
drawing area at x = 120, 260 × 141, while the themed panel behind it is 390 px wide. The old
`onUpdate` cleared its area to black, so the panel stopped in a hard line at x = 120 (the user's
photo, 13 Oct). The simulator draws the panel too, and CI's captures show it uncut and purple.

**Glance memory, and the Ring style cut.** Measured in CI's capture build (an upper bound: it
carries the tour's tables, about 2.5 KB more than the shipped glance in #041):

| Build | Glance peak | Glance code |
|---|---|---|
| Before #040 (`glance-blocks-v1`) | 35.0 KB | 2,016 B |
| Bars and Ring, with the setting | 39.2 KB of 40 | 3,972 B (`TallyGlance` 3,314, `Marks` 658) |
| Bars only (shipped) | **36.9 KB** of 40 | 2,274 B |

Code sizes are from the compiler's debug output (`pcToLineNum`), per function. Ring was the
largest new cost (drawing 645 B, tally mark 195, dashed arc 175, shared arc 147, the setting and
its wording about 250), so it was cut with the user's agreement (#045). The glance draws its own
tick, so the drawing helpers (`Marks`) stay in the app. The app's screens cost the glance
nothing: the app peaked at 81.2 KB of its 768 KB.

**Screens.** All 13 approved from CI's run for `7552ed6`; the README's hero strip is rebuilt from
them. Found and fixed through the captures: the glance's status ran past the visible edge (the
simulator shows the glance at the top of the round screen, where about 78% of its width is
visible, not the 85% assumed before); `TEXT_JUSTIFY_VCENTER` alone justifies *right*, which put
the day list's titles off the left edge; the VA5's `FONT_SMALL` is too large for the day and
question rows; and `✓ COUNTS` needed a line of its own beside a range. With a range pending, the
second-lap line shortens to `+250 on lap 2` so the doubt keeps its room (D-033). In the day list
the lowest row clips at the round edge until it's scrolled to the middle, as in the watch's own
menus.

**Unit tests.** 99 passed in the glance app (CI). New: `dayList_titleIsTheAchievement`,
`dayList_nextStepTierOnlyWhenItRaisesTheDay`, `celebrate_playsOncePerWeek`,
`celebrate_notBelowTheGoalNorForPastWeeks`.

### Still to check on the VA5

- The panel uncut and purple beside a Garmin glance, and the glance's peak on the next log pull
  (`HEALTH`, expected about 34.5 KB).
- The custom day list scrolling with the buttons and with swipes; selecting a day.
- The question's No and Yes buttons: easy to hit, and not hit by mistake.
- The Tally burst: once, on the first open after the goal, with the double buzz; not again.

### On the VA5 (18 Oct 2026)

- The panel is purple and uncut beside Garmin's glances (user report).
- The glance's peak in the watch's `HEALTH` line is 32.6 KB, under the 34.5 KB expected.
- The Tally burst played once after the goal, with the double buzz (user report).
- Still open: the No and Yes buttons, which wait for a session that needs an answer.
- Still open: the day list. The VA5 has no up or down buttons (only the action and back
  buttons), so on this watch it scrolls by swipe only, through `CustomMenu`. The button check
  belongs to button-only watches (#042, #022). Swiping and selecting a day aren't reported yet.
