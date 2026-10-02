# 037 — Glance UI: 50-point blocks and rule labels

**Status:** shipped (2 Oct 2026; worn on the VA5, glance trial kept)
**Roadmap:** ROADMAP.md #037 · **Area:** ui
**Branch:** `feat-glance-ui-blocks`

## Goal

Every points figure in the programme moves in steps of 50, so the UI should show it in steps of
50: the glance's bar and the week view's day columns become blocks of 50. Alongside that, three
readability fixes asked for after a day of wear (2 Oct): the glance's achieved progress stands
out from what's left, the day list says **which rule** earned each day rather than the raw
figure, and the day list puts today first.

## Not in scope

- The week view's ring. It stays continuous.
- `DayView` (a day's full details). It keeps showing the exact steps, duration and HR as now.
- Any change to scoring, stored data or the background. This is drawing and labels only.
- Past weeks' day list (there is none; #016).
- New colours or a theme. Existing colours are reused.

## Acceptance criteria

### Glance (before opening the app)

- [ ] The bar is cut into blocks of 50 points: a 2 px gap at every multiple of 50 up to the
  goal (12 blocks at the default 600). The gaps cut the achieved, pending and remaining parts
  alike. Simulator.
- [ ] Achieved points (earlier days, today) are drawn **thick** (about 14 px). The remaining
  track is **thin** (about 4 px), centred on the thick bar's height. Simulator.
- [ ] Pending points (D-033) stay amber and thick: they are points the user may already have,
  and amber already says they're not counted.
- [ ] Text and bar both sit higher than now (positions settled in the simulator, then checked
  on the VA5, where the glance's visible width differs from the simulator's).
- [ ] The unit reads `points`, not `pts`. The shrink order is unchanged: the unit is still the
  first thing dropped when the line doesn't fit, and the doubt never goes (D-033).
- [ ] Past the goal the bar is full and the blocks stay. A goal that isn't a multiple of 50
  ends in a shorter last block.
- [ ] The glance loads no rule code, as now (glance memory, #016).
- [ ] The glance change is **on trial** until the user approves it on the watch (agreed 2 Oct):
  it lands as its own commit, touching only `TallyGlance.mc`, so it reverts cleanly (see
  **Glance on trial** below).

### Week view (in the app)

- [ ] Each day column is built from blocks of 50, up to 6 (300). Only earned blocks are drawn
  (agreed 2 Oct); a day with 0 keeps today's thin baseline. Simulator.
- [ ] Pending blocks (the gap between a day's low and high) are amber blocks above the earned
  ones, with the `?` above them as now. Colour by what earned the day is unchanged.
- [ ] The "to check" / "incl. manual" line under the total is gone (agreed 2 Oct, after the
  first wear). Manual days show by colour, and tentative days by amber blocks and `?`. The
  day list still leads with "To check".
- [ ] The columns fill the space from under the "of 600 pts" line down to the day letters. They
  leave room for a `?` only when a full column needs one above it. Column width is unchanged.
  On the VA5.

### Day list ("This week" menu)

- [ ] Days are listed **newest first**: today, then yesterday, back to Saturday. "To check"
  stays on top; Manual entries and Settings stay last (agreed 2 Oct).
- [ ] Each day's subtitle names the **rule** that earned it, not the measured figure:

  | Earned by | Subtitle |
  |---|---|
  | Steps | `5k+ steps`, `10k+ steps` (from the step tiers in `PointsConfig`) |
  | HR session | `30min+, 60% HR` — the tier's minutes and HR % |
  | Speed session | `Speed` |
  | Manual entry | its label: `Gym`, `Class`, `Event`, `Other` |
  | Tentative session | the low end's rule plus `?`: `30min+, 60% HR?`; a low end of 0 reads `30min+, HR?` (agreed 2 Oct) |
  | Nothing | `No points`, as now |

- [ ] Selecting a day still opens `DayView` with the full details, unchanged.
- [ ] Rule labels are covered by unit tests (`dayList_*`), including a 300-point session that
  meets several tiers and a speed session.

## Approach

- **`TallyGlance.mc`.** Split the bar into thick (`BAR_THICK`) and thin (`BAR_THIN`) heights.
  Draw the thin track, then the pending, today and earlier-day parts thick, then cut the gaps by
  drawing background-coloured 2 px strips at `scale(50k, goal, width)` for every k. Cutting
  after drawing keeps `segment` simple and works for every part at once. All ends are square,
  the bar's outer ends too (agreed 2 Oct, after the first wear). Move `textY` and `barY` up; settle the numbers in
  the simulator.
- **`WeekView.drawColumns`.** Replace the continuous `columnHeight` with a block count
  (`points / 50`, capped at 6) and a block pitch of `full / 6`, each block `pitch - 2` px tall.
  Draw low blocks in the day's colour, then `high/50 - low/50` amber blocks above.
- **Rule labels.** A new pure function next to `countedText` (`ruleText`), used by `DayMenu`
  in place of `countedText`; `DayView` keeps `countedText`. For a session, the label must name a
  rule the session's **low end actually meets**:
  - speed when the low end came from a speed tier. Rows don't store the reason, so this is
    worked out: `Classifier.speedPoints` on the row's sport, distance and duration equals the
    low end, and no HR tier below explains it;
  - otherwise, among the HR tiers worth exactly the low end's points whose minutes the session
    meets, the one with the **lowest HR %**. That is always true of the session (the tier that
    scored it needs at least that HR %), and needs no heart rate in the view, so the label and
    the score can't disagree. A 95 min session at 82% reads `90min+, 60% HR`.
  Step labels come from the step tier thresholds (`thousands`-style `5k`), never literals.
- **`DayMenu.build`.** Loop `i` from `data.today` down to 0.

### Glance on trial

The user wants to wear the new glance before committing to it, with the current one (a single
line in three parts) one step away. Managed in this worktree:

1. Commits in this order: the spec, then the week view and day list, then the glance **last**,
   alone. The glance commit touches `TallyGlance.mc` only and its subject ends `[glance trial]`,
   so `git log --grep "glance trial"` finds it.
2. Before that commit, a local tag `glance-line-v1` marks the old glance (not pushed).
3. To revert: `git revert --no-edit` every trial commit, newest first, in the worktree. Then
   rebuild and deploy. Later glance tweaks are trial commits too.
   To compare: `git show glance-line-v1:apps/glance/source/TallyGlance.mc`.
4. The PR is squash-merged (one commit on `main`), so the decision is made **before** merge:
   keep the commit, or revert it on the branch. Once merged, the old glance is still recoverable
   from `glance-line-v1`, or from `main` before the merge.

Rejected: storing the scoring tier in the session row (a stored-data change for a label; the
rule above derives it). Labelling the high end of a range (the week counts the low end, so the
label follows it).

## Open questions

- **Speed vs HR tie.** `classify` keeps the HR reason on a tie. If a speed session's HR also
  meets a 100 tier, the label says the HR rule. Assumed fine: both are true.
- **Exact glance positions.** How far up the text and bar can move on the VA5 is a simulator
  and on-watch call; the spec only fixes the order (text above bar) and that both move up.

## Risks and rollback

- No stored data, settings or scoring change, so rollback is a revert. The glance alone
  reverts with its trial commit (above).
- Glance memory: only drawing arithmetic is added; check the `H_GLANCE_PEAK` counter on the
  next log pull.
- Small blocks in the short column layout may blur on the VA5's AMOLED; if so, drop the gap to
  1 px there.

## Verification

- Unit tests (`Sim.cmd test -Project glance`, 75 passed): `dayList_stepsNameTheirTier`,
  `dayList_hrSessionNamesItsTier`, `dayList_severalTiersNameTheLowestHr`,
  `dayList_speedSessionSaysSpeed`, `dayList_tentativeSessionsAreMarked`.
- `Check-Repo.cmd`: passed.
- Glance trial: commit `feat(glance): cut the glance bar into 50-point blocks [glance trial]`,
  old glance tagged `glance-line-v1`.
- On the VA5 (2 Oct): the user wore the first build and asked for two tweaks. The count line
  went, so the columns are taller, and the glance bar's ends became square. The second build
  was accepted, so the glance trial is kept. The simulator look was skipped in favour of the
  watch.
