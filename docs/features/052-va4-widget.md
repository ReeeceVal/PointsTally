# 052 — PointTally Widget for the vívoactive 4

**Status:** building (merged 28 Oct 2026, #68, #69; a friend wears it next)
**Roadmap:** #052 · **Area:** platform · **Branch:** `feat-va4-widget`

## In short

- A separate PointTally Widget app for the vívoactive 4 and 4S.

## Where it sits

- Stage: built and in the kit; a friend wears it next
- Needs first: nothing; the vívoactive 5 app stays as it is
- Affects: the shared rule code, slightly; the build and test tools
- Next: a friend wears it for a week; then you decide whether it's done

## Changes

- PointTally Widget sits in the watch's swipe-through widget list
- Its screen: a progress ring, the week's total and goal, today's points and steps
- Amber when a session needs checking, as on the vívoactive 5
- Tap it to open the week view, days, checks and manual entries
- Same rules, same rebuild of every workout, same settings, minus step alerts
- More sessions near a tier line ask to be checked

## Your call

1. Its own app? **Decided (28 Oct):** yes, sharing the same code underneath
2. What does the widget screen show? **Decided (28 Oct):** progress ring, week total and goal, today
3. Which watches? **Decided (28 Oct):** vívoactive 4 and 4S
4. Who tests it on the wrist? **Decided (28 Oct):** a friend or colleague with a vívoactive 4
5. Step alerts? **Decided (28 Oct):** none for now
6. A data field on the vívoactive 4? **Decided (28 Oct):** none
7. Checking band near tier lines? **Decided (28 Oct):** wider, then tightened from real workouts
8. Name on the watch? **Decided (28 Oct):** PointTally Widget
9. Who is the friend, and how do they install it? **Decided (28 Oct):** the friends' kit
10. Keep the goal celebration? **Decided (28 Oct):** yes, if it looks right on that screen
11. Keep the launcher icon? **Decided (28 Oct):** yes, the same tally-mark ring

## Not doing

- Any change to what the vívoactive 5 app does or shows
- Other widget-only watches (Venu, Venu Sq)
- Step alerts, or a pop-up in their place
- A data field for the vívoactive 4

## Risks

- Sessions and scoring: fewer heart-rate samples, so more sessions to check; never scored zero
- Late rebuilds: heart rate is kept only 6 hours; later than that becomes unknown
- Timeouts: the widget may close mid-question; answers already given are kept
- Memory: plenty of room on the vívoactive 4
- Existing installs: none; the vívoactive 5 app keeps its ID and data

## Done when

- The widget shows in the vívoactive 4's widget list in the simulator
- Every screen works on both sizes, by touch and by the two buttons
- Your friend's first full week matches the official tally, or the gap is explained

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

Facts behind it: [DEVICE_SUPPORT.md](../DEVICE_SUPPORT.md), "vívoactive 4 revisited". Decisions
1–8 were taken with the user on 28 Oct (two `/ask` rounds).

### Acceptance criteria

**Shared rules**

- [ ] `Schema.initialize` takes at most 9 arguments; `sessionDayByEnd`, `speedTiers` and
  `speedDurationSource` are set after construction, as `stepTiers` is. No rule value changes;
  every existing test in `shared/test/` passes in the field and glance builds (CI).
- [ ] The glance app and the field build and behave exactly as before: same app IDs, manifests,
  screens (CI's Screens check passes with no approval needed).

**The widget app**

- [ ] `apps/widget/` exists with its own `manifest.xml` (`type="widget"`, a **new** app ID,
  `minApiLevel="3.3.0"`, products `vivoactive4` and `vivoactive4s`, permissions Background,
  SensorHistory and UserProfile, **not** Notifications), `monkey.jungle`, `source/`,
  `resources/` and `test/`. Built as `TallyWidget.prg`. App name string "PointTally Widget".
- [ ] It compiles the glance app's rebuild, storage, week, confirm, manual, journal, health,
  clock and menu code from `apps/glance/source/` (not copies), plus `apps/glance/gen/shared`.
  Nothing glance-only (glance view, glance theme, step notifications) is compiled in.
- [ ] Registers the activity-completed, temporal and steps wakes like the glance app; the steps
  wake still runs `Week.update()` at a new step tier (it just never notifies).
- [ ] **Front screen** (`WidgetView`, the initial view): a ring of progress to the goal, `total`
  large with `/goal` smaller, today's points and steps underneath, the amber "to check" cue in
  words as well as colour, and the stale-wake `since 14:05` line after 6 h. It never consumes
  swipe up/down (those move through the widget list). Tap or Start pushes the week view.
- [ ] From there the week view, past weeks, day list, day view, check questions, manual entries
  and Settings work as on the vívoactive 5, by touch and with the VA4's two buttons (Start,
  Back). Back from the week view returns to the front screen.
- [ ] Settings match the glance app's except the Step alerts toggle, which is absent.
- [x] The rebuilt HR band is 1.4× the vívoactive 5's on the widget (rounded up: 90+ min ±5,
  30+ min ±6, shorter ±7 bpm), selected per app, not per watch at runtime. The glance app's band
  is unchanged.
