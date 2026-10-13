# 040 — UI refresh

**Status:** agreed (12 Oct 2026)
**Roadmap:** ROADMAP.md #040 · **Area:** ui
**Branch:** `feat-ui-refresh`

## Goal

Make the glance app quicker to read and easier to act on, from the design rounds agreed on
12 Oct 2026: a brighter palette where colour is never the only signal, a glance whose total
leads (with a Ring style as a setting), a this-week list that says **what earned** each day's
points, clearer day and question screens, and a short celebration when the weekly goal is
reached. It serves VISION principle 4 (show the actionable number) and 5 (don't pretend to
know): every tentative figure stays marked, now by shape as well as colour.

## Not in scope

- The launcher icon. It stays as it is (agreed 12 Oct).
- The data field. Its screen is being cut down separately (#033).
- Scoring, the background rebuild, or what is stored about sessions. This is drawing, labels,
  one setting and one Storage flag.
- The week view's layout: the ring, the total and the day columns stay where they are. Only
  their colours, the today marker and the goal-reached moment change.
- Past weeks, manual entry editing, Settings other than the new row: unchanged apart from colours.
- Custom fonts or bitmaps. Everything is drawn with system fonts and primitives.
- Watches other than the Vivoactive 5 (#022), but all new layout is in proportions of the
  screen, as now, not fixed pixels.

## Acceptance criteria

### Colours (glance and app)

- [ ] One module holds every colour, used by the glance and the app (glance-safe, no rule code).
  Steps `0x38B6FF` (today's part `0xA6E0FF`), session `0xFF5A1F`, manual `0xE77BD0`, pending
  `0xFFD12E`, goal `0x19E3A0` (past the goal `0x9BF5D6`), track `0x1E252E`, dim `0x8D99A8`.
  No other file defines a colour.
- [ ] Pending (the gap between a low and a high, D-033) is drawn **outlined**, never filled,
  everywhere: glance tiles, day columns, the ring's pending arc (dashed or thin). The `?` stays.
- [ ] Today's day column is marked by a bar under its letter, not a box round the column.
- [ ] The item that counted for a day is marked `✓ COUNTS` in words, not by a dot alone.

### Glance

- [ ] **Bars** (the default, "Sharpened"): the total in a large bold font, `/600` small and dim
  beside it; at the right edge one of, in this order: `since 14:20` (stale, amber), `+100?`
  (pending, amber), `✓ +50` (past the goal, green), `today +50`, else `pts`. Below, one tile
  per 50 points up to the goal: earlier days in steps blue, today in the lighter blue, pending
  outlined, the rest a thin track. Past the goal every tile turns green. Simulator.
- [ ] **Ring**: a small ring at the left (earlier days, today lighter, pending as a thin dashed
  arc) with the tally mark inside; to its right the total and `/600`, and under them one of
  `since 14:20`, `+100? to check`, `Goal ✓ +50`, or `150 to go`. Simulator.
- [ ] Both styles draw only from the stored summary plus the live step count, as now: the glance
  still loads no rule code, and its peak memory stays ≤ 40 KB (`H_GLANCE_PEAK`, #016).
- [ ] The doubt never disappears: when the line is too wide, words shrink before `?` goes (D-033).
- [ ] **The watch's glance panel shows through, uncut** (added 13 Oct). The watch draws a
  rounded panel behind each glance that fades out to the right; ours stopped in a hard
  vertical line where our drawing area begins, because `onUpdate` cleared that area to black.
  Neither style paints a background, and the 50-point tiles are drawn one by one with real gaps
  rather than a solid bar with black gaps painted over it. On the VA5, beside a Garmin glance.
- [ ] **The panel is purple**: the app returns `GLANCE_THEME_PURPLE` from `getGlanceTheme()`
  (API 4.0), matching the launcher icon's ring. Connect IQ offers only eight preset themes, so
  the palette's exact colours can't be used here (chosen 13 Oct). On the VA5.

### Glance style setting

- [ ] A new property `glanceStyle` (0 = Bars, 1 = Ring), default **0**.
- [ ] Settings shows `Glance style` under `Weekly goal`, with the current style as its subtitle.
  Selecting it opens a two-choice picker (Bars, Ring); the glance uses the new style the next
  time it's drawn. Simulator, then on the VA5.
- [ ] An unknown value reads as Bars. Unit test.

### This-week list (the day menu)

- [ ] Drawn rows (a custom menu) instead of plain text items, today first, then back to
  Saturday, as now. "To check" stays on top, now an amber outlined row naming the session
  (`? 1 to check · Sun run`); Manual entries and Settings stay last.
- [ ] Each day's row: a small source icon (steps, session, manual) drawn from circles and lines,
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
- [ ] Today's row says `Today` instead of the day, and, when the next step tier would raise the
  day, adds `2,898 steps to 100` and a thin bar towards that tier. No hint when steps can't
  beat the day's best (a 200-point session already counts). Thresholds come from
  `PointsConfig`'s step tiers, never literals. Unit tests.
- [ ] Selecting a day still opens the day view.

### Day view

- [ ] The day's points lead in a large font. A range reads `100` with `–200?` in amber beside
  it, and a line under it: `100 counts now · 200 if checked`.
- [ ] Each item is a row with a colour bar for its source: title and points on the first line,
  the details on the second (`42 min · ~148 bpm`, `8,912 steps`). The counted one carries
  `✓ COUNTS`. Rebuilt heart rates keep their `~`.
- [ ] When a session on the day is waiting for an answer, an amber button at the bottom reads
  `Check the run` (the sport's name) and does what tapping does today.

### Check question

- [ ] The question is the headline: `Was your average` over `133+ bpm?` in a large font, with
  the day, sport and minutes above it in small capitals.
- [ ] A strip shows the line (`133 = 70%`) and the watch's estimate with its band
  (`watch ~132`, ±3), so the reason for asking is visible. Unknown heart rate: no strip, the
  current wording.
- [ ] `No` and `Yes` buttons on the screen, each with what it earns (`100 pts`, `200 pts`).
  Tapping one answers; the select button still opens the answer list. A wrong answer is still
  fixed with "Answer again" (#029).

### Goal reached

- [ ] The first time the app opens after this week's total reaches the goal, the week view
  plays the **Tally burst** once: the ring sweeps from the last total seen to the new one,
  sparks fly off the top, the tally mark snaps in above the total, and the total and
  `✓ Goal reached` turn green. About 1.5 s, then the resting screen.
- [ ] It plays once per week: a Storage flag holds the week start it last played for. A second
  open, a past week, or the glance never plays it. Unit test on the flag.
- [ ] Past the goal the resting screen keeps the second lap and labels it
  `+50 on the second lap`.
- [ ] A short double vibration with it, if the watch's own vibration setting allows.

## Approach

- **`Palette.mc`** (`(:glance)`, in `apps/glance/source/`): the colour constants above. Every
  view drops its own `COLOR_*` and uses it. The field keeps its colours (#033 owns that screen).
- **`TallyGlance.mc`**: `onUpdate` reads `glanceStyle` and calls `drawBars` or `drawRing`; the
  text-fitting cascade stays shared. The ring is `drawArc` with the pen width set, plus four
  lines and a slash for the tally mark. Both live in the glance, so measure the peak memory.
  No `dc.clear()` and no black fills: the watch's panel is the background.
- **`TallyApp.mc`**: `getGlanceTheme()` returns `GLANCE_THEME_PURPLE`, next to `getGlanceView`. It
  ships in the glance commit.
- **`Settings.mc`**: add `glanceStyle` to the settings list with its own sublabel, opening the
  existing `ChoiceMenu` (`Menus.mc`) rather than a number picker.
  `properties.xml` gains the property.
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
  commit, as in #038, with the old glance tagged `glance-blocks-v1`); the setting; day list;
  day view; question; goal reached.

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

- No scoring or session data changes, so nothing can be mis-scored. The new Storage key and
  property are additive; an old install reads them as unset (Bars, never celebrated).
- Glance memory: two drawing styles and the palette. Budget ≤ 40 KB peak, checked on the next
  log pull (`HEALTH` line).
- A custom menu is more code than `Menu2` and must scroll smoothly with the watch's buttons and
  swipes; check both on the VA5.
- Rollback: revert commits in reverse order. The glance trial commit reverts alone.

## Verification

<!-- Filled in as the work happens. -->
