> **Frozen — historical.** Superseded by [ROADMAP-HISTORY.md](ROADMAP-HISTORY.md) (then the roadmap board) and `docs/features/`.
> Kept because it holds the build notes for roadmap items 001–004, which predate the spec
> process. Do not add new items here.

# Next features (proposed before the 1-week wear test)

Status: **#3, #2 and #1 built 2026-09-11; #1 verified on the watch.** Captured 2026-09-11, after the capture path was
verified on the Vivoactive 5 (see CLAUDE.md → "On-watch testing"). Features 1 and 2 add UI,
which goes slightly past the brief's "UI-light" Milestone 1. The user accepted both.

**Recommended order: 3 → 2 → 1.** #3 needs no watch changes and protects the wear test itself.

---

## 1. Settings on the watch itself

**Status: built 2026-09-11.** `PointTallyApp.getSettingsView()` returns a menu
(`source/SettingsMenu.mc`), opened from **Connect IQ Settings** in the activity's settings menu:
Weekly goal (0–2100 in steps of 50; 300 a day for 7 days), Birth year (Garmin profile, or 1920 to this year), Birth
month, Birth day (Not set, or 1–12 / 1–31) and Max HR override (Off, or 100–240). Each item
shows its current value; the max HR item shows the value in use (`Off (190 from age)`). Birth
year opens at the Garmin profile's year when unset. Confirming a value saves the property and
calls `PointTallyApp.onSettingsChanged()`, the same path as a phone change. The picker list
maths is in the pure `NumberRange` (`test/SettingsTest.mc`). Values set elsewhere that aren't on
a step (a goal of 625) open at the nearest one. `currentMaxHr` moved to `MaxHr.current` so the
menu and the field share it. `minApiLevel` is now 3.2.0, which on-device data-field settings
need. `resources/settings/*.xml` are unchanged.

**Verified 2026-09-11** in the simulator (Simulation → Trigger App Settings) and on the
Vivoactive 5, sideloaded: the goal is changed on the watch and the field shows the new
`x/goal`. The settings belong to the app, not the activity profile, so a change made from one
activity (Run) also shows in the others (Walk). The sideload `.SET` workaround is no longer
needed.

**Why.** The app is sideloaded, so its settings never appear in the Garmin Connect phone app.
Today they're set by editing in the simulator and copying `PointTally.SET` onto the watch over
MTP. The weekly goal is dynamic in the programme and changes often, so the user needs to edit it
without a PC.

**Sketch.**
- Data fields support on-device settings: `AppBase.getSettingsView()` returns
  `[Menu2, Menu2InputDelegate]`, opened from the activity's data-screen settings on the watch.
  The SDK sample does exactly this:
  `%APPDATA%\Garmin\ConnectIQ\Sdks\connectiq-sdk-win-9.2.0-*\samples\SimpleDataField\source\SimpleDataFieldSettingsMenu.mc`
  (plus `SimpleDataFieldSettingsView.mc` and `SimpleDataFieldApp.mc`).
- Menu items: **Weekly goal** (most important), then Birth date (year / month / day) and Max HR
  override. Number entry via a `WatchUi.Picker` with a numeric factory, or +/- steps of 50 for
  the goal.
- On confirm: `Properties.setValue(...)`, then `PointTallyField.refreshTotal()`. This already
  runs from `PointTallyApp.onSettingsChanged`, so reuse that path.
- Keep `resources/settings/*.xml` as they are, so store installs still get phone settings later.

**Check first.** That `getSettingsView` is available for data fields at our `minApiLevel`
(3.1.0), and the data-field memory budget on the VA5 (Menu2 plus Picker cost memory).

**Done when.** The goal can be changed on the watch, the field shows the new `x/goal`
immediately, and the value survives a watch restart. The sideload `.SET` workaround is no
longer needed.

---

## 2. Live "+points" preview during a workout