- [x] The rebuild's sample coverage test (80% of the minutes, D-033) counts against the app's
  sample interval: one sample per 2 minutes is full coverage on the widget. Found while building:
  at one per minute every VA4 session would have been sparse, and asked about.
- [ ] The goal celebration plays once a week, if it looks right on the 260 and 218 px MIP
  screens; otherwise it's left out of the widget and noted here.
- [ ] No automatic screenshot check for the widget (the screens harness is glance-only); screens are
  checked by eye in the simulator.
- [ ] All colours checked on the MIP palette (VA4 is MIP, 64 colours); uses
  `palette/mip` or a widget palette.

**Tools and CI**

- [x] `Sim.cmd open|build|test -Project widget` and `Deploy-Watch.cmd -Project widget` work;
  `-Device vivoactive4s` picks the small model. `-Demo` seeds the demo week as for the glance.
- [x] `Check-Repo.cmd` and `pre-push` compile the widget when a change touches it or the
  glance source it borrows. `tools/ci/changes.py` maps `apps/glance/source/` changes to both
  glance and widget.
- [x] CI builds the widget and runs its unit tests (`tools/ci/monkeyc.sh widget`), shared tests
  included, alongside the other two apps.
- [x] Until then, `quality_report.py` leaves `TALLYWIDGET.TXT` out rather than calibrate it with
  the glance app's band (it matched `TALLY*`).
- [x] `quality_report.py` and `pull_watch.ps1` read the widget's log (`TALLYWIDGET.TXT`) and
  label its rows by app, so the friend's sessions are calibrated apart from the VA5's (PR 4). As
  built: `pull_watch.ps1` sends a vívoactive 4 (by its part number from `GarminDevice.xml`,
  or its name and a `TALLYWIDGET` log when that can't be read) into `watch_data\widget\` and exits
  3 (4 on an error), so its FIT files, ledger and journal state never mix with
  the VA5's; `Check-Watch.cmd` then runs only the quality report there (no field, so no
  `check_sessions`). The report picks the widget when its log is the only one (`--app`
  overrides), scales the bands by `AppTraits.BAND_PERCENT` read from the widget's source, adds
  an `app` column to the ledger (older rows count as `glance`), and calibrates each app apart.
- [x] The friends' kit (#042) gains the vívoactive 4 / 4S with the widget's `.prg`. As built:
  each `models.json` entry names its `app`; `Get-KitApp` (Kit.psm1) gives `TallyWidget.prg` and
  `TALLYWIDGET.TXT` for the widget, which Build-Kit and the installer use. Step 6 of the how-to
  and the Done screen say where to find it on the watch, not "add it to your glances".

