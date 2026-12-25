# AGENTS.md

Guidance for AI coding agents (Claude Code, Codex, Cursor and others) and for people working on
this repository. `CLAUDE.md` only imports this file, so every agent reads the same thing.

## Project

**PointTally**: a Garmin Connect IQ app that tracks the weekly points of a wellness rewards
programme on the watch. The product is the **glance app** (`apps/glance/`): it rebuilds each
finished workout from the watch's activity and heart-rate history and keeps the week. A small
**data field** (`apps/field/`) shows the workout in progress, and **PointTally Widget**
(`apps/widget/`) is the glance app for watches without glances (the vívoactive 4).
`docs/VISION.md` says what the product is for, `docs/DECISIONS.md` records the choices behind
it and why, and `docs/PLATFORM.md` holds the Connect IQ facts they rest on. Read them before
non-trivial work. `PROJECT_BRIEF.md`, `docs/NEXT_FEATURES.md` and `docs/ROADMAP-HISTORY.md` are
frozen history. In the docs and code, `#001` to `#053` (also written `ROADMAP #052`) are old
roadmap IDs: the issue titled `[052]` holds that item. Other numbers, and a named ID like
`install-cutoff`, lead to this repo's issues and PRs, where each piece was planned.

**Making it yours.** Fork or clone it and change what you like: README (For developers) has the
setup. Build with your own developer key. Repo builds are the **dev** build (Tally Dev, with a
DEV badge); to publish your own version on the store, give it your own app ID in the manifests
and `tools/store/app_ids.json`, never the published one. `docs/CHANNELS.md` explains the dev,
beta and release builds. To send a change back, see `CONTRIBUTING.md`.

**The maintainer's process** (the roadmap board, specs, the PR flow, releases and the store) is
in `docs/MAINTAINING.md`. Agents follow it only when it is loaded, which happens on the
maintainer's machine through a local, uncommitted `CLAUDE.local.md`; elsewhere, ignore it. A
clone without a `CLAUDE.local.md` is anyone's: work from this file and `CONTRIBUTING.md`. If a
`CLAUDE.local.md` exists in this folder or one above it but `docs/MAINTAINING.md` isn't in your
instructions, stop and say so before changing anything: its import is broken
(`docs/MAINTAINING.md`, Loading it).

### Hard rules

- **Never use the programme's brand names** (listed in `BRAND_WORDS` in `tools/ci/repo_checks.py`)
  anywhere: app name, icon, strings, colours, store metadata, code, comments, docs, commit
  messages or PR titles. Say "the wellness rewards programme". The repo checks and the
  commit-msg hook enforce this, with no exceptions. The one place the name appears is the
  store description, typed in when pasting over the `{{PROGRAMME}}` placeholder in
  `tools/store/listing.md`; the repo never holds it (D-042).
- **A new way to do something the app already does mirrors the old one.** Before adding a
  second path to an existing action (a setting, an entry, a trigger, an app process), read the
  existing handler, list everything it does after the main write (Storage copies, refreshes,
  journal lines) and what it accepts, then do the same in the new path or say in the PR why
  not. Never assume "a redraw is all it takes" without reading it (#145 missed three such steps).
- Rebuilt sessions near a tier line are tentative, never firm (D-033). Complications can't
  bridge the field to another app (D-026), and workouts are never recorded inside our own app
  (D-030).
- Don't revisit the rejected approaches (Garmin Activity API/backend, Strava, watch-side
  internet, intensity-minutes proxy) without a new reason. `docs/DECISIONS.md` D-018 to D-021
  explain why.
- The developer key lives **outside the repo** at `~/.garmin/developer_key.der`. `*.der` and
  `*.pem` are gitignored.
- **Nothing personal is committed:** watch data, logs, settings, keys. The repo is public, and
  `tools/ci/repo_checks.py` enforces this.

### Checking a change

- Commits follow `<type>(<scope>): <imperative subject>`, with types and scopes from
  `tools/ci/conventions.py`; `./Check-Repo.cmd -InstallHooks` turns on the hooks that check it
  (once per clone). Agents never bypass them (`--no-verify`). `pre-push` also refuses pushes
  to `main`, because this repo changes only through PRs; on your own fork, push to `main` with
  `ALLOW_MAIN_PUSH=1 git push` when you mean to (CONTRIBUTING.md, Git hooks).