**Status: built 2026-09-11.** The field is now a custom `WatchUi.DataField`, drawn by
`source/FieldDisplay.mc`. During an activity it shows:
- the week total **including** the live session's gain (`450/700`), then `+100 this session`
  (or `+0 (today: 200)` when today's best already beats it);
- average HR and its % of max;
- a 40–100% HR scale with ticks at the tier thresholds (60 / 70 / 80) and a marker at the
  current average;
- the time to the next tier at the current HR (`200 pts in 24:42`).

The full-screen layout adds a week-progress ring. Smaller layouts stack rows, shrink fonts and
drop the least important rows. Scoring stays in `Classifier.preview`: the gain comes from
`weeklyGain` (`max(0, live − today's best)`), the ticks from `hrThresholds`, and the next tier
from `nextTimeTier`. Tests are in `test/PreviewTest.mc`. `Sim.cmd open -Demo` shows it with a fake
session. A "+x bpm to x%" hint was tried first and replaced by the scale.

**Still to check:** the "Done when" below (a FIT replay through the tier boundaries, and the
saved `SESSION` equal to the last preview), and the 2/3/4-field layouts, which have only been
seen in code.

**Why.** The field only shows the weekly total, which changes only after the activity is saved.
A live preview shows the moment a session crosses a tier (for example 30 min at 60–69% → 100).
That's useful in the simulator and on the wrist ("5 more minutes for 200").

**Sketch.**
- In `PointTallyField.compute()`, build a `SessionSummary` from the cached values and call the
  existing pure `Classifier.classify(...)` with the same max HR and schema that
  `commitSession()` uses. There's no new scoring logic, and it must stay in `Classifier`.
- Display, for example, `450/700 +100`.
- **Nuance: only the best session per day counts** (`Schema.bestSessionPerDay`). If today
  already has a 200-point session, a live 100 adds **0** to the week. Decide whether to show
  the session's tier or the real weekly gain. Probably show the gain, computed as
  `max(0, live − best already logged today)`. That needs a small pure helper, with a test.
- `SimpleDataField` text space is limited. If `450/700 +100` doesn't fit in small field
  layouts, consider a custom `WatchUi.DataField` with `onLayout` / `onUpdate`, or a shorter
  form like `450+100`.
- Cost: `classify` is cheap, but it runs every second. Cache the max HR once per activity, not
  per `compute()`, since `currentMaxHr` reads Properties and UserProfile.

**Tests.** A pure helper for "weekly gain given today's best", covering: no session yet today,
lower than today's best, and higher than today's best.

**Done when.** A replayed FIT file in the simulator shows the preview jump at the tier
boundaries (15 min at 70%+, 30 min at 60%+, and so on), and the saved `SESSION` points equal the
last preview's tier.

---

## 3. Missed-workout check (PC tool)

**Status: built 2026-09-11.** Plug the watch in and double-click `Check-Watch.cmd` in the repo
root. `tools/pull_watch.ps1` copies the logs and the last 28 days of FIT files into
`watch_data/` (gitignored, read-only on the watch). `tools/check_sessions.py` prints the weekly
report and saves it to `watch_data/report.txt`. Tests: `py tools/test_check_sessions.py`.

**Why.** The brief's main correctness risk: if the field isn't on an activity profile's data
screens, or a session is dropped (as happened once on 2026-09-11), those points silently go
missing. The wear test is only valid if every watch activity has a matching `SESSION`.

**Sketch.** Extend `tools/` (stdlib Python, like `tools/fit_session.py`):
- Input: a folder of FIT files plus `POINTTALLY.TXT`. Optionally, a companion
  `tools/pull_watch.ps1` that copies them off the watch over MTP (`Shell.Application`; see
  CLAUDE.md "On-watch testing" for the MTP quirks: no overwrite, read back and verify).
- Match each FIT session to a `SESSION` line by start epoch (±2 s).
- Report:
  - **Missing**: FIT activities with no `SESSION`. Show the sport code and the `EVENT` trail
    around that time. `stop` with no `reset` means the reset callback never fired, so a
    fallback commit at stop is needed.
  - **Mismatched**: elapsed differing by more than 2 s, or avg HR differing at all.
  - **Orphans**: `SESSION` lines with no FIT, which may be discarded activities, since
    `onTimerReset` fires on discard too.
- Output: one table per week (weeks start Saturday 00:00), plus the week's PointTally total, to
  put next to the official tally. That comparison is the Milestone 1 deliverable.

**Don't.** Re-implement the points tiers in Python. Keeping one implementation (Monkey C
`Classifier`) is a repo rule. The tool compares captured inputs, not points.

**Done when.** Running it on the watch after the test week lists every activity as matched,
missing or mismatched, with nothing unexplained.
