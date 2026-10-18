# 029 — Manual sessions and HR confirmation

**Status:** shipped (merged 2026-10-02, #13; tried on the VA5, log-pull checks carry over to the next pull)
**Roadmap:** ROADMAP.md #029 · **Area:** capture
**Branch:** `feat-manual-sessions`

## Goal

Glance app v1 (#016) is honest about what it doesn't know: a rebuilt session near a tier line
shows as `100-200?`, the week counts the low figure, and a session with no heart rate is `+?`.
But nothing on the watch can settle one, so the doubt stays until the week freezes. This item
gives the user two ways to supply what the watch can't see:

1. **Confirm a session's heart rate** (D-033): a yes/no question, "was its average 128 or
   more?", asked only when the answer changes the day's points, and answered from the activity's
   own average in the watch's history.
2. **Add a manual session** (D-034): a day, a points amount and a label, for points the watch
   can't detect (a gym check-in).

Both serve VISION's goal directly: the rebuilt week is close, and confirmation is what lets it be
exactly right, with no "close but wrong" number shown as firm on the way.

## Not in scope

- **Entering an exact average.** The user only ever answers above or below a line (agreed
  1 Oct). Several lines are settled by several yes/no questions (below).
- **Re-scoring stored sessions when max HR changes.** v1 doesn't do it for rebuilt rows either:
  ROADMAP #036.
- Manual points other than 50, 100, 200 and 300 (agreed 1 Oct). The list is one constant, so it
  can be widened later.
- Any change to the glance (agreed 1 Oct: its UI gets improved later). Its amber `+100?` / `+?`
  already says something is waiting.
- Notifications, or prompting the user outside the app (#020). The app never interrupts.
- A day detail for past weeks. Last week's sessions are reachable through the "To check" list
  only, while the week can still change.
- Checking a manual amount against the rules (D-034: the user is responsible for honesty).
- Confirming a **firm** session.
- Any change to the field, or to `Classifier`'s scoring.
- Typed text. Labels come from a fixed list.

## Acceptance criteria

Unit tests run with `./Sim.cmd test -Project glance` (the shared ones in both apps' suites).
"Simulator" means `./Sim.cmd open -Project glance -Demo`. "On the watch" means the VA5, with
this build sideloaded over v1.

**Rules (unit tests)**

- [x] `Confirm.hrLines(session, maxHr, fromBpm, toBpm, schema)` (glance app, not shared, so the
      field doesn't pay for it) returns every bpm in the window where `classify` changes, with the
      points either side, found by asking `classify` and halving the window (no tier arithmetic).
      Covered: one line, no line, the D-024 rounding (the line is the first bpm whose *ceiling*
      percentage reaches the tier), and a speed floor that hides an HR line (no change in points
      means no line).
- [x] `Classifier.hrRangeIn(session, maxHr, fromBpm, toBpm, schema)` gives the fewest and most
      points in a bpm window from its two ends, and `hrRange` is rewritten on top of it with its
      tests unchanged. Both rely on **a higher average never scoring less**, which a shared test
      checks at every bpm from 30 to 230, for walks and fast runs at every length that crosses a
      tier.
- [x] A session is asked about **only when its answer can change its day**: when its high end
      is above the best low of everything else that day (steps, manual entries, the other
      sessions' lows). Covered: 0-100 on a day with 100 from steps is not asked; 100-200 on that
      day is; two 100-200 sessions on one day are both asked, and confirming one yes clears the
      other.
- [x] The question names the **lowest line whose upper points beat the rest of the day**.
- [x] **Yes** to `L` raises the session's window to start at `L`; **No** lowers it to end at
      `L − 1`. The row's low and high are re-scored over the new window through `Classifier`.
      When they meet, the row is `HR_CONFIRMED` and the tentative flag is cleared. When they
      don't, the next relevant line is asked. Covered: a one-line rebuilt session settles in one
      answer; an unknown session with two relevant lines takes "yes" then a second question; a
      "no" to the lowest line settles it at once.
- [x] Leaving after some answers keeps them: the row shows the narrowed range, and the next
      question picks up where the last one stopped.
- [x] **Clear** restores the row exactly as it was rebuilt (low, high, flags, source).
- [x] No answer, clear or manual change is accepted for a day in a frozen week (more than 5 days
      after it ended, `Week.FREEZE_SEC`) or older than last week.
- [x] Manual entries: add, edit (day, label, points) and delete, each keeping its id. Points are
      only 50, 100, 200 or 300. The day takes the best of steps, sessions and manual entries
      (D-034, already in `Week.day`), and the week reports how many of its points came from
      manual entries.
- [x] **Kill-safe:** a test drops the process after every Storage write of an answer and of a
      clear (`Store.killAfter`), then runs the next app open's `Confirm.reapply`. The stored row
      always ends up matching the stored answer, and a row mended after a background overwrite
      leaves a `heal` line. (A manual change is a single write, so it can't be half done.)
- [x] A rebuild never overwrites an answered session: a job for a start that already has a row is
      dropped (v1), and `Confirm.reapply` restores a row whose answer is stored but not applied.
- [x] Journal: `CONFIRM` and `MANUAL` lines in the formats below, as results (tier 1).

**Screens (simulator)**

- [ ] The demo (extended, see Approach) shows: a session settled in one question, an unknown
      session that takes two, an answered session, two manual entries on one day, and a last-week
      session to check (only while last week is open, Saturday to Tuesday).
- [x] The week view shows `2 to check` in amber and `incl. 100 manual` in purple when they apply,
      with nothing clipped by the round screen.
- [x] The day list starts with `To check (2)` when anything is waiting and has `Manual entries`
      before `Settings`.
- [ ] The question screen, the answer menu, the manual entry flow and the edit menu all fit the
      390 × 390 round screen with the longest sport name ("Mountaineering") and a three-digit bpm.
- [ ] After each answer or manual change, the day view, the week view and the glance all show the
      new figures (the glance after leaving the app).
- [ ] Every flow works by touch (tap, swipe) and by the two buttons (Start selects, Back goes back).

**On the watch**

- [x] A real tentative session is confirmed from the watch's own history (Activities → the
      activity → Avg HR). The day, the week and the glance change to match, and a pull has the
      `CONFIRM` line.
- [x] `spike_reconstruct.py` lists that session as confirmed, with its answered window beside the
      FIT file's average and the rebuilt one, and flags it if the FIT average is outside the window.
- [x] A manual gym entry (100) shows as the label everywhere it appears, purple in the week view,
      and in the week's `incl. … manual`. It's in the pull as a `MANUAL` line.
- [ ] Clearing an answer and deleting a manual entry put the day back as it was.
- [ ] An answer in last week, given before Wednesday 00:00, changes last week's stored tally (a new
      `WEEK` line). After Wednesday, last week's sessions and entries are no longer offered.
- [ ] App peak memory (health counters plus `System.getSystemStats` on the new screens) stays
      within the VA5's device-app limit with a clear margin. The glance and background figures are
      unchanged from v1 (neither loads the new code).

**Repo**

- [x] `./Check-Repo.cmd -MonkeyC` passes, and the field's tests are unchanged apart from the new
      shared tests.

## Approach

### Storage: two foreground-only keys, no change to the row layout

v1 left room for this item: a session row has `S_HR_SOURCE` (`HR_NONE` / `HR_REBUILT` /
`HR_CONFIRMED`), and `manual` exists, always empty. What v1 didn't foresee: **the background and
the foreground both read-modify-write the `sessions` key**. A rebuild wake that read the rows just
before an answer was written would write them back without it, and the answer would be lost with
no trace. So the user's input lives in keys that **only the foreground writes**, and the rows are
derived from it:

- **`answers`** (new): one per answered session,
  `[start, window low bpm, window high bpm, rebuilt low, rebuilt est, rebuilt high, rebuilt
  flags, rebuilt source, answered at]` (`Store.A_*`). Each answer narrows the window; the rebuilt fields are what **Clear**
  restores. The row's `S_AVG_X10` keeps the rebuilt average, so the day view can still show
  `~125 bpm` beside the answer.
- **`manual`** (v1's key, so far always empty): `[day start, points, label id, id]`. The fourth
  field, a creation epoch, is the id for edit and delete. `Week.day` reads only the first two, so
  it doesn't change.

Writes go in this order: the answer first, then the row, then `Week.update()` (which rewrites the
glance's summary and, until it freezes, last week). **`Confirm.reapply()`** runs on every app open,
after v1's wake: any answer whose row doesn't match it is applied again and journalled as `heal`.
That covers both a kill between the writes and a background wake that overwrote the row. Answers
and manual entries are pruned with the rows (`Store.KEEP_SEC`, 16 days).

Rejected: appending the answer to the row (keeps the race), and a lock key (Storage has no atomic
test-and-set, and a crashed holder would block the background).

### When to ask, and which line (D-033)

Every session row has a **window** of average HRs it could have had: the one its range came from,
narrowed by any answers.

| Row | Starting window | Lines in it, in practice |
|---|---|---|
| Rebuilt, firm samples | `avg ± rebuiltBand(minutes)` | One. Two HR lines are 10% of max HR apart (at least 15.6 bpm for anyone 18–64), more than the widest band (±5, 11 bpm) can span. |
| Sparse (`FLAG_SPARSE`) | 40 bpm up to `avg + band` | Its low end is the no-HR score, so the lines below the band matter too. Usually 2. |
| Unknown (`HR_NONE`) | 40 bpm up to max HR | Usually 2 or 3. |

For each session row in an **editable** week (this week, or last week until `Week.FREEZE_SEC`
after it ended):

1. **Rest of the day:** the best low of the day's steps, manual entries and *other* sessions
   (`Week.day` with this row left out). Call it `rest`.
2. **Ask** only if the row's high end is above `rest`. Otherwise the day is the same whatever the
   answer (D-033's "0 or 100 on a day with 100 from steps").
3. **The line:** `Confirm.hrLines` over the window. Ask about the **lowest line whose upper
   points beat `rest`**.
4. **Apply the answer:** yes to `L` makes the window `[L, high]`, no makes it `[low, L − 1]`. The
   row's low and high become `Classifier.hrRangeIn` over the new window. If they're equal, the row
   is settled. Otherwise go back to step 2 with the next line, straight away, in the same flow.

So a one-line session takes one answer, and an unknown session takes two or three at most, each
one a line read off the same number in the watch's history. All of this is in a new foreground
module, `Confirm.mc`, with no drawing. The only rule code it uses is `Classifier` (`classify`,
`hrRangeIn`) and `Week.day`. `Confirm.hrLines` lives in the glance app because the field compiles
`shared/` directly and would pay for it.

**Found in the simulator: walking every bpm trips the watchdog.** The first build asked `classify`
at each bpm of the window, about 150 times per unknown session, and the day list worked out every
session's question several times over: `Code Executed Too Long`. A higher average never earns
fewer points (every tier is a minimum, and speed doesn't depend on heart rate), so the lines are
now found by halving the window, about 8 questions per line, and a window's range is its two
ends. That's still asking `Classifier`, never tier arithmetic, and the shared test
`range_higherHeartRateNeverScoresLess` holds the table to the assumption.

### Scoring an answer

| Answer | Window | Why |
|---|---|---|
| Yes, `L` or more | `[L, high]` | The low end is the fewest points at `L` or above, so it is never over-scored. |
| No, under `L` | `[low, L − 1]` | For a firm-sample row the band supplies `low`, the same trust the week's low figure already places in it (agreed 1 Oct). |

The row keeps its start, duration, distance, sport and rebuilt average. `S_LOW` and `S_HIGH` come
from the window, and `S_EST` is the low end. Once they're equal: `S_HR_SOURCE = HR_CONFIRMED`,
`FLAG_TENTATIVE` is cleared (`FLAG_SPARSE` is kept as history), and `S_AT` is the answer's time.
Until then the row keeps its source, so an unknown row still shows its `+?`. Max HR comes from
`Rebuild.resolveMaxHr`. With no max HR there are no lines, so the screen says "Set your birth year
in Settings to score heart rate" instead of a question.

### Where the user finds it

The glance is unchanged. Inside the app:

- **Week view:** under `of 600 pts`, an amber `2 to check` (this week and last week's open
  sessions) and a purple `incl. 100 manual` when there are any. Tap or Start opens the day list as
  before.
- **Day list:** a first item `To check (2)` when anything is waiting. It opens a list of those
  sessions, newest first, across this week and an open last week (`Walk 45 min`, sublabel
  `Tue 29: 100-200?`), then the answered ones (`Sat 26: Checked 132+ bpm`). Then the days, then
  **`Manual entries`** (sublabel `100 counted this week`), then `Settings`.
- **Day view:** an amber `Tap to check` at the bottom when the day has a session to check. Tap or
  Start opens the day's actions (a `Menu2`): `Check Walk 45 min`, an answered session to change or
  clear, each manual entry to edit, and `Add entry` for this day.

**The question** is a custom view, not a `Menu2`, because it needs several lines of text. Laid out
for the 390 px circle, centred, system fonts, black background (the first layout ran past the
round edge in the simulator, so the lines are short):

```text
               Tue 29 Sep                      FONT_XTINY, dim
              Walk 45 min                      FONT_XTINY, white
     Average heart rate looked like            FONT_SMALL, white
               ~129 bpm                        FONT_MEDIUM, amber
         132 or more earns 200                 FONT_SMALL, white
        Check it in the watch's                FONT_XTINY, dim
           activity history:
          was it 132 or more?                  FONT_SMALL, white
             Tap to answer                     FONT_XTINY, amber
```

For an unknown session the third and fourth lines read "The watch kept no heart rate for it". A
follow-up question starts with "One more:". Tap or Start opens the **answer menu** (`Menu2`), each
answer with what it does to the day:

```text
 Yes, 128 or more       Tue becomes 200
 No, under 128          Tue stays 100
```

When an answer doesn't settle the session, its sublabel says so (`Then one more question`). After
the last answer the view pops back to where the user came from, and `WatchUi.showToast`
("Tue: 200") confirms it where the device has it.

**Text fits the circle** by measuring every line against the chord at its height, as the glance
already does, and dropping to `FONT_XTINY` if needed. The number fonts have no `?` glyph, so
`~125` and `128+?` use text fonts (v1 finding).

### Manual entries (D-034)

- **Add** (from `Manual entries` or a day's actions): **day** (a `Menu2`: today, the days of this
  week before it, then last week's while it's open, labelled `Today`, `Yesterday`, `Wed 1 Oct`; a
  day's actions skip this step) → **label** (a `Menu2`: `Gym`, `Class`, `Event`, `Other`) →
  **points** (a `Menu2` of `50`, `100`, `200`, `300`, with `100` selected first) → saved, back to
  where the user started.
- **Points** are the constant `Manual.POINTS = [50, 100, 200, 300]` (agreed 1 Oct). It can be
  widened later. A longer list would move to a `Picker` over `NumberRange`, as the settings do.
- **Edit:** selecting an entry opens a `Menu2`: `Day: Thu 2 Oct`, `Label: Gym`, `Points: 100`,
  `Delete`. Delete asks first, as a two-item menu (`Delete`, `Keep`) rather than
  `WatchUi.Confirmation`, so both views can be popped afterwards. Entries in a frozen week aren't
  listed.
- **Labels** are a constant array in `Manual.mc`, **append-only**, so a stored id never changes
  meaning. Generic words only (the brand rule).
- **Shown as manual everywhere in the app:** the day view titles the entry by its label with
  `Manual entry` under it; the day list says `Manual: Gym` when one counted (v1 says `Manual`);
  the week view's columns are already purple for a manual day; the week view adds
  `incl. 100 manual`; and past weeks already store their manual points (`P_MANUAL`). "Manual
  points" means the day lows that a manual entry earned, the same definition v1's `Week.record`
  uses. The glance doesn't show it yet (unchanged, agreed 1 Oct).
- Several entries on one day are allowed; only the best counts (D-034). At most 30 entries are
  stored (16 days of them); adding a 31st says "Too many entries".

### Undo

- **Change an answer:** an answered session in the day's actions or the `To check` list offers
  `Answer again` (the window goes back to the rebuilt one and the questions start over) and
  `Clear`. Its sublabel shows the current answer (`Checked: 128+ bpm`).
- **Clear an answer:** restores the row from the answer's rebuilt fields, deletes the answer, and
  journals `CONFIRM,…,clear`. The session is tentative again and asked about again if it still
  matters.
- **When an answered session is rebuilt again.** In v1 it never is: an activity counts as done
  once its row exists, so no job starts for it. This item makes that a rule rather than a side
  effect. `Rebuild.workOnJob` already drops a job whose row exists, and `Confirm.reapply` restores
  an answer over any row that lost it. Any future re-rebuild (#036's re-score) must keep the
  answer and re-score from its window.
- **Frozen weeks:** nothing in a frozen week can be changed or cleared, as v1 already ensures for
  its tally.

### Logging

Two new result lines (tier 1, so the journal evicts them last). Each is written at the moment of
the change and printed at once, since this is the foreground, where `println` reaches the file:

```text
CONFIRM,<now>,<start>,<kind>,<line>,<window_low>,<window_high>,<rebuilt_x10>,<old_low>,<old_high>,<low>,<high>,<max_hr>
MANUAL,<now>,<id>,<add|edit|delete>,<day_start>,<points>,<label_id>
```

`kind` is `yes`, `no`, `clear` or `heal`. `line` is -1 for `clear` and `heal`. `RECON` is
unchanged: it records what the rebuild found, and `CONFIRM` records what the user said, so the two
together tell a confirmed session from a rebuilt one.

`tools/spike_reconstruct.py` learns both lines: it marks confirmed sessions in its table, prints
the answered window beside the FIT average and the rebuilt one, flags a FIT average outside the
window (a misread, or a band that failed), and ignores manual entries. That's the part #032
builds on: every answer is a bound on the true average, which #032 can check the band against even
when no FIT file was pulled.

### Demo

`tools/glance_demo/GlanceDemo.mc` adds:

- the Tuesday walk as a one-question case (`~125 bpm` at the demo's max HR, one line inside the
  band);
- Wednesday's unknown session, unchanged, as the two-question case;
- an answered Monday session with its entry in `answers`, to show the answered state and Clear;
- Thursday's manual entry labelled `Gym`, plus `Class 50` on the same day, to show that only the
  best counts;
- a tentative session last Monday, so `To check` crosses weeks while last week is open.

The demo writes Storage directly, as before. The glance's summary table in the file is updated to
match.

### Files

- `shared/source/Classifier.mc`: `hrRangeIn` (with `hrRange` on top of it), and its tests in
  `shared/test/`.
- `apps/glance/source/Store.mc`: `KEY_ANSWERS`, the `A_*` and `M_*` layouts, `answers()`, and
  writes for both keys (pruned by `KEEP_SEC`).
- `apps/glance/source/Confirm.mc` (new): `hrLines`, `pending`, `question`, `answer`, `clear`,
  `reapply`.
- `apps/glance/source/Manual.mc` (new): `POINTS`, `LABELS`, `editableDays`, `add`, `edit`, `remove`.
- Views: `QuestionView.mc`, `CheckMenu.mc`, `ManualMenu.mc` (new); `DayView.mc` (actions, tap
  hint, manual labels), `WeekView.mc` (the `to check` and `manual` lines, the day list items),
  `WeekData.mc` (manual total, label text).
- `TallyApp.opened()` calls `Confirm.reapply()`.
- Tests: `apps/glance/test/ConfirmTest.mc`, `ManualTest.mc`.
- `tools/spike_reconstruct.py` and its tests, `tools/glance_demo/GlanceDemo.mc`.
- `CLAUDE.md` (the glance app's architecture) and `ROADMAP.md`.

### Order of work

1. Shared `hrRangeIn` and its tests.
2. Store keys, `Confirm` and `Manual` logic, and their tests (including the kill tests).
3. Journal lines and `spike_reconstruct.py`.
4. Screens and demo, checked in the simulator.
5. Sideload, confirm a real session, add a gym entry, pull, fill in Verification.

## Answered (1 Oct 2026)

1. **What the user answers.** Only above or below one average bpm, never an exact value. Several
   lines are settled by asking them one at a time, lowest relevant first.
2. **Manual points.** Only 50, 100, 200 and 300, picked from a list. It can be widened later.
3. **The glance.** Unchanged for now; its UI gets improved later.
4. **Labels.** Gym, Class, Event, Other (append-only).
5. **Last week's days.** No day detail: `To check` and `Manual entries` cover what can change.
6. **Scoring a "no".** Accepted: a "no" trusts the band on the low side, as the week's low figure
   already does.

## Risks and rollback

- **A wrong answer.** The user can misread. Every answer is visible on the day view
  (`128+ bpm, checked`), can be answered again or cleared until the week freezes, and is journalled
  with the rebuilt average beside it, so an answer that contradicts the FIT file stands out in
  `spike_reconstruct.py` and later #032.
- **A "no" outside the band.** If the true average is below the band's low end, a "no" can
  over-score. The band covered 100% of 252 resampled averages (D-033), and #032 keeps measuring it.
- **Max HR changes after an answer.** An answer is a window of bpm, which stays true whatever
  max HR is, so `Confirm.reapply` re-scores an answered row over its window with the new max HR at
  the next app open (journalled as `heal`). If the window no longer gives one score, the session
  becomes tentative again and is asked about. Rebuilt rows without an answer keep the points
  scored at the time, as in v1: ROADMAP #036.
- **Lost input.** Guarded by the foreground-only keys, the write order, `reapply` and the kill
  tests. The `heal` journal kind makes any repair visible.
- **Memory.** All new code is foreground only. The glance and background scopes load none of it
  (`Confirm`, `Manual` and the views carry no `:glance` or `:background` annotation), so their v1
  budgets don't move. In the field, `hrRangeIn` replaces `hrRange`'s loop with two calls, so it
  stays the same size. `hrLines` stays in the glance app for this reason.
- **Time.** Questions are worked out in the foreground, several times per screen. Each one is now
  a few dozen `classify` calls (see "When to ask"); the week view, the day list and the day view
  each work out the open sessions of two weeks.
- **Stored data.** New key `answers`, and a fourth field in `manual` entries, which are empty on
  every v1 install. v1's row layout is unchanged. Nothing is migrated.
- **Rollback:** sideload v1. It ignores `answers` and reads `manual` entries by their first two
  fields, so manual points still count. Answered rows keep their narrowed figures, and nothing
  breaks.

## Verification

### Build and simulator (1–2 Oct 2026)

**Unit tests.** `./Sim.cmd test -Project glance`: 70 passed (v1's 55, the shared
`range_withinAnAnsweredWindow` and `range_higherHeartRateNeverScoresLess`, and 13 for this item).
`py tools/test_spike_reconstruct.py`: 43 passed (4 new). New Monkey C tests:

- `confirm_linesComeFromProbingClassifier`: one line (132 for 200 in 125–133), none in 118–126,
  three for an unknown 45 minutes (113, 132, 151), and the speed floor hiding 113 on a fast run.
- `confirm_asksOnlyWhenTheDayChanges` (0–100 on a 100-step day isn't asked, 100–200 is),
  `confirm_oneYesSettlesBothSessionsOfADay`.
- `confirm_yesNoAndClear` (windows 132–133 and 125–131, the `CONFIRM` yes and clear lines, and
  Clear restoring every scoring field), `confirm_unknownTakesALineAtATime` (113 then 132; a no to
  113 settles at 0; Answer again starts from 113), `confirm_sparseWindowReachesBelowTheBand`.
- `confirm_closedWeeksAreNeverAsked` (a session 15 days ago isn't editable or pending, and a manual
  entry there is refused).
- `confirm_reapplyMendsAKilledAnswer` and `confirm_killedClearStaysConsistent` (a kill after every
  write, then `reapply`: the row always matches the stored answer),
  `confirm_reapplyUndoesABackgroundOverwrite` (one `heal`, then nothing to mend).
- `manual_addEditDelete` (the id survives an edit, only the best entry of a day counts, `MANUAL`
  add and delete lines), `manual_capsTheEntries`, `manual_weekSaysHowMuchIsManual`.

**Simulator, with the demo week.** Every new screen was captured: the week view (`2 to check`,
`100 manual`), the day list (`To check (2)` first), the to-check list, both questions (the
one-line Tuesday walk and the unknown Wednesday session), both answer menus (`Tue becomes 200` /
`Tue stays 100`; `Then one more question` / `Wed stays 50`), a day's actions, the answered session,
manual entries, the entry editor, the points list, and the day views for a tentative, an answered
and a manual day. App memory in the simulator: **66 of 764 KB**. Driven by taps from Tuesday's
day view: Check → the question → Yes → the toast `Tue: 200` → the day's actions rebuilt with
`Walk 45 min, Checked 132+ bpm`. Found and fixed on the way:

- **The watchdog.** Walking every bpm of an unknown session's window (about 150 `classify` calls,
  several times per screen) tripped `Code Executed Too Long` on the day list. The lines are now
  found by halving the window (see "When to ask").
- **The compiler crash.** A `", "` literal hit the SDK 9.2.0 string-hash bug with `"+?"`; reworded.
- **Text past the round edge.** The question's header and footer, and the to-check labels, were
  clipped; the question now uses short lines, and the menus put the day in the sublabel.
- An unknown session read `0-300?` in the to-check list; it now reads `0+?`, as everywhere else.
- `2 to check   incl. 100 manual` ran into the ring, so with both on the line the `incl.` goes
  (`2 to check  100 manual`), the total moves up and the day columns get shorter.
- `Confirm.answer` and `Confirm.clear` now refuse a frozen week's session themselves, not just by
  the screens not offering it (`confirm_closedWeeksAreNeverAsked`).

**Repo.** `./Check-Repo.cmd -MonkeyC` passes: the field 43, the glance app 70, the Python suites 29 + 43 + 19. One earlier run stopped part-way through the glance suite (its last line was a test's `PASS`, not the summary) and didn't recur in two reruns.

**Not checked in the simulator.** The Back button and swipes (posted clicks on the simulator's
buttons don't register), the glance after an answer, the longest sport name, and last week's
to-check entry (today is Friday, so last week has frozen; the unit tests cover the cut-off).
Everything under **On the watch** is next.

### On the watch (2 Oct 2026)

Sideloaded over v1 with `Deploy-Watch.cmd -Project glance`. The user tried the new screens on the
VA5 (checking a session, manual entries, undo, buttons and swipes) and reported that everything
works. Not yet done: a log pull to check the `CONFIRM` and `MANUAL` lines against the FIT files
with `spike_reconstruct.py`, a last-week answer before a Wednesday freeze, and the peak memory
from the health counters. Those carry over to the next pull.

### Log pull (11 Oct 2026)

- Two tentative sessions were answered from the watch's own history. A soccer game on 27 Sep
  (0–200) got "yes" to 116 bpm and scored 200; the FIT average was 121. A 2 h 25 min walk on
  4 Oct (0–300) got "no" to 116 bpm and scored 0; the FIT average was 114.1. Both `CONFIRM` lines
  are in the pull, and the report lists the walk as confirmed (window 110–115, rebuilt 112.9, FIT
  inside it). Both weeks' `WEEK` lines and the official tally agree (#008): the walk's 0 is
  official.
- Three manual gym entries (100 each: 29 Sep, 2 Oct, 6 Oct) are in the pull as `MANUAL` lines and
  in the weeks' manual totals (200, then 100).
- No answer was cleared and no entry deleted, so that check is still open. Both answers were given
  in the session's own week, so the last-week answer before the freeze is still open too.
- App peak memory: the health counters cover only the glance (31.8 KB) and the background
  (30.2 KB), both within v1's limits. The app's own peak needs `System.getSystemStats` on the
  screens, which #032's health screen can show.

### Log pull (18 Oct 2026)

- Two more manual entries (100 each: 11 Oct, added the next day, and 14 Oct) are in the pull as
  `MANUAL` lines and in the 10 Oct week's manual total (100, the 11 Oct entry being outdone by a
  300-point session that day).
- No new `CONFIRM` lines. The two standing answers still hold: none contradicted by the FIT
  average, and no answer had to be put back (`heal`).
- **App peak memory, closed:** #032's counters now record it, 79.6 KB at most, with no crash in
  `CIQ_LOG` since the spike's 1 Oct watchdog.
- Still open: clearing an answer or deleting an entry, and a last-week answer before the
  Wednesday freeze.