- `./Check-Repo.cmd` runs the repo checks and compiles the Monkey C a change touches, with no
  simulator. Run it before pushing.
- `py tools/ci/ci_test.py` (`CI-Test.cmd`) runs the unit tests and screens in GitHub Actions for
  HEAD, which takes minutes against 25+ in the Windows simulator: exit 0 passed, 1 failed, 2 only
  the screens changed. On a fork, turn Actions on first.
- A UI change changes the screenshots: run `./Approve-Screens.cmd`, look at
  `tools/screens/bin/new/contact.png` and the `-diff.png` images, and approve them
  (`-Yes -NoOpen`) only when they match the intent. CONTRIBUTING.md (Checks) has the rest.

## Why it started as a data field (history)

Connect IQ cannot read completed activities or FIT history. `Toybox.Activity.getActivityInfo()`
(`timerTime`, `elapsedTime`, `averageHeartRate`, …) is only populated while a recording is live.
So points can only be captured by a data field running inside the activity. **The main
correctness risk:** if the user hasn't added the field to an activity profile, sessions from that
profile silently score zero.

**The fork ahead (D-025 to D-030, `docs/PLATFORM.md`).** A glance belongs to a device app, and a
device app can never read the field: Storage is per app ID, and Complications only go from device
apps to watch faces. The chosen shape (D-032, superseding D-028): the glance app is the product
and **rebuilds** each finished session from the watch's activity history and HR sensor history;
the field shows only the current workout. A rebuilt session near a tier line is tentative until
the user confirms it (D-033). Steps, sessions and manual sessions compete for the day, and only
the best counts (D-027, D-034). Workouts are always recorded on Garmin's own activity profiles,
never inside our app (D-030). Both apps live in this repo, sharing rule code (D-029, #028).

## Architecture

(`#033`, `ROADMAP #052` and the like below are old roadmap IDs: the issue titled `[033]` has
the item. See Project above.)

Layout: `shared/` (rule code in `shared/source/`, its tests in `shared/test/`), `apps/field/`
(the data field) and `apps/glance/` (the device app with the glance), each app with its own
`manifest.xml`, `monkey.jungle`, `source/`, `resources/` and `test/`. `reference/`, `tools/` and
`docs/` are shared. The `.cmd` shortcuts at the root take `-Project field|glance|widget|api` (default `field`).

- `shared/source/` holds the rule code both apps compile: `PointsConfig.mc`, `Classifier.mc`,
  `MaxHr.mc` and `NumberRange.mc` (D-029, D-031), plus `Version.mc`, the one version all three
  apps show and log (#046; `tools/version.py` reads it, `Release.cmd` alone changes it). The
  field compiles it directly; the glance app
  compiles generated `(:background)` copies in its `gen/shared/`, because that annotation cannot
  live in the field's own sources (see `docs/PLATFORM.md` and `tools/gen_shared.py`).
  `Version.mc`'s copy is also `(:glance)`, for the glance's `HEALTH` line.
  `shared/test/` holds the rules' tests; **both** apps' test builds run them, so the generated
  copies are tested too. Tests of an app's own code stay in that app's `test/`.
- `shared/source/PointsConfig.mc`: **every** rule value (tiers, speed tiers, max HR formula, timer vs
  elapsed duration, speed sanity limits, week start day, best-session-per-day, day-by-session-end),
  grouped as named `Schema`s. The annual rule change should touch only this file. The heart-rate tiers are the
  official 2026 table for ages 18–64 (all users are assumed to be 18–64 for now). Confirmed
  rules: max HR is exactly 220 − age, duration is **elapsed** time (pauses count), there are no
  speed sanity limits, the heart-rate tiers score every activity type the same way, and the week
  starts **Saturday 00:00**. A session that runs past midnight counts towards the **next** day
  (assumed). The HR % is rounded up before it is compared with the tiers (assumed, D-024).
  **Speed workouts** (D-023): 30+ min at an average of 5.5+ km/h running, 1.5+ km/h
  swimming or 10+ km/h cycling = 100, needing no heart rate. Assumed: only those activity types
  (sub-sports included), speed over **timer** time, exact comparison.
- `reference/`: the official points tables as CSV, one file per year/age group. When the rules
  change, add a new CSV, mirror it in `PointsConfig`, and update the boundary cases in
  `classifier_2026TableBoundaries` (or add a new test for the new year).
- `shared/source/Classifier.mc`: the `Tier` / `SpeedTier` / `Schema` / `SessionSummary` / `ClassifyResult`
  types and the pure `Classifier` module. It has no literal thresholds and no device, UI or Storage
  access. A session earns the **highest qualifying tier** (≥ minHrPct of max HR and ≥ minMinutes),
  so new tiers are just config entries. The HR % is **rounded up** to a whole number before the
  comparison (`Schema.hrPctRounding`, assumed, D-024; `HR_PCT_EXACT` reverses it).
  `ClassifyResult.hrPct` is the raw value, which is what gets logged. `tierPct` is the value that
  was compared, and the display and preview use it. `classify`
  scores heart rate (`classifyHr`) and speed (`speedPoints`, sport must match) separately and
  keeps the higher; a tie keeps the HR reason, and a speed score logs `ok_speed`. Speed
  thresholds are integer metres per hour, compared as `distance × 3600 ≥ threshold × seconds`.
  **Only the best session per local calendar day counts** (confirmed programme rule,
  `Schema.bestSessionPerDay`), applied in `sumSessions`. `Classifier.preview` scores a session
  in progress for the live display (`weeklyGain`, `nextTimeTier`, `hrThresholds`). It goes
  through the same `classify`, so the logged points equal the last preview.
- **Weekly goal vs. caps, don't mix them up.** The programme's weekly goal is dynamic. The
  published "caps" (600 / 900 / 1,200) are only the ceiling that goal can rise to. The points
  total is **never capped**. The glance app shows `total/goal`, where the goal is a user setting
  (default 600), not a rule in `PointsConfig`. The field shows no week figure at all (#033).
- `shared/source/MaxHr.mc`: settings override → 220 − exact age from the birth date → 0, which means
  unknown and scores as `no_max_hr`. Without a birth date it falls back to the Garmin profile's
  birth year (year-only, so age can be a year out). `MaxHr.current` reads Properties and
  UserProfile; the field caches it once per activity, and the settings menu shows it.
- `apps/field/source/SessionLog.mc`: logs each session as a `SESSION` CSV line. Since #033 the
  field stores nothing: it deletes the old `"sessions"` Storage key once, and the week belongs to
  the glance app (D-032). The pre-#033 week code is at the tag `archive/field-week-view`.
- `apps/field/source/PointTallyField.mc`: a custom `WatchUi.DataField`. `compute()` caches `Activity.Info`
  values (see below) and builds a `LivePreview`, with the max HR read once per activity.
  `onUpdate` hands a `DisplayData` to `FieldDisplay`. The session is committed in
  **`onTimerReset`**, which fires on save *and* discard, with discards indistinguishable.
  `onTimerStop` commits too, as a fallback for a reset that never fires (D-022); stop also fires
  on resumable pauses, so the checker keeps the last line per start epoch. Only a stop with a
  known start epoch commits, or reset couldn't match it. Multisport is scored as one session
  for now. **Values are cached only while the timer is running**, plus an exact snapshot in
  `onTimerStop`/`onTimerPause`, and zero/null never overwrites a good value. Found on the watch:
  - `elapsedTime` keeps counting on the save screen, which logged +10 s versus the FIT file.
  - Saving zeroes the timer, apparently sometimes before `onTimerReset` runs. That silently
    dropped a whole session. Suspected, not proven.
- `apps/field/source/FieldDisplay.mc`: all the drawing, for the current workout only (#033): the
  session's points, avg HR, a 40–100% HR scale with ticks at the tier thresholds, the time to
  the next tier, and on run, swim and ride the average speed against the speed line
  (`5.8 / 5.5 km/h`, rounded down; green on pace, ticked once it pays). The speed line comes
  from `speedTierFor` in `PointTallyField.mc`, kept out of `shared/` so the glance app's
  background code doesn't carry it. No week total, goal or ring. Rows stack, fonts shrink, then
  rows drop (speed, hint, scale, HR; the points never). On a round screen each row is kept inside
  the circle, using the field's position guessed from the obscurity flags. Colours follow the
  background: black on the watch, white in the simulator.
- `apps/field/resources/settings/`: a "Birth date" group (`birthYearFromProfile` switch plus
  `birthYearValue` box, `birthMonth` / `birthDay`; the Garmin profile's year needs the
  `UserProfile` permission), and the `maxHrOverrideOn` switch plus `maxHrOverrideBpm` box.
  `shared/source/Switches.mc` reads them (`settings-switches`); the old `birthYear` /
  `maxHrOverride` keys are read until `Switches.migrate()` moves them, and the watch menus
  still pick by those old keys through `Switches.value` / `set`.
- `apps/glance/`: **PointTally**, the glance app and the product (D-032, #016), built as
  `Tally.prg` (not `PointTally…`: the field's tools glob `POINTTALLY*` for its log). Every repo
  build is the dev build (`channel/dev/` and `gen/shared/Build.mc`); its log names, and the store
  installs', are in `docs/CHANNELS.md`.
  Build and deploy it with `-Project glance`. Spec: `docs/features/016-glance-app-v1.md`.
  - `Rebuild.mc` (background): each wake (activity completed, temporal, app opened, a steps
    event at a new step tier) continues or starts a **job** that rebuilds the newest history entry with no session row, from
    `UserProfile.getUserActivityHistory()` (timer duration, distance, sport) and SensorHistory's
    60 s HR samples (`HrHistory.mc`, ≤ 500 per wake, plain mean). A killed chunk is retried at
    half size, then abandoned as unknown. **An activity is done only when its row exists**;
    there's no done list. Temporal wakes are every 5 min while a job is pending, else 60.
  - Scoring: `Classifier.hrRange` asks `classify` at the ends of the band (D-033, by length
    D-036) for the session's low and high points; a higher average never scores less
    (`range_higherHeartRateNeverScoresLess`). The week counts low ends; unknown HR is `+?`, never 0.
  - `Store.mc`: every Storage key and record layout (session rows, the glance's summary, the
    last 12 weeks, steps for 16 days, manual entries, answers), plus the test-only `killAfter`.
  - `Confirm.mc` (#029, foreground only): settles a tentative session with yes/no answers
    ("was it 132 or more?"). A session has a **window** of possible averages (its band, or from
    40 bpm when sparse or unknown); `hrLines` finds the lines in it by halving the window, never
    walking every bpm (that tripped the watchdog). Asked only when the answer changes the day.
    Answers live in `answers`, which **only the foreground writes**: the background rewrites
    `sessions`, so `Confirm.reapply` (every app open) puts back any answer a row lost (`heal`).
    `Rescore.mc` (#036, foreground only): every app open and max HR or birth date change scores
    the rows that can still change again, through `Rebuild.score` with the max HR of each row's own day
    (`Checks.maxHrFor`), writes only those that differ and journals `RESCORE` lines.
    `Manual.mc` (#029): manual entries, 50/100/200/300 points, labels append-only, editable only
    in weeks that haven't frozen. Both journal `CONFIRM` / `MANUAL` lines.
  - `Week.mc`: the day model (best of steps, sessions and manual entries per end, D-027,
    D-034), the glance's summary, and past weeks, which freeze 5 days after they end.
  - `StepAlert.mc` (#043, background): after each wake's `Week.update()`, one notification
    (`+50 points`, `5,000 steps today`) when a step tier raises today's points. The watch's
    steps event (every 1,000 steps) calls `StepAlert.onSteps`, which runs a full wake only at a
    new tier (`STEPSWAKE`) and otherwise stops at once. It marks silently while the app is open
    or the Step alerts setting is off, and journals `NOTIFY` lines. Tests send to `StepAlert.sentForTest`; the simulator dismisses real ones.
  - `Journal.mc`: the log lives in Storage (four 1,500-char pages, oldest page dropped whole;
    a flush loads only the newest, since writing it all back as one value ran the background out
    of memory, `journal-memory`) because background `println` never reaches the file. The glance and the app
    print only new lines, then `HEALTH` and `JOURNAL` lines; Settings → Write log reprints it
    all before a pull. `Health` keeps counters (wakes, abandons, store failures, peak memory,
    and from #032 part B killed wakes, activities waiting and the app's peak, appended so old
    arrays load). A wake marks Storage (`waking`) as it starts and clears it as it ends; a mark
    over a minute old means the last wake was killed (`KILLED`). Settings → Health
    (`HealthView.mc`) shows them in words. Health and Write log are developer items: the store's
    release build leaves them out (`DevItems.mc`, set by `build_store.py`; `hide-dev-settings`). The glance says `since 14:05` after 6 h without a wake.
    `RECON` keeps the spike's 13 columns plus low, high and flags, for `tools/quality_report.py`.
  - Views: `TallyGlance` (no rule code; draws the stored summary plus live steps), `WeekView`
    (ring, total, day columns; swipe for past weeks), `DayMenu`, `DayView`, `Settings.mc`, and
    for #029 `QuestionView`, `CheckMenu` (the to-check list, a day's actions, an answered
    session), `ManualMenu` and `Menus.mc` (`RefreshMenu` rebuilds open menus after a change).
    Tests can fix the step counts with `Week.stepsForTest`.
  - `Clock.mc`: every "now" and "today" in the app goes through `Clock`, so the screenshots
    build can fix the date. Use `Clock.now()` / `Clock.today()`, never `Time.now()` /
    `Time.today()`, in the glance app.
- `apps/weekly/`: **Weekly Points** (`weekly-app`), a separate, simple app on private trial: the
  week from Garmin's Personal API alone, with nothing detected on the watch and nothing to
  confirm. It takes the rules, colours and settings from the glance app and none of its background
  code. With a sleep goal set it also estimates the sleep programme's week (`SleepScore.mc`), never
  added to the points. Spec: `docs/features/weekly-app.md`; build it with `Build-Api-Beta.cmd`.
  It runs on every recent watch (`docs/features/022-many-watches.md`): lay out with `Page.mc` and
  the font's own height, never fixed pixels, and draw words only through `Draw.text`, which the
  many-watches check (`tools/watches/check.py`, run by hand in CI) reads.
- `apps/weekly-widget/`: Weekly Points for older watches (`weekly-widget`, Connect IQ 3), a widget
  that compiles `apps/weekly/`'s own source and adds its app class, front screen and a glance that
  fits 32 KB. Its `monkey.jungle` says which kind each watch is; two kinds compile copies from
  `tools/gen_weekly_light.py`, so run that after `gen_shared.py`. A change to `apps/weekly/`
  changes both apps. Spec: `docs/features/weekly-widget.md`.
- `tools/screens/` (#041): the screenshots. A screens build of the glance app (`screens.jungle`:
  the release sources, a fixed `Clock`, and `ScreenTour.mc` as the entry) seeds five states
  from `GlanceDemo` and shows each screen; `capture.py` crops the simulator's framebuffer,
  `compare.py` checks the crops against `approved/` and the glance's memory, `approve.py`
  accepts them. Each screen type on the launch list has its own set (`store-screens`,
  `compare.py`'s `SETS`): the VA5's in `approved/`, the VA6's, FR165's (also for the FR165
  Music) and fenix 7X's in `approved/<watch>/`, toured by CI's Screens tour job
  (`tools/ci/screen_sets.py`) only for a release or `ci_test.py --watches`. Their fonts differ,
  so the VA5 can't stand in for the other 390 px watches. The simulator wipes Storage when it restarts, which it must do to switch
  between app and glance, so the glance's summaries are a table in `StandardTour.mc` that the
  app run checks against the real `Week.update`. `ScreenTour.mc` is the tour's engine; its states
  come from `StandardTour.mc` here, or for the screen catalogue (`Catalogue.cmd`, CI on request
  only) from `catalogue/states.json` through `CatalogueTour.mc`, each kept out of the other's
  build by an annotation.
- `apps/field/source/SettingsMenu.mc`: the on-watch settings (`getSettingsView`, API 3.2.0+), opened from
  the activity's Connect IQ settings. A Menu2 of the same four properties, each opening a Picker
  whose values come from the pure `NumberRange`. Accepting a value saves it and calls
  `PointTallyApp.onSettingsChanged()`. Keep its ranges in step with `settings.xml`.

**The field's log** (it was the product in Milestone 1, before the glance app). Every commit `System.println`s the CSV header plus a
`SESSION,…` line holding start, timer and elapsed seconds, avg HR, HR%×10, max HR, points, a
reason code, the schema id and which callback committed it (`stop` | `reset`). A session is
logged twice, once per commit; `check_sessions.py` keeps the last line per start epoch, and a
`stop` with no `reset` means the reset callback never fired. Each timer event also logs
`EVENT,<start|stop|pause|resume|reset>,<epoch>,<timer_ms>,<elapsed_ms>`, so a missing
`SESSION` can be traced. On the watch, println output goes to
`/GARMIN/APPS/LOGS/<PRGNAME>.TXT` only if that file already exists (create it empty to turn
logging on). Diff it against the official tally, which lags 24–48 h.

Memory: data fields have a tight budget, so check the VA5 figure on the Device Reference page.
Keep config as compiled code, not JSON resources.

## Commands

Toolchain: Temurin JDK 21, Connect IQ SDK 9.2.0 (in `%APPDATA%\Garmin\ConnectIQ\Sdks\`, set as
current in `current-sdk.cfg`, `bin\` on the user PATH), and VS Code with `garmin.monkey-c`
(`monkeyC.developerKeyPath` set). Device definitions need a Garmin login: open Garmin's SDK
Manager ([Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/)) → Devices → **Vivoactive 5**
and the other watches you build for. README (Make it yours) has the setup, including the key.

VS Code palette: `Monkey C: Build for Device`, `Monkey C: Run App` (simulator), `Monkey C: Run Tests`.
The jungles are in `apps/<app>/`, not the root, so point the extension at one in
`.vscode/settings.json`: `"monkeyC.jungleFiles": "apps/field/monkey.jungle"` (or open `apps/field`
as the folder).

Simulator shortcut: `Sim.cmd open` (with no `-Project`, the field; the product is
`-Project glance`) builds, restarts the simulator and loads the field; `-Demo` loads a `%TEMP%` copy that fakes a
live session (`-DemoHr`, `-DemoMinutes`) so the in-activity preview shows without a FIT
playback; `Sim.cmd close`; `Sim.cmd test` runs the unit tests. Add `-Project glance` for the
glance app (`open`, `build` and `test`); its `-Demo` seeds a demo week into a `%TEMP%` copy
(`tools/glance_demo/GlanceDemo.mc`), since the simulator has no activity history to rebuild. The
simulator always starts the glance app in glance mode. `-Device <id>` picks another of the glance
app's watch models (#042: `fr165`, `fr165m`, `fenix7x`, `vivoactive6`; builds go to `bin\<device>\`), and
`Sim.cmd screens -Project glance -Device <id>` captures its screens tour on this PC. The fenix 7X
is a MIP screen and gets its own colours (`apps/glance/palette/mip/`, chosen in `monkey.jungle`). It calls the SDK's Java
classes with small heaps, because `monkeyc.bat`'s fixed 1 GB heap fails when memory is short.

`Check-Repo.cmd` runs the CI checks locally, with a compile-only build of the apps the branch
touches (`-MonkeyC` runs `Sim.cmd test` for both apps instead, which
fails unless the simulator's last line is `PASSED`; slow on Windows, so `CI-Test.cmd` runs them
in CI instead). CI (`.github/workflows/ci.yml`) runs
`tools/ci/monkeyc.sh field` and `tools/ci/monkeyc.sh glance` side by side in the pinned
`ghcr.io/matco/connectiq-tester` image, each only when the change touches that app
(`tools/ci/changes.py affected`). Cloud sessions run the same script: the session-start hook
starts Docker and turns on the Git hooks (`COMMANDS.md`, Linux and macOS). When the SDK
version changes, bump that image's tag and digest to match.

CLI, for the field (from `apps/field`; the glance app is the same from `apps/glance`, as
`Tally.prg`, after `py ..\..\tools\gen_shared.py`):

```powershell
$KEY = "$HOME\.garmin\developer_key.der"

# Build for the watch (type checker strict)
monkeyc -f monkey.jungle -d vivoactive5 -y $KEY -l 3 -o bin\PointTally.prg

# Start the simulator (must be running before monkeydo), then run. The /a part sends the
# settings file; without it the simulator's Edit Application.Properties reports "no settings file".
connectiq
monkeydo bin\PointTally.prg vivoactive5 /a "bin\PointTally-settings.json;GARMIN\Settings\POINTTALLY-settings.json"

# Unit tests: build with --unit-test, then run all tests or one by function name
monkeyc -f monkey.jungle -d vivoactive5 -y $KEY -l 3 --unit-test -o bin\test\PointTally.prg
monkeydo bin\test\PointTally.prg vivoactive5 /t
monkeydo bin\test\PointTally.prg vivoactive5 /t classifier_2026TableBoundaries
```

- **Keep the test build's filename `PointTally.prg`** (in `bin\test\`). The simulator stores an
  app under the first filename it saw for that app ID. A differently named test build makes it
  load the real app under the test name, and then **Edit Application.Properties** reports "no
  settings file". If that happens, close the simulator and delete
  `%TEMP%\com.garmin.connectiq\GARMIN\APPS\**\POINTTALLY*`.

- Tests are global `(:test)` functions in `shared/test/` (the rules) or an app's `test/` (its
  own code), named `<area>_<behaviour>`. They're stripped from release builds automatically,
  but helper functions without `(:test)` are **not**, so they cost the field memory.
- **SDK 9.2.0 compiler bug:** string constants are labelled by Java's `String.hashCode`, so two
  different literals with the same hash in one build crash it ("Redefinition of label (data)
  str___1396" for `", "` and `"+?"`). If it happens, reword one of the literals.
- To validate against past workouts, replay FIT files in the simulator (Simulation → FIT Data →
  Playback File). It's the fastest end-to-end check of classification.
- **Friends' kit (#042):** `Build-Kit.cmd` (`tools\kit\build_kit.ps1`) zips the glance app for
  every watch in `tools\kit\models.json` (PointTally Widget, `TallyWidget.prg`, for a model whose
  `app` is `widget`: the vívoactive 4 and 4S, #052) with the installer (`tools\kit\install.ps1`,
  `Install-Tally.cmd`) and `How to install.html` (`tools\kit\howto\`). The installer's words and
  model matching are in `Kit.psm1` (tested by `test_kit.ps1`); the USB steps are in `Watch.psm1`,
  which `deploy_watch.ps1` shares. Every failure is a numbered problem screen, never a raw error.
  The kit is dormant (use it only when the user names it) and is the dev build, so it shows as
  Tally Dev (`docs/CHANNELS.md`).
- To sideload, run `Deploy-Watch.cmd` (`tools\deploy_watch.ps1`; `-Project glance` for the
  glance app, which installs as Tally Dev). It builds, copies the app's `.prg` (the field's
  `apps\field\bin\PointTally.prg`, the glance app's `Tally.prg`) to `GARMIN\Apps` over MTP and checks the copy by hash. A copy that's
  there but not installed yet is moved into `watch_data\replaced\` first. Unplug the watch to
  install. `COMMANDS.md` lists all the shortcuts.
- Font style names are literal (for example Inter `"Semi Bold"`, not `"SemiBold"`).

## On-watch testing (Vivoactive 5, findings from real devices)

- The watch mounts over **MTP** (`This PC\vívoactive 5\Internal Storage`), not as a drive
  letter. From PowerShell, use `Shell.Application` (`NameSpace(17)` → device → folders) with
  `CopyHere`. MTP reports no sizes or dates, and **won't overwrite an existing file**:
  `MoveHere` the old one off first, then copy, then read it back and compare hashes.
- The field's paths: app `GARMIN\Apps\PointTally.prg` (it disappears from there once installed on
  unplug), log `GARMIN\Apps\LOGS\POINTTALLY.TXT` (confirmed; it must exist before logging
  works), settings `GARMIN\Apps\SETTINGS\PointTally.SET`, activities `GARMIN\Activity\*.fit`.
  The glance app's builds have their own (`docs/CHANNELS.md`).
  `GARMIN\Apps\DATA\PointTally.DAT` is encrypted on the device, so the log file is the only
  readable output. `CIQ_LOG.BAK`/`.YML` in `LOGS` is where on-device crashes go.
- **Sideloaded apps don't appear in the Garmin Connect phone app, so they get no phone
  settings** (the store's installs do: the glance app's `settings.xml`). On a sideload, set the
  glance app's from its own Settings menu, and the data field's from an activity's settings
  (Connect IQ Settings → PointTally Live, `SettingsMenu.mc`); verified on the VA5. The settings belong to the app, so a
  change made from one activity profile applies to all of them. In the simulator:
  Simulation → Trigger App Settings. Fallback: edit them in the simulator, then copy its
  `%TEMP%\com.garmin.connectiq\GARMIN\APPS\SETTINGS\POINTTALLY.SET` to the watch as
  `PointTally.SET`.
- **Timer callbacks aren't in step with `compute()`.** `EVENT,start` is logged with the timer
  already at ~600 ms, so `compute()` saw a running timer before `onTimerStart`. Assume the
  same can happen around save/reset. Never trust `compute()` values once the timer isn't ON.
- One Walk session (2026-09-11 19:35, from the build before the event logging) was dropped
  with no crash. The suspected cause is the reset race above, and it's fixed. The stop fallback
  (D-022) now covers it even if reset never fires: a `SESSION` line ending `,stop` with no
  `,reset` line after it is that case, caught. If a `SESSION` still goes missing, the `EVENT`
  lines say why — a `stop` logged with `timer_ms` at 0 means there was nothing left to commit.
- To verify a session, compare its `SESSION` line with the FIT file's session message (start,
  `total_elapsed_time`, `avg_heart_rate`): `py tools\fit_session.py <activity.fit> [...]`.
  It's stdlib only, with no dependencies. Sport codes seen: 1 = run, 10 = training, 11 = walk.
- **Missed-workout check:** plug the watch in and double-click `Check-Watch.cmd`. It runs
  `tools\pull_watch.ps1` (MTP copy of `LOGS\*` and the last 28 days of FIT files into the
  gitignored `watch_data\`; its one write is a store install's missing log; it saves the glance
  app's logs under names that say which build wrote them and lists them in `logs\BUILDS.txt`), then `py tools\check_sessions.py`. That
  script matches each FIT activity to a `SESSION` (start ±2 s), reports MISSING / MISMATCH /
  ORPHAN with a diagnosis from the `EVENT` trail, and prints one table per Saturday-start week
  with the PointTally total. It skips activities from before the first log line unless given
  `--all`. It never re-scores: the points come from the `SESSION` lines. Tests:
  `py tools\test_check_sessions.py`. Then `py tools\quality_report.py` (#032) compares each
  rebuilt session with its FIT file and upserts it into a ledger,
  `watch_data\quality\sessions.csv`, which outlives the watch's log rotation. Its calibration
  table measures the D-036 bands (read from `PointsConfig.mc`), and its health section checks the
  journal's sequence numbers for lost lines. Tests: `py tools\test_quality_report.py`.
  A vívoactive 4 running PointTally Widget (#052), told apart by its part number as the kit
  installer does, is pulled into `watch_data\widget\` (exit code 3, or 4 on an error) and gets only the quality report, which reads `TALLYWIDGET*`, scales the bands by the
  widget's `AppTraits.BAND_PERCENT`, and labels its ledger rows `app=widget`.