**On the watch (the friend's VA4)**

- [ ] The widget appears in the widget list after install, and the background wakes run
  (`HEALTH` lines, no `REGISTER_FAIL`).
- [ ] A finished workout is rebuilt within minutes of saving. Checked from the journal.
- [ ] Whether history `duration` is timer or elapsed time on the VA4, and the order and length
  of the history, recorded in PLATFORM.md.
- [ ] Whether the widget times out mid-question, and that a given answer survives it.
- [ ] One full week compared with the official tally, as #008 did; each rebuilt session
  compared with its FIT file through #032's report. The band is retuned from the ledger once it
  holds enough VA4 sessions.

### Approach

**Why a separate app.** A widget manifest that asks for Notifications is rejected for API 3
products, though the VA5 accepts it, so one manifest can't keep step alerts on the VA5 and build
for the VA4. A separate app ID also leaves the VA5 app's type alone ahead of the store (#021),
and gives the VA4 its own store listing. Rejected: one integrated app (drops step alerts or
relies on untested manifest tricks); a full copy (fixes made twice, drift).

**Layout.**

```text
apps/glance/   unchanged behaviour; a few files gain an exclusion annotation
apps/widget/   manifest.xml, monkey.jungle, source/ (WidgetApp, WidgetView, Band),
               resources/ (strings, settings, icon), test/
shared/        the 9-argument Schema fix
```

**Sharing the glance source.** `apps/widget/monkey.jungle` lists `../glance/gen/shared`,
`../glance/source`, its own `source`, `test` and `../../shared/test`, then
`base.excludeAnnotations = $(base.excludeAnnotations);glance_only`. In the glance app, mark with
`(:glance_only)` only what the widget must not compile: `TallyApp` (the widget has `WidgetApp`),
`TallyGlance`, `getGlanceTheme`, and the `Notifications` call in `StepAlert` (split into a small
`(:glance_only)` function so the rest of `StepAlert`'s tier tracking still compiles). Check the
annotation is free first; `glance` and `background` are reserved scopes, so don't reuse them. An
annotation change does not change the glance build's output; confirm with the Screens check.

`WidgetApp` mirrors `TallyApp` (registration, `opened()`, service delegate, `onBackgroundData`)
minus `getGlanceView`, and returns `[WidgetView, WidgetDelegate]`. Shared helpers it needs from
`TallyApp.mc` (`storeMaxHr`) move to a file both compile, not duplicated.

**The band and the samples.** As built: each app's `AppTraits` (the glance app's is
`(:glance_only)`, the widget has its own) holds `BAND_PERCENT` (100, 140) and `HR_SAMPLE_SEC`
(60, 120). `Rebuild.band(minutes)` scales `Classifier.rebuiltBand` and rounds up; `Rebuild` and
`Confirm` both use it. `Rebuild.scoreRow`'s coverage test counts samples × `HR_SAMPLE_SEC`. The
field doesn't use either. The widget's tests check ±5/±6/±7 and the 2-minute coverage.

**Steps wake.** `StepAlert.onSteps` decides whether a full wake runs at a new tier; keep that,
and let the notifying part compile out. Settings' Step alerts item is `(:glance_only)` too.

**Front screen.** Reuse `WeekView`'s ring drawing and `WeekData` rather than redrawing; the
front screen is a lighter view over the same summary the glance reads (`Store` glance summary),
plus live steps from `ActivityMonitor.getInfo()`. Swipes return `false` so the widget list
handles them. Design at 260 px, then check 218 px.

**Logs.** `TallyWidget.prg` gives `GARMIN\Apps\LOGS\TALLYWIDGET.TXT`; the deploy script creates
it. Note: the watch keeps the first file name an app ID was installed under, so pick the name
before the friend's first install.

**Order of PRs.** (1) the 9-argument fix, alone, CI green on both apps (#63); (2) the
annotations and the shared-helper move in the glance app, no behaviour change (#65); (3) the
widget app, tools and CI; (4) the friends' kit entry, and the quality report reading the
widget's log as its own app.

### Rollback

Each PR reverts on its own. The widget has its own app ID and Storage, so removing it leaves the
VA5 app and its data untouched. The 9-argument fix is a pure refactor covered by the rule tests.

### Verification

- 28 Oct: a scratch copy of the glance app as a widget compiled for `vivoactive4` and
  `vivoactive4s` with the 9-argument fix, no Notifications permission and the notification call
  removed. Not launched.
- 28 Oct: PR 1 merged (#63) and PR 2 merged (#65; Screens check passed with nothing to approve).
- 28 Oct, PR 3: `Sim.cmd test -Project widget` 37/37 (4 widget, 33 rule tests);
  `Check-Repo.cmd -MonkeyC` all passed (field 40, glance 99, widget 37). Release builds for
  `vivoactive4` and `vivoactive4s` with no warnings.
- 28 Oct, PR 3, simulator with `-Demo`: the front screen fits at 260 and 218 px (ring, total,
  goal line with its doubt, today, steps, "3 to check"), 92.8 of 507.8 KB. A tap opens the week
  view, whose day columns fit inside the ring on the 4S (93.9 KB). Not yet looked at: the day
  list, Settings (Step alerts should be absent), the goal burst, buttons.
- 29 Oct, PR 4: `test_kit.ps1` 27/27 (both apps' products, the widget's file names, the 4S
  matched by part number); `test_quality_report.py` 49/49 (the widget's log, band ±5/±6/±7,
  app labels, separate calibration, its crashes, a widget pull through `main`). The installer's
  Done screen re-captured. Not run: a kit build with the VA4 (needs a clean merged commit), and a
  pull from a real VA4.
