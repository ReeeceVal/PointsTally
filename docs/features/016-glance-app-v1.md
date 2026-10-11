# 016 — Glance app v1

**Status:** shipped (merged 2026-10-01, #12; on-watch wear checks carry over to the next pull)
**Roadmap:** ROADMAP.md #016 · **Area:** platform
**Branch:** `feat-glance-app-v1`

## Goal

Turn the #027 spike into the product (D-032): a device app whose glance answers "where do my
points stand this week?" from every activity profile, with no data field. It rebuilds each
finished activity, scores it with the shared `Classifier`, and shows the Saturday-to-Friday week.

The spike already got the week of 26 Sep right (450, soccer included). What it lacks is what
VISION asks of a product. A rebuilt number near a tier line must never be shown as firm (D-033,
"close but wrong"). A session must never be lost silently: the spike crashed in its probe,
lost days of log, and could mark an activity done without rebuilding it (principle 3). And the
UI has to be something a store user would keep in their glance list.

## How v1 relates to the neighbouring items

| Item | In v1? | Why |
|---|---|---|
| #018 step points | **Folded in.** | The rule code is built and tested (`Classifier.stepPoints` / `dayPoints`). What's left is showing it, which is this UI. The open check (do the watch's daily totals match the programme's, spike Q8) is a wear-test finding for #008, not code. #018 closes when v1 ships. |
| #032 quality monitoring | **Split.** v1 takes the **durable log** and the **health counters**. #032 keeps the on-watch health screen, the PC quality report, and recalibrating the band. | v1 can't be verified on the watch without a log that survives, so the log can't wait. The counters (last background run, abandoned rebuilds, store failures, peak memory) are cheap to record now and give #032 a history from day one. The PC report rewrites `spike_reconstruct.py` and is independent of the watch code, so it's a PR of its own. |
| #029 manual sessions and HR confirmation | **Own PR, after v1.** v1 makes room for it. | It needs input UI v1 doesn't (a date, a points amount, a label, the yes/no/exact-bpm question), and its own spec questions (labels without a keyboard; when to ask). v1's data model already has the slots it needs, so #029 adds UI and no storage migration: a session row has an HR source (`rebuilt`, `confirmed`, `none`) and a day has a manual slot. The day view draws manual entries when they exist, so #029 doesn't touch it. |
| #035 dynamic goal | Not in v1. | v1 stores what the rule will need (D-035): each past week's total and the goal it had. |
| #033 field cut-down | Independent. | v1 doesn't touch the field. Its one link: the field's display name, see [Naming](#naming). |

## Not in scope

- The on-watch health screen, the PC quality report, and recalibrating the band: #032.
- Entering manual sessions, or confirming a tentative session's HR: #029. v1 shows the
  question's inputs (the rebuilt average and the band) but never asks it.
- The dynamic goal rule (#035), streaks (#019), notifications (#020).
- Any change to the field, or to the shared rules beyond the pure range functions below.
- Devices other than the Vivoactive 5 (#022), and store packaging (#021).
- Multisport legs (#011): an activity is one session, as today.

## Acceptance criteria

Unit tests run with `./Sim.cmd test -Project glance` (the shared ones in both apps' suites).
"On the watch" means the VA5 with v1 sideloaded over the spike.

**Scoring and ranges (unit tests)**

- [x] `Classifier.hrRange` probes every whole bpm in `avg ± Classifier.rebuiltBand(minutes)`
      and returns the lowest and highest points. A session is firm exactly when the two are equal.
      Covered at least: a session in the middle of a tier is firm, one within 4 bpm of a line is
      tentative, a speed-scored run whose HR band spans 100–200 is `100–200`, and an unknown HR
      gives `[speed-only points, highest the duration allows]`.
- [x] A window with samples under 80% of one per minute is tentative even when its band is firm,
      with its low figure the HR-unknown score (D-033).
- [x] The day model takes the better of steps, every session's figure and every manual entry
      (D-027, D-034), separately for the low and high ends. A tentative session that can't change
      the day leaves the day firm (for example, 0–100 on a day with 100 from steps).
- [x] The week total is the sum of the days' **low** figures, never the high ones.
- [x] The rebuild job survives being killed at every step: a test drives it with a fake HR
      source, drops the process between any two Storage writes, and checks the next wake finishes
      with exactly one result per activity and no activity marked done without a result.
- [x] The journal keeps its byte budget, evicts diagnostics before errors before results, and
      prints each line once in normal use.
- [x] Migration turns the spike's stored `results` rows into v1 session rows with the same points
      for a firm session, and queues a fresh rebuild for an unknown one.

**UI (simulator, with `./Sim.cmd open -Project glance -Demo`)**

- [x] The demo seeds a week with a steps-only day, a firm workout, a tentative day (`100–200?`),
      an unknown day (`50+?`), a manual entry, and a goal reached, and every screen below shows
      them correctly, with no text clipped by the round screen.
- [x] The glance shows `total / goal pts` as the spike does, `+N?` when points are pending, `+?`
      when a session is unknown, and the thick bar in three segments: the days before today,
      today, then pending (see [UI](#ui)). Each segment's length matches its points, and the
      firm segments turn green at the goal.
- [ ] The week view, day list, day detail and past weeks behave as in [UI](#ui), on touch and on
      the two buttons.
- [ ] Settings: the goal, birth date and max HR override, with the same ranges as the field.

**On the watch**

- [ ] **Carry-over.** After sideloading v1 over the spike, the settings are the same, and the
      current week shows the same days and points as the spike did, except where a session is now
      shown as a range (D-033 can lower the total; the range says why).
- [x] A new activity from a profile the field can't take (Soccer) appears on the glance within
      5 minutes of saving, with points that match a hand score from its FIT file, or a range that
      includes them.
- [x] A week of wear with no `Code Executed Too Long` in `CIQ_LOG` from this app.
- [ ] A pull after at least 3 days without opening the app still has a `RECON` line for every
      activity rebuilt in those days, and no `GLANCE` lines.
- [ ] The first wake after Saturday 00:00 adds last week to the past weeks with the total the
      glance showed on its last day, its days and its goal. It still changes if a rebuild of
      one of its activities finishes within 5 days of the week's end, and never after that.
- [x] Peak memory recorded in the health counters: glance ≤ 40 KB (limit 64), background
      ≤ 48 KB (limit 64), background wake ≤ 5 s (limit 30). The spike measured 26 KB, 29 KB and
      0.7 s.
- [x] Renaming checked on the watch: which file name the watch actually logs to after the
      rename, and that `Check-Watch.cmd` and `spike_reconstruct.py` find it (see [Naming](#naming)).

**Repo**

- [x] `./Check-Repo.cmd -MonkeyC` passes, and the field's tests are unchanged.

## Approach

### What stays from the spike, and what goes

| Spike part | v1 |
|---|---|
| `HrHistory.logProbe`, `HrGaps`, the hourly probe | **Removed.** Its question is answered (60 s, during activities too), and it is what tripped the watchdog: five crashes, the last two after a 1,500-sample cap. Nothing in v1 walks the HR history except a bounded rebuild chunk. |
| Four estimators, two HR sources | **One: SensorHistory, plain mean (`SH-M`).** Both sources gave identical samples in every probe, so the second one is half the work for nothing. The mean of minute samples is what D-033's ±4 bpm band was calibrated on (FIT records resampled every 60 s and averaged). With evenly spaced samples the time-weighted mean is almost the same number, and the 80% coverage rule covers gaps. |
| `HrAccumulator`, the chunked job, `HrWindow` | Kept, with the job fixes below. |
| `Reconstruct.readHistory` (walk all, keep newest) | Kept. It is bounded (400 entries) and measured inside the 0.7 s wake. |
| `SpikeLog` (Storage buffer, dumped by the glance) | **Replaced by `Journal`** (below). |
| `GLANCE` line per glance view, `HRS`, `HRPROBE`, `HRGAPS`, `UAH` on every change | **Gone.** `UAH` stays only for a newly seen activity. |
| `WeekTally`, `SpikeStore`, `ReconGlance`, `ReconMenu`, `SpikeSettings` | Rewritten as `Week`, `Store`, `TallyGlance`, the views below, and `Settings`. Same Properties keys (`weeklyGoal`, `birthYear`, `birthMonth`, `birthDay`, `maxHrOverride`), so the user's settings carry over. |

The spike's code moves to its new names in the first commit (renames only), so the behaviour
changes after it are reviewable as diffs.

### Rebuilding a session

A **session row** in Storage, one per rebuilt activity, keyed by start epoch (upsert, as the
field's `SessionLog` does):

```text
[start, duration_s, distance_m, sport, avg_hr_x10 (-1 unknown), samples, low, est, high,
 hr_source (rebuilt|confirmed|none), flags (tentative, sparse, abandoned), rebuilt_at]
```

- `est` is `Classifier.classify` at the rebuilt average (rounded to the nearest bpm, as the spike
  does), `low` and `high` come from the band. Scoring uses the history's single `duration` as
  both timer and elapsed time. That duration is the **timer** time (measured 1 Oct), so a paused
  session can be under-scored, never over-scored. Using the completion event's time to guess
  elapsed time was rejected: a user who waits on the save screen would be over-scored.
- **The band narrows as sessions get longer** (the user's principle, agreed 1 Oct; D-036):
  ±5 bpm under 30 minutes, ±4 for 30–89, ±3 for 90+, measured on the FIT files on hand. It's
  a step table, `PointsConfig.REBUILT_BAND_FROM_MINUTES` / `REBUILT_BAND_BPM`, looked up by
  `Classifier.rebuiltBand(minutes)`. It is a property of our measurement, not a programme rule,
  so it's module constants and not a `Schema` field (and constants, because the rules check
  allows `PointsConfig` only its two functions).
- New pure functions in `shared/source/Classifier.mc`, tested in `shared/test/`:
  - `hrRange(session, maxHr, band, schema)` → `[low, high]`. It probes `classify` at every whole
    bpm from `avg − band` to `avg + band` and takes the minimum and maximum, so it assumes
    nothing about tiers (D-015, D-033: "the line itself comes from probing `Classifier`"). That
    is 9 calls, a few milliseconds. HR unknown, or max HR unknown: `low` is the score with no
    HR (speed only), `high` is the score at 100% of max HR (the best the duration allows),
    which keeps the high end finite and honest.
  - `dayRange(stepPoints, sessionLows, sessionHighs, manualPoints)` → `[low, high]`, the D-027
    and D-034 best-of-day applied to each end.
- A **sparse** window (samples under 80% of the minutes in it, D-033) keeps its `high` and takes
  the HR-unknown score as its `low`.
- `RECON` lines keep the spike's 13 columns, so `spike_reconstruct.py` parses them unchanged, and
  add three: `low`, `high`, `flags`.

### Jobs that survive a missed or killed wake

The spike had three ways to lose a session. v1 closes each.

1. **Done before it was rebuilt.** The spike marked an activity done *before* storing the job, so
   a failed write lost it for good. In v1 there is no separate done list: **an activity is done
   when its session row exists.** An abandoned rebuild writes a row too, marked unknown.
2. **The 5-minute schedule kept in a Storage copy.** The spike decided whether to re-register
   from a stored `tmin`, which goes stale if the registration is lost (a reinstall, a crash
   before the write). v1 compares against `Background.getTemporalEventRegisteredTime()` itself,
   at every wake and every foreground start.
3. **Crash mid-chunk.** Kept from the spike: the try counter is written before the work, a failed
   chunk is retried at half size, then abandoned as unknown (`ABANDON`), so one bad session can
   never stall the queue.

Every wake (activity-completed, temporal, app opened) does the same thing, most important first:
continue the job, or start one for the newest activity in the history that has no row and ended
less than 8 days ago; update the week summary; record health; write the journal; reschedule (5
minutes while anything is pending, 60 otherwise). Opening the app runs one chunk in the
foreground, so a just-saved session shows at once.

**Staleness is shown, not hidden** (principle 3). If the last successful background wake was
more than 3 hours ago, the glance and week view show a small "not updated since 14:20" line.

### Weeks

- **Current week** (`week` key, for the glance): week start, low total of the days before today,
  high total, unknown count, today's start, today's steps at the last update, today's best
  session low and high, the step tiers, the time of the last update. That is all the glance's
  three bar segments need. The glance adds today's live steps to it, as the spike's
  glance does, so it loads no rule code.
- **Day detail** (`days` key, for the app only): per day, the steps, the step points, which
  sessions and manual entries fall on it (by end time, D-008), and which one counted.
- **Past weeks** (`weeks` key): the last 12, newest first, each `[week start, goal, low total,
  high total, 7 day lows, 7 "what counted" codes, manual points]`. A week is written at the first
  wake after it ends, and rewritten if one of its sessions changes (a rebuild finishing, or a
  #029 confirmation) until **5 days after it ends** (Wednesday 00:00). After that it never
  changes: a later change to one of its sessions is journalled but leaves the week alone.
  About 1.5 KB for all 12.
- **Migration**, once, on the first v1 run: the spike's `results` rows become session rows. The
  activity history still holds each activity's distance and sport, and the row holds its average
  HR, so a known session is re-scored with its range and no HR history read. An unknown one is
  queued for a fresh rebuild. Then the spike's keys (`results`, `done`, `buf`, `dropped`,
  `weekDays`, `tmin`, `probe`, `stepsDay`, `uahNewest`) are deleted. The spike kept no past
  weeks, and the step history only reaches back 7 days, so past weeks start with the first week
  that ends with v1 installed. The week of 26 Sep (450) stays a hand-recorded figure in #008.

### The journal: a log that survives rotation

Background `println` never reaches the log file, and the file keeps only about 5 KB plus a
`.BAK` (PLATFORM.md). So the record lives in Storage, and the text log is how it reaches the PC.

- `Journal` (`(:background, :glance)`), one Storage value with a **6 KB budget** (the value limit
  is 8 KB). Every line has a tier: **1** results (`RECON`, `WEEK` for a finished week), **2**
  problems (`ABANDON`, `STOREFAIL`, `REGISTER_FAIL`, `SKIP`), **3** diagnostics (`CHUNK`, `UAH`,
  `MAXHR`, `COMPLETED`, `CATCHUP`). Over budget, tier 3 goes first, oldest first, then tier 2,
  then tier 1. Each line carries its own sequence number, so a gap is visible on the PC.
- **Printing.** The foreground and the glance print only the lines added since the last print,
  then save the new watermark. With no per-view lines any more, the 10 KB the watch keeps covers
  days rather than hours. A "Write log" settings item reprints the whole journal, for use just
  before a pull.
- **Health counters** (`health` key), kept apart from the journal so they never get evicted: last
  wake and its trigger, wakes since install, chunks, abandons, store failures, the newest
  activity seen, and the peak glance memory, background memory and background wake time. They're
  printed as one `HEALTH` line with each print. #032's health screen reads this key.

`HEALTH,<now>,<seq>,<last_wake>,<trigger>,<wakes>,<chunks>,<abandons>,<store_fails>,<newest_activity>,<glance_peak>,<bg_peak>,<bg_ms_max>`
and `WEEK,<week_start>,<goal>,<low>,<high>,<day lows ×7>,<manual>` are the two new line types.
`spike_reconstruct.py` learns the new log file name and ignores lines it doesn't know.

### UI

The VA5 is a 390 × 390 AMOLED round screen, with touch and two buttons. Black background, system
fonts (no custom font resources, to save memory), and colour never the only signal: everything
tentative also has a `?`.

**Glance** (`(:glance)`, reads only the `week` key and the live step count):

The spike's layout, which the user liked (text in the upper half, the bar below), with a
thicker bar that says where the week's points came from:

```text
 450 / 600 pts  +100?
 ████████████████████▓▓▓▓▓▓▒▒▒▒▒▒░░░░░░░░░░
 └ days before today ┘└today┘└pending┘
```

- **Text:** `total / goal pts`, in `FONT_GLANCE`, as the spike. The total is the low figure.
  `+100?` follows it in amber when points are pending, `+?` when a session's heart rate is
  unknown, `+100+?` when both. **Built:** the glance is 260 × 141 px in the simulator, and the
  round screen hides the right of the text line, so the line sits at 45% of the height and
  shortens itself to fit about 85% of the width: the `pts` goes first, then the spaces round
  the `/`, then the doubt shrinks to `FONT_XTINY` and loses its gap, and last it becomes a bare
  `?`. The doubt never disappears.
- **Bar:** about twice the spike's 6 px (the final height is set in the simulator at the VA5's
  glance size), rounded ends, full width = the goal. Three segments, left to right:
  1. **The days before today:** their low figures, in the bar colour (blue).
  2. **Today:** today's low figure, live steps included, in a lighter shade of the same colour,
     so today's progress is visible at a glance.
  3. **Pending:** the points that would be added if every tentative session confirmed high
     (high total − low total), in dim amber. These are the points a #029 confirmation can
     settle. An unknown session has no segment, only the `+?`.
  The rest of the bar is the dark track. When the low total reaches the goal, the first two
  segments turn green. A segment past the goal is cut off at the bar's end; the text still
  gives the full numbers.
- **Stale:** a small "not updated since 14:20" replaces the `pts` suffix when the last
  background wake was more than 3 hours ago.

**Week view** (the app's first screen):

- A progress ring around the edge, from 0 to the goal: solid for the low total, dim up to the
  high total, green once the goal is reached. It shows past the goal as a second lap in a
  lighter colour, because points are never capped (D-011).
- In the centre: the total in a large number font, `of 600` under it, and `+100?` or `+?` in
  amber when they apply.
- Along the bottom: seven small columns, Saturday to Friday, each as tall as its day's points
  and coloured by what counted (steps blue, workout orange, manual purple), today outlined, a `?`
  over a tentative day.
- **Tap or Start** → day list. **Swipe down / up** → the previous / next week, from the past
  weeks, in the same layout (read-only, with no day detail). **Back** exits.

**Day list** (a `Menu2`): one row per day so far, `Sat 26  200` with a sublabel naming what
counted (`Soccer 81 min`, `7,412 steps`, `Manual: Gym`), ranges as `100–200?`. Then `Settings`.

**Day detail**: the date, the day's points (or range) large, then one line per item, with a mark
on the one that counted:

```text
        Sun 27 Sep
           200
 • Soccer           200
   81 min, ~142 bpm
   Steps              0
   3,100 steps
```

A tentative session reads `45 min, ~129 bpm +/-4` with `100-200?` in amber, an unknown one
`40 min, no heart rate` with `0+?`, and a sparse one adds `few samples`. The green dot marks the
item that counted. Swipe up / down for the next / previous day. (Built with ASCII `-` and
`+/-`: the system fonts' coverage of `–`, `±` and `✓` wasn't worth the risk.)

**Settings**: the spike's menu as it is (goal, birth date, max HR override, with the max HR in
use shown as the sublabel), plus "Write log".

### Naming

- **App name: "PointTally"** for now (agreed 1 Oct), in `strings.xml`. The store name is settled
  at #021. The field keeps its name too; whether it gets a distinct one, so the two don't share a
  name in the watch's lists, is #033's call.
- **PRG name: `Tally.prg`**, not `PointTally…`. `check_sessions.py` and `pull_watch.ps1` glob
  `POINTTALLY*` for the field's log, so a `PointTallyApp.prg` would log to `POINTTALLYAPP.TXT`
  and its lines would be read as the field's.
- **App ID unchanged** (`e6b284d1…`), so Storage and settings carry over, and the class names
  change freely.
- **What the rename does on the watch.** The log file, the settings file and the data file are
  named after the PRG (`LOGS\<PRG>.TXT`, `SETTINGS\<PRG>.SET`, `DATA\<PRG>.DAT`). Whether the watch
  renames them on reinstall under the same app ID, or keeps the name it first installed it under
  (the simulator does the latter, see CLAUDE.md), is **unknown**. So:
  - `deploy_watch.ps1` creates an empty `LOGS\TALLY.TXT` and leaves `RECONSPIKE.TXT` in place.
    Whichever file grows after the first wake is the answer, recorded in PLATFORM.md.
  - If the data file is keyed by PRG name and the stored week doesn't carry over, the fallback
    loses little: the settings are five values to re-enter, and migration falls back to
    rebuilding this week's activities, which the history still lists (only HR older than the
    history's reach comes back as unknown).
- **Tools:** `deploy_watch.ps1`, `sim.ps1` (`TALLY-settings.json`), `tools/ci/monkeyc.sh`,
  `spike_reconstruct.py` (reads `TALLY*` and `RECONSPIKE*`), `.gitignore` and `repo_checks.py`
  (`tally*.txt` private, `reconspike*.txt` kept), `COMMANDS.md` and `CLAUDE.md`. `check_sessions.py`
  and `pull_watch.ps1` are unaffected, because they only look for the field's log.

### Demo mode

`./Sim.cmd open -Project glance -Demo` builds a `%TEMP%` copy with one extra source file
(`tools/glance_demo/GlanceDemo.mc`) that seeds Storage with the demo week at `onStart`, as the
field's demo patches a copy. Nothing demo ships in the real build, and `repo_checks.py` refuses a
committed patch. It's the only way to see every state in the simulator, which has no activity
history to rebuild. `onStart` also runs in glance and background scope, so the seed writes
Storage directly and uses no rule code; it writes the glance's summary from its own documented
table, and opening the app recomputes it from the seeded rows, so the two agreeing is a check.

### Order of work

1. Renames (files, classes, strings, PRG, tools), no behaviour change. Builds, tests pass.
2. Shared: the band table, `rebuiltBand`, `hrRange`, `dayRange`, and their tests.
3. Store, migration, session rows, jobs with no done list, and the kill tests.
4. Journal and health counters; probe and second source removed.
5. Weeks and past weeks.
6. UI: glance, week view, day list, day detail, settings; demo mode.
7. Deploy over the spike, wear a week through a Saturday rollover, pull, fill in Verification.

## Answered (1 Oct 2026)

1. **The name.** Keep "PointTally" for now; PRG `Tally.prg` ([Naming](#naming)).
2. **A sparse window's low figure.** The user noted that a session needs 30 minutes to score.
   That holds at 60–69%, but the 2026 table also pays 100 for **15–29 minutes at 70%+**
   (`reference/fitness_points_2026_18-64.csv`), so a sparse short session can still matter. Kept
   as drafted: the low end is the score with no heart rate (speed only), never above the truth.
   A 30+ minute session has 30+ expected samples, so in practice sparse windows should be rare;
   #032's report will say how rare.
3. **Paused sessions.** Under-scoring a paused session (the history gives timer time) is
   acceptable for v1.
4. **The glance.** Like the spike, with a thicker bar split into the days before today, today,
   and pending points ([UI](#ui)).
5. **How long a past week can change.** 5 days after it ends.
6. **The ring past the goal.** A second, lighter lap.

## Risks and rollback

- **Losing the stored week on the rename.** The app ID is kept, but the data file's name may
  follow the PRG name (Naming). Little is at stake (Naming says why), and it's checked on the
  first deploy.
- **The total drops after the upgrade.** D-033 makes the week use the low figure, so a session the
  spike showed as 200 can now count as 100 with `100–200?`. That's intended, and the range shows
  it, but it will look like a regression the first time.
- **A tentative session that's wrong on the low side.** The low figure is never above the truth,
  as long as the band holds. The band covered 100% of 252 resampled averages; #032 re-measures it.
- **Glance memory.** Adding the range and staleness to the glance costs bytes in a 64 KB scope
  that's at 26 KB today. The glance still loads no rule code; the budget is in the criteria.
- **Battery.** Fewer wakes than the spike (no probe), and 5-minute wakes only while a rebuild is
  pending.
- **Rollback:** sideload the spike's last build (the app ID is the same). The spike ignores v1's
  keys, so it starts from an empty week and rebuilds what the history still holds.

## Verification

### Build and simulator (1 Oct 2026)

**The band, measured.** Agreeing the spec, the user added a principle: fewer minutes, a wider
band. The FIT files on hand (16 sessions of 10+ minutes, each resampled every 60 s at 12 offsets)
bore it out. An 18-minute session erred by up to 4.44 bpm, outside the ±4 the spec had. 30–89
minutes erred by up to 3.16 (one 63-minute session), and 90+ by up to 1.12. So the band is a step
table, ±5 / ±4 / ±3, recorded as **D-036**.

**Unit tests.** `./Check-Repo.cmd -MonkeyC` passes: the field **41 passed** (its 33, plus the new
shared range tests), the glance app **55 passed**, and the Python suites (29 + 39 + 19). New:

- `range_*` (shared, so run by both apps): the band by length; firm in the middle of a tier;
  tentative near a line, including a 20-minute session that only the wider band reaches; unknown
  HR or max HR gives `[speed-only, best the duration allows]`; speed and HR together; the probe
  leaves the session as it found it; `dayRange` on each end.
- `rebuild_scoresARowWithItsRange`, `rebuild_sparseWindowIsTentative`.
- `rebuild_survivesAKillAtEveryWrite`: for every write position in a wake, the process is
  "killed" there (`Store.killAfter`). The next wakes always finish with exactly one row and no
  leftover job.
- `rebuild_longSessionResumesAcrossWakes` (606 samples over two chunks, the second dying once and
  retried at half size, with no sample counted twice), `rebuild_abandonedIsUnknownNotLost`.
- `rebuild_migratesTheSpikesRows`: a known spike row becomes a v1 row without any HR history read.
  An unknown one is left for an ordinary rebuild, and the spike's keys go.
- `journal_evictsDiagnosticsFirst`, `journal_printsEachLineOnce`, `week_dayTakesTheBestAndFlagsDoubt`.
- `rebuild_runsAgainstTheSimulatorsHistory` (the spike's smoke test, on the new code).

**Simulator, with `-Demo`.** Every screen was captured and checked: the glance; the week view
(this week and two weeks back); the day list; day detail for the tentative Tuesday and the
unknown Wednesday; and settings. Glance memory **30.5 of 59.9 KB**, app 43 KB. The glance and
the week view agree (600, `+100+?`), one from the seeded summary and one recomputed from the
rows. Fixed on the way:

- The glance text ran past the round edge (the line is narrower than the bar below it), so it
  moved down and shortens itself (Approach, UI).
- The day detail's points overlapped the session's title, so the minutes moved to the detail line.
- The number font has no `?` glyph, so ranges and `+?` use a text font.
- The demo seed crashed in glance and background scope, so it now writes Storage directly.

**Not checked in the simulator.** Driving the views by touch and buttons: the simulator always
opens the app in glance mode, and the scripted clicks didn't reach it. Each view was opened
directly in a patched `%TEMP%` copy instead. The delegates (tap / Start, swipe up / down, Back)
are still to be checked by hand, along with the settings pickers. Everything under
**On the watch** is next.

### Log pull (11 Oct 2026)

`Check-Watch.cmd` and `spike_reconstruct.py` over 1–11 Oct, with the #040 build on the watch from
2 Oct (it adds step alerts and changes nothing in the rebuild).

- Every activity was rebuilt by its activity-completed wake, 2–6 s after it ended, and none were
  missed. A 30-minute row on 8 Oct (a profile without the field) scored 200, the same as the FIT
  file's 151.6 bpm average. No soccer game was played after v1, so the row stands in for one.
- The rebuilt average was low on every session compared with the FIT file's average: mean
  −1.8 bpm, worst −4.4 (the row: 147.6 against 152). That one is **outside** its ±4 band (D-036),
  the first session to fall outside; its points still matched, because it was 3 bpm from a tier
  line. No session's points changed. Recalibration is #032. (Corrected 11 Oct: first recorded as
  −1.7 and −4.0, measured against the per-second mean instead of the watch's own average.)
- `CIQ_LOG` holds one crash, the spike's `bucketFor` watchdog on 1 Oct, from before v1. Nothing
  since.
- Health counters: glance peak 31.8 KB, background peak 30.2 KB, longest wake 1.4 s, 0 abandons,
  0 Storage failures.
- The Saturday wake stored each past week: `WEEK` lines on Sat 3 Oct 05:03 and Sat 10 Oct 08:55,
  both 650 of 650, which matched the official tally (#008). The 5-day rebuild window wasn't
  exercised.
- **Renaming:** the watch kept the spike's file name, so the log is `LOGS\ReconSpike.TXT`, and
  the `TALLY.TXT` that `Deploy-Watch` created stays empty. `Check-Watch.cmd` copies all of
  `LOGS`, and `spike_reconstruct.py` reads both names, so nothing was lost.
- Still open: the carry-over check, and a pull after 3 days without opening the app.
