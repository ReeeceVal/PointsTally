# Device support beyond the Vivoactive 5

A report on how far PointTally can reach across Garmin's watches, what each kind of watch can and
can't do for us, and how to widen support without owning every model. It feeds ROADMAP #022
(device breadth) and #021 (store publication). Like [PLATFORM.md](PLATFORM.md), it records facts
and where they came from. The choices made on the back of it go into
[DECISIONS.md](DECISIONS.md) once agreed.

Researched on 2026-10-11 against the SDK device files in CI's pinned
`ghcr.io/matco/connectiq-tester:v2.10.0` image, which holds **173** device definitions. Rerun it
when the SDK or that image changes (see [Appendix B](#appendix-b-how-this-was-produced)).

**Source key**, as in PLATFORM.md. `device file`: the SDK's `compiler.json`, `simulator.json` and
`*.api.debug.xml` for that device. `built`: compiled here with `monkeyc -l 3` from this repo's
code. `sim`: launched headless in that image's simulator. `forum`: developer forum, not verified
by us. `measured`: on the VA5, from earlier items.

**25 Dec:** Weekly Points (`apps/weekly`) now covers the first target below: 69 of the 72 watches on
API 5 and later. The three with 32 KB budgets (`instincte40mm`, `instincte45mm`,
`instinct3solar45mm`) stop with a system error as it starts, so they are left out. `sim`: see
[022-many-watches](features/022-many-watches.md).

## The short answer

1. **Every watch on Connect IQ API 5.x or 6.x (72 device IDs) already compiles both apps
   unchanged.** These are the watches from roughly 2021–22 onwards: fenix 7 / 8 / 9 / E, epix 2
   (Pro), Forerunner 165 / 170 / 255 / 265 / 570 / 955 / 965 / 970 / 70, Venu 2 / 3 / 4 / X1 /
   Sq 2, vivoactive 5 / 6, Instinct 3 / Crossover AMOLED / E, Enduro 3, MARQ Gen 2, and others.
   69 of them have the same 64 KB glance and background budgets as the VA5, and every one of
   those has the APIs the product rests on. **That's the first target.** It costs layout and
   input work, not architecture.
2. **API 3.x watches (fenix 6, Forerunner 245 / 745 / 945 / 55, Instinct 2, MARQ Gen 1,
   Venu 1, vivoactive 4, …) don't build today.** Our rule code passes 12 arguments to one
   constructor, and the API 3 VM allows 9. That's a small fix. Behind it are two real ones:
   their **32 KB glance and background budgets**, which our code overflows in the simulator,
   and the fact that on API 3 **only a `widget` can have a glance**. Doable, but it's a separate
   project. **Second target, if the audience justifies it.**
3. **Some watches can never run the product.** Anything below API 3.3 has no
   `getUserActivityHistory`, so it can't rebuild sessions: fenix 5 (non-Plus), Forerunner 645 /
   935, vivoactive 3. API 1.x and 2.x watches are out entirely. So are Edge bike computers and
   handhelds (no wrist HR history and no step history).
4. **Most platform behaviour we rely on was measured on the VA5 only.** The SDK confirms that the
   APIs *exist* on other watches, but not that they *behave* the same way (history order and
   length, HR retention, wake timing). The rebuild is designed to fail safe (unknown HR is `+?`,
   never 0), and the journal already records what it saw. So the cheapest check is
   **instrumented users, not more watches on your desk**: one extra physical watch of a
   different class, plus the simulator for everything visual.

## How the landscape splits

145 of the 173 definitions are watches; the rest are Edge, handhelds and similar. By API level:
72 on 5.x or 6.x, 58 on 3.x, 15 on 1.x or 2.x.

| Tier | Which watches | IDs | What it takes |
|---|---|---|---|
| **A: ready** | API 5.x / 6.x with 64 KB glance and background: fenix 7 / 7 Pro / 8 / 9 / E, epix 2 / Pro, Forerunner 165 / 170 / 255 / 265 / 570 / 955 / 965 / 970 / 70, Venu 2 / 3 / 4 / X1 / Sq 2, vivoactive 5 / 6, Instinct 3 AMOLED, Instinct Crossover AMOLED, Enduro 3, MARQ Gen 2, D2 Air X10 / Mach 1 / Mach 2, Descent G2 / Mk3, Approach S50 / S70 | 69 | Product list, layouts per screen, button-only input, smaller chunks on two models. **Builds today** (built, all 72). Launches cleanly on a sample: Forerunner 255 / 970, fenix 8, Venu X1, Instinct 3 AMOLED, VA5 (sim). |
| **B: low-memory modern** | API 6.0 with 32 KB glance and background: Instinct 3 Solar 45 mm, Instinct E 40 / 45 mm | 3 | Same as A, plus the 32 KB diet from tier C. 1-bit screens. |
| **C: API 3.x with glances** | fenix 6 family, Forerunner 245 / 245 M / 745 / 945 / 945 LTE / 55, Instinct 2 / 2S / 2X / Crossover, MARQ Gen 1, Enduro, Descent Mk2 / G1 | 27 | The 9-argument fix, the glance app built as a `widget`, the glance and background under 32 KB, and the field under 32 KB on many. |
| **D: API 3.x without glances** | vivoactive 4 / 4S, Venu / Venu Sq, fenix 5 Plus, Legacy editions | ~12 that have history | Runs as a full-screen widget, with no glance. Not as low value as first thought: on these watches the widget list *is* where a glance would be (see [the vívoactive 4 note](#vívoactive-4-revisited-28-oct)). |
| **E: can't rebuild** | No `getUserActivityHistory`: fenix 5 / 5S / 5X / Chronos, Forerunner 645 / 935, vivoactive 3 family, D2 Charlie / Delta, Venu D, Descent Mk1, Approach S62, D2 Air | 19 | Not supportable. The field alone could run on some, but the field isn't the product (D-032). |
| **Out** | API 1.x and 2.x, Edge, handhelds | — | — |

Garmin doesn't publish per-model sales or the Connect IQ install base, so "how widely
available" can only be answered by generation. Tier A is every mainstream model Garmin has
launched in the last four years or so. Tiers C and D are the 2019–2021 generation, which still
has a large installed base but no longer gets new Connect IQ API levels. Garmin has stopped
moving those watches forward (the fenix 6 and Forerunner 245 / 945 stay on API 3.x), so support
for them never gets easier.

## What the product needs from a watch

| Need | API | Watches that have it (of 145) | Notes |
|---|---|---|---|
| Activity history (start, duration, sport) | `UserProfile.getUserActivityHistory`, 3.3 | 111 | The hard floor: no history, no rebuild. |
| Activity-completed wake | `Background.registerForActivityCompletedEvent`, 3.0.10 | 128 | Every tier A–D watch. |
| HR history | `SensorHistory.getHeartRateHistory`, 2.1 | 132 | Interval and depth vary (below). |
| Steps today and the past days | `ActivityMonitor.getInfo` / `getHistory` | 145 | Universal. |
| A glance on a device app | API 4.0+ super apps (`getGlanceView`) | 72 | API 3: only `widget`s get glances (below). |
| On-watch settings for the field | `getSettingsView`, 3.2 | all of tiers A–C | Store installs also get phone settings, which sideloads didn't. |
| Notifications (#020) | `Notifications.showNotification`, 5.1 | 66 | Not Venu 2 / 2 Plus / 2S, Venu Sq 2, D2 Air X10 (API 5.0), nor any API 3. |

Source: device file (`*.api.debug.xml`, per device). Presence only, not behaviour.

## Findings in detail

### 1. API 3 compiles fail on a 9-argument limit

The tier A watches all build unchanged (built). On every API 3.x watch tried (fenix 6 / 6 Pro,
Forerunner 245 / 245 M / 745 / 945 / 55, Instinct 2 / 2X, Venu, vivoactive 4), both apps fail
with the same error:

```text
ERROR: fenix6: shared/source/Classifier.mc:70: Too many arguments passed to method 'initialize'. Only 9 arguments are allowed.
```

`Schema.initialize` takes 12 arguments. In a scratch copy, moving the last three to fields set
after construction (as `stepTiers` already is) made **every** API 3 target compile, field and
glance app alike, with no other error. A small, mechanical change to `PointsConfig` and
`Classifier`, covered by the existing tests. It doesn't touch any rule value.

### 2. Memory is the real wall below tier A

Budgets from the device files (KB):

| | Field | Glance | Background | Device app | Widget (API 3) |
|---|---|---|---|---|---|
| VA5 and most of tier A | 256 | 64 | 64 | 768 | — |
| fenix 8 / 9 / E, Forerunner 970, Enduro 3, Instinct 3 AMOLED, D2 Mach 2 | **128** | 64 | 64 | 768 | — |
| Instinct 3 Solar, Instinct E | **32** | **32** | **32** | 128 | — |
| fenix 6 Pro / 6X Pro, Forerunner 945 / 745, MARQ Gen 1 | 128 | **32** | 32–64 | 1,280 | 1,024 |
| fenix 6 / 6S, Forerunner 245 / 55, Instinct 2 | **32** | **32** | **32** | 96–128 | **64** |

What we use (sim, measured):

- **Glance peak 30.2 KB, background peak 28.5 KB**: the `HEALTH` line from a headless launch
  on the Instinct 3 AMOLED. On the VA5 the system reports **59.9 of 64 KB** usable in the glance,
  so a 32 KB scope leaves roughly 28 KB. **Both overflow.** On the fenix 6 Pro, Instinct 2 and
  Instinct 3 Solar the simulator stops with `Out Of Memory Error / Failed loading application`
  right after the glance's first lines. The background rebuild in the simulator had no activity
  history to walk, so the real background peak is higher still.
- **The field at 32 KB** crashes on launch (fenix 6, Instinct 3 Solar: `Out Of Memory Error`). At
  128 KB (fenix 6 Pro, fenix 8, Forerunner 970) it launches. The #033 cut-down shrinks it, but
  32 KB is a different class of program: fewer rows, no HR scale, probably no speed countdown.
- **The full-screen app** measured 43–66 KB on the VA5 (#016, #029). That fits 768 KB easily,
  but not a 64 KB API 3 widget, and only just 96–128 KB.

Getting under 32 KB would mean `(:glance)` / `(:background)` code split even more finely, the
journal (6 KB in Storage) trimmed, and per-device code paths. The jungle's tools for this are
per-device `sourcePath` and `excludeAnnotations`, for example
`fenix6.excludeAnnotations = $(fenix6.excludeAnnotations);big_memory`. It works, but every split
is a second code path to test on a watch we don't own.

### 3. On API 3, only a `widget` gets a glance

From API 4.0 a device app with `getGlanceView()` is a "super app": it sits in the glance list and
opens full screen (docs, PLATFORM.md). On API 3.x watches a `watch-app` never appears in the
glance list. Only a `widget` does, on the watches that have glances at all (tier C; not
vivoactive 4 or Venu 1, which have full-screen widgets only).

The forum reports that a manifest of type `widget` is **built as a device app on API 4+
watches**, so one manifest can serve both (forum). Checked here: the glance app with
`type="widget"` builds for the VA5, Forerunner 255, fenix 6 Pro and Venu (built). Behaviour on
the watch is unverified. A widget on API 3 also times out back to the watch face after a while,
which affects the question and manual-entry flows (forum).

**Timing matters:** the app type is part of the store listing. Decide it **before the first
publish (#021)**. Whether the store lets a published app ID change type is
unverified, so treat it as risky and decide while it's free.

### 4. Heart-rate history differs in interval and depth

The rebuild's accuracy rests on `SensorHistory` (D-025, D-033, D-036). From each device's
`simulator.json`:

| Interval, depth | Watches |
|---|---|
| 60 s, 48 h | vivoactive 5, Venu 2 / 2 Plus / 2S / 3 / 3S / Sq 2, D2 Air X10, Approach S50 |
| 60 s, 6 h | Every other tier A and B watch, and most of tier C |
| **120 s**, 4–6 h | Forerunner 245 / 245 M / 745, Venu 1, vivoactive 4, Legacy editions, fenix 5 family |

The VA5 figure matches what #027 measured (60 s, more than 12 h kept), which gives these files
some credibility. They are still simulator settings, not a firmware guarantee. Three
consequences:

- **6 h is enough** when the activity-completed wake fires (4 s after the activity on the VA5).
  It isn't enough when a wake is missed and catch-up comes more than 6 h later, or after a
  restart (the history only goes back to the last power cycle). Then those sessions become
  unknown (`+?`). Not wrong, but more of them to confirm by hand. It also argues for keeping
  temporal catch-up wakes frequent while a job is pending, which costs battery on watches whose
  owners care about battery.
- **120 s sampling halves the samples**, so the D-036 band, calibrated on 60 s VA5 data, is too
  narrow there. A wider band per sample interval is a rules-plus-measurement job for #032, and
  another reason tier C is its own project.
- **A rebuilt average from other watches is still unchecked against FIT files.** The 60 s
  sampling looks the same across tier A, but the optical sensor differs between generations,
  which may shift the error. #032's quality report is the instrument for this.

### 5. The watchdog budget is halved on some watches

`watchdogCount` is **240,000** on the VA5 and most of tier A, and **120,000** on the
Forerunner 255 / 255S (non-music) and many API 3 watches (fenix 6 / 6S, Forerunner 245 / 55,
Instinct 2; device file). #027 measured the
watchdog killing a probe at about 700 HR samples on the VA5, which is why `HrHistory` reads at
most 500 a wake. At half the budget, 500 is likely too many. The rebuild already retries a
killed chunk at half size, so it would recover, but each such session costs a crash, and a
journal full of them. **Fix:** a per-device chunk size (jungle constant or a `has`-style check),
not a smaller global one that slows the VA5.

### 6. Screens: 13 shapes and sizes, three display technologies

Tier A alone spans round 218 to 466 px, rectangular 320×360 (Venu Sq 2) and 448×486 (Venu X1),
and semi-octagon 166–176 px (Instinct E / 3 Solar). The glance content area ranges from
**140×79** (Forerunner 255S) to **359×130** (fenix 9 Pro 51 mm), against the VA5's 260×141.

- **Layout.** Our views already lay out in percentages of `dc.getWidth()` / `getHeight()`
  (`DayView`, `TallyGlance`, `WeekView`). That's the right base, but text widths don't scale
  with it: the system fonts differ per device. #016 already found the glance text running off
  the round edge on the VA5. Every family needs a look in the simulator. Rectangular screens
  waste the ring layout, and semi-octagon ones have a sub-screen and a cut corner.
- **MIP colour (8-bit, 64 colours):** fenix 6 / 7 / 8 Solar / 9 Pro Solar, Forerunner 255 / 955,
  Enduro 3, and most of tier C. Our dark tones (`0x222222`, `0x2A2A2A` tracks, `0x8A6400`
  pending) get snapped to the nearest palette colour, which can turn a track black (invisible)
  or a dim colour bright. Pick colours from the 64-colour palette, or test on a MIP model.
- **1-bit screens:** Instinct 2, Instinct 3 Solar, Instinct E. Colour carries nothing.
  #016's rule that "colour is never the only signal" (amber tentative vs white firm) matters
  most here.
- **Glances that don't update live:** on API 3 watches the glance is drawn and then left static
  (`liveUpdates: false`, device file), so the live steps in the glance freeze until it is
  reopened. All tier A watches update live.
- **AMOLED:** only watch faces have burn-in rules, so no extra work for us there.

### 7. Input: many watches have no touchscreen

The VA5 is a touch watch with three buttons. **Button-only in tier A:** Forerunner 255 family
(all four), Instinct 3 AMOLED / Solar, Instinct Crossover AMOLED, Instinct E. All of tier C is
button-only too. Five buttons is the norm there (Up, Down, Start, Back, Light).

Our delegates already handle buttons: `onSelect`, `onNextPage` / `onPreviousPage` and `Menu2`
menus and Pickers all map to buttons through `BehaviorDelegate`. What's untested is the *feel*,
for example whether "swipe for past weeks" still reads naturally as Up / Down, and whether any
`onTap` path has no button twin. A button-only pass in the simulator (Forerunner 255, Instinct 3
AMOLED) covers it.

### 8. The data field on other watches

- **Field memory**: 256 KB on most of tier A, **128 KB** on the fenix 8 / 9 / E, Forerunner 970,
  Enduro 3 and Instinct 3 AMOLED, and **32 KB** on the Instinct 3 Solar / E and much of tier C.
  The #033 cut-down should target 128 KB as the norm, with a decided answer for 32 KB (a minimal
  variant, or no field on those watches).
- **Profiles that can't take a Connect IQ field** (Soccer on the VA5, PLATFORM.md) differ by
  watch and firmware. #010 can't hard-code a list. It has to detect, or speak generally.
- **Connect IQ field slots per activity** are limited, and the limit varies by watch
  (unverified). Users with other Connect IQ fields may have no room. Another reason the glance app,
  not the field, is the product.
- **Field layouts:** each watch offers different field sizes and positions. `FieldDisplay`
  already sheds rows by size and guesses its position from the obscurity flags, but that was
  tuned on one screen. The simulator's data-field layout picker shows each case.

### 9. Behaviour we have only seen on the VA5

These PLATFORM.md rows are `measured` on one watch, and are the likeliest to differ elsewhere.
None can be settled from the SDK:

- `getUserActivityHistory` order (oldest first on the VA5) and length (25+ entries). The code
  already walks the whole iterator and keeps the newest, so it is order-agnostic. **Keep it so.**
- Whether history `duration` is timer or elapsed time on other firmware.
- How quickly `onActivityCompleted` fires, and whether it fires for every profile.
- Whether `ActivityMonitor` daily steps match the programme's count (#018, #008).
- Background `println` never reaching the log file (worked around by `Journal`, so it no longer
  matters which way it goes).

The design copes when these go wrong: an unrebuildable session is `+?`, not 0 (VISION principle
5). So these are **monitoring** questions for #032, not blockers.

### 10. Store and distribution

- The store offers an app only to the products in its manifest. Each added product is a
  promise: it should have had at least a simulator look.
- **Store installs get phone settings** through Garmin Connect, which sideloaded builds never had.
  Settings work on more watches than the on-watch menus alone suggest, so those menus can stay
  simple.
- New watches only appear after an SDK device update and a re-upload. Plan a periodic "add new
  devices" release, which is a manifest edit plus a simulator pass once the CI matrix (below)
  exists.

## What we can learn without a watch

| Question | Without a watch? | How |
|---|---|---|
| Does it compile (API presence, argument limits, type checks)? | **Yes** | `monkeyc` per product in CI. |
| Does it fit in memory at launch? | **Mostly** | Headless simulator launch, then read the `HEALTH` peaks (done here in the CI image). |
| Does it fit while rebuilding a long session? | Partly | Simulator FIT playback plus the `killAfter` test hooks. The real history depth isn't simulated. |
| Does it look right? | **Yes** | Simulator, one screenshot per screen family. |
| Do buttons work? | **Yes** | Simulator button presses on a button-only device. |
| Is the rebuilt HR accurate on that watch? | No | FIT files from that watch through #032's report. |
| History order, length, wake timing, profile coverage | No | The journal's `RECON` / `HEALTH` lines from a user of that watch. |

## Recommended approach

1. **Decide the support floor now: tier A (API ≥ 5.0, 64 KB glance and background) for v1.**
   It is the newest four or so years of watches, it already builds, and all the risky platform
   behaviour has one shape across it. Record it as a decision (supersede nothing: it's new).
2. **Make the code device-honest before adding devices**, all small:
   - the 9-argument fix (cheap, and keeps the API 3 door open);
   - a per-device HR chunk size for 120 k-watchdog watches;
   - colours checked against the MIP palette.
3. **Add a CI device matrix** (an extension of #013): build both apps for every product in the
   manifests, and launch each headless to read the `HEALTH` glance and background peaks against
   a threshold. This report's build and launch runs are the prototype; the image already has
   everything needed. Compile and memory regressions then show up per PR, not per wrist.
4. **Do one simulator layout pass per screen family**, using a representative set rather than
   all 69: round 218 / 240 / 260 / 280 (MIP), round 360 / 390 / 416 / 454 (AMOLED), rectangle
   320×360 and 448×486, semi-octagon 176. That's about 11 looks, and each family covers several
   models.
5. **Get one second physical watch of a different class, if any.** The biggest unknowns
   relative to the VA5 are MIP, buttons and the 6 h HR history: a **Forerunner 255** (also
   halved watchdog) or **fenix 7** covers the most at once. Better still and free: a colleague
   in the programme with one of those, running a sideloaded build and handing over their log
   pull.
6. **Ship tier A through the store (#021), then decide on tier C with evidence:** which
   watches users ask for. If fenix 6 / Forerunner 245 / Instinct 2
   demand is real, tier C becomes its own roadmap item: widget type (decide before #021, see
   finding 3), the 32 KB diet, a minimal field, a wider band for 120 s sampling.
7. **Never claim tiers D and E.** No glance on D, no history on E.

## vívoactive 4 revisited (28 Oct)

Tier D was written off above because it has no glance. On the vívoactive 4 / 4S the widgets the
user swipes through (steps, calories, …) fill the glance's role, so a widget build is a real
product there. Roadmap #052.

- **APIs** (device file): `getUserActivityHistory`, the activity-completed and steps events,
  temporal events, `getHeartRateHistory`, `ActivityMonitor.getHistory`, `Menu2`, `CustomMenu`,
  `Picker`, `Confirmation` and `requestApplicationWake` are all there. `Notifications`,
  `showToast` and `getGlanceView` are not.
- **Memory** (device file): widget 512 KB, background **64 KB** (the VA5's figure, unlike tier C),
  field 32 KB. Watchdog 240k, as on the VA5.
- **HR history** (device file): 120 s interval, 180 samples (6 h).
- **Built:** a scratch copy of the glance app with `type="widget"` compiled for `vivoactive4`
  and `vivoactive4s` after three changes: `Schema.initialize` cut to 9 arguments (three more values set
  after construction), the `Notifications` permission removed, and the `showNotification` call
  left out. **A widget manifest that asks for `Notifications` is rejected for API 3 products**,
  though the VA5 accepts it, so one manifest can't serve both with step alerts intact. Not yet
  launched in the simulator or worn.

## Open questions for you

1. **Floor:** is tier A only (API ≥ 5.0) right for the first store release, or is there a
   specific older watch (fenix 6? Forerunner 245? Instinct 2?) you already know programme
   members wear?
2. **App type:** if tier C might ever happen, should the glance app become a `widget` in its
   manifest before the first publish, while that's still free? That needs one wear check on
   the VA5 to confirm it behaves the same.
3. **The field on small watches:** for 32 KB watches (Instinct 3 Solar, Instinct E), a minimal
   field or none?
4. **A second watch:** can you borrow a Forerunner 255 / fenix 7-class (MIP, buttons) watch or
   recruit someone in the programme who has one?

## Appendix A: device matrix

Every watch on API 3.0 or later in the SDK's device files (tiers A to E). Columns: API level (the
SDK's device group), screen family and technology, touch, memory budgets in KB (field / glance /
background / device app, plus the widget budget on API 3), HR history interval and depth, glance
content area in px ("static" = no live updates), the watchdog instruction budget, and whether
`getUserActivityHistory` and the activity-completed event exist. Source: device file.

| Device ID | Name | API | Screen | Touch | Memory KB: field / glance / bg / app (widget) | HR history | Glance area | Watchdog | Activity history | Done event |
|---|---|---|---|---|---|---|---|---|---|---|
| `d2mach2pro` | D2 Mach 2 Pro | 6.0 | round 454x454 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 349x130 | 240k | yes | yes |
| `enduro3` | Enduro 3 | 6.0 | round 280x280 MIP | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 217x88 | 240k | yes | yes |
| `fenix843mm` | fēnix 8 43mm | 6.0 | round 416x416 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 325x122 | 240k | yes | yes |
| `fenix847mm` | fēnix 8 47mm / 51mm / tactix 8 47mm / 51mm / quatix 8 47mm / 51mm | 6.0 | round 454x454 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 349x130 | 240k | yes | yes |
| `fenix8pro47mm` | fēnix 8 Pro 47mm / 51mm / MicroLED / quatix 8 Pro 47mm / 51mm | 6.0 | round 454x454 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 349x130 | 240k | yes | yes |
| `fenix8solar47mm` | fēnix 8 Solar 47mm | 6.0 | round 260x260 MIP | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 198x81 | 240k | yes | yes |
| `fenix8solar51mm` | fēnix 8 Solar 51mm / tactix 8 Solar 51mm | 6.0 | round 280x280 MIP | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 217x88 | 240k | yes | yes |
| `fenix943mm` | fēnix 9 43mm | 6.0 | round 416x416 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 320x120 | 240k | yes | yes |
| `fenix947mm` | fēnix 9 47mm / 51mm | 6.0 | round 454x454 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 349x130 | 240k | yes | yes |
| `fenix9pro43mm` | fēnix 9 Pro 43mm | 6.0 | round 416x416 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 320x130 | 240k | yes | yes |
| `fenix9pro47mm` | fēnix 9 Pro 47mm | 6.0 | round 454x454 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 349x130 | 240k | yes | yes |
| `fenix9pro51mm` | fēnix 9 Pro 51mm | 6.0 | round 466x466 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 359x130 | 240k | yes | yes |
| `fenix9prosolar47mm` | fēnix 9 Pro Solar 47mm | 6.0 | round 260x260 MIP | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 199x81 | 240k | yes | yes |
| `fenix9prosolar51mm` | fēnix 9 Pro Solar 51mm | 6.0 | round 280x280 MIP | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 216x88 | 240k | yes | yes |
| `fenixe` | fēnix E | 6.0 | round 416x416 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 325x122 | 240k | yes | yes |
| `fr170` | Forerunner 170 | 6.0 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 257x125 | 240k | yes | yes |
| `fr170m` | Forerunner 170 Music | 6.0 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 257x125 | 240k | yes | yes |
| `fr57042mm` | Forerunner 570 42mm | 6.0 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 257x113 | 240k | yes | yes |
| `fr57047mm` | Forerunner 570 47mm | 6.0 | round 454x454 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 299x130 | 240k | yes | yes |
| `fr70` | Forerunner 70 | 6.0 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 257x125 | 240k | yes | yes |
| `fr970` | Forerunner 970 | 6.0 | round 454x454 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 299x130 | 240k | yes | yes |
| `instinct3amoled45mm` | Instinct 3 AMOLED 45mm | 6.0 | round 390x390 AMOLED | no | 128 / 64 / 64 / 768 | 60 s, 6 h | 320x99 | 240k | yes | yes |
| `instinct3amoled50mm` | Instinct 3 AMOLED 50mm | 6.0 | round 416x416 AMOLED | no | 128 / 64 / 64 / 768 | 60 s, 6 h | 346x106 | 240k | yes | yes |
| `instinct3solar45mm` | Instinct 3 Solar 45mm / 50mm | 6.0 | semioctagon 176x176 MIP 1-bit | no | 32 / 32 / 32 / 128 | 60 s, 6 h | 164x61 | 240k | yes | yes |
| `instinctcrossoveramoled` | Instinct Crossover AMOLED | 6.0 | round 390x390 AMOLED | no | 128 / 64 / 64 / 768 | 60 s, 6 h | 340x92 | 240k | yes | yes |
| `instincte40mm` | Instinct E 40mm | 6.0 | semioctagon 166x166 MIP 1-bit | no | 32 / 32 / 32 / 128 | 60 s, 6 h | 154x61 | 240k | yes | yes |
| `instincte45mm` | Instinct E 45mm | 6.0 | semioctagon 176x176 MIP 1-bit | no | 32 / 32 / 32 / 128 | 60 s, 6 h | 164x61 | 240k | yes | yes |
| `venu441mm` | Venu 4 41mm | 6.0 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 274x128 | 240k | yes | yes |
| `venu445mm` | Venu 4 45mm / D2 Air X15 | 6.0 | round 454x454 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 318x150 | 240k | yes | yes |
| `venux1` | Venu X1 | 6.0 | rectangle 448x486 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 314x150 | 240k | yes | yes |
| `vivoactive6` | vívoactive 6 | 6.0 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 274x146 | 240k | yes | yes |
| `d2mach1` | D2 Mach 1 | 5.2 | round 416x416 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 274x103 | 240k | yes | yes |
| `d2mach2` | D2 Mach 2 | 5.2 | round 454x454 AMOLED | yes | 128 / 64 / 64 / 768 | 60 s, 6 h | 349x130 | 240k | yes | yes |
| `epix2` | epix (Gen 2) / quatix 7 Sapphire | 5.2 | round 416x416 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 274x103 | 240k | yes | yes |
| `epix2pro42mm` | epix Pro (Gen 2) 42mm | 5.2 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 248x103 | 240k | yes | yes |
| `epix2pro47mm` | epix Pro (Gen 2) 47mm / quatix 7 Pro | 5.2 | round 416x416 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 274x103 | 240k | yes | yes |
| `epix2pro51mm` | epix Pro (Gen 2) 51mm / D2 Mach 1 Pro / tactix 7 – AMOLED Edition | 5.2 | round 454x454 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 312x103 | 240k | yes | yes |
| `fenix7` | fēnix 7 / quatix 7 | 5.2 | round 260x260 MIP | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 171x63 | 240k | yes | yes |
| `fenix7pro` | fēnix 7 Pro | 5.2 | round 260x260 MIP | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 171x63 | 240k | yes | yes |
| `fenix7pronowifi` | fēnix 7 Pro - Solar Edition (no Wi-Fi) | 5.2 | round 260x260 MIP | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 171x63 | 240k | yes | yes |
| `fenix7s` | fēnix 7S | 5.2 | round 240x240 MIP | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 151x63 | 240k | yes | yes |
| `fenix7spro` | fēnix 7S Pro | 5.2 | round 240x240 MIP | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 151x63 | 240k | yes | yes |
| `fenix7x` | fēnix 7X / tactix 7 / quatix 7X Solar / Enduro 2 | 5.2 | round 280x280 MIP | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 191x63 | 240k | yes | yes |
| `fenix7xpro` | fēnix 7X Pro | 5.2 | round 280x280 MIP | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 191x63 | 240k | yes | yes |
| `fenix7xpronowifi` | fēnix 7X Pro - Solar Edition (no Wi-Fi) | 5.2 | round 280x280 MIP | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 191x63 | 240k | yes | yes |
| `fr165` | Forerunner 165 | 5.2 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 261x124 | 240k | yes | yes |
| `fr165m` | Forerunner 165 Music | 5.2 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 261x124 | 240k | yes | yes |
| `fr255` | Forerunner 255 | 5.2 | round 260x260 MIP | no | 256 / 64 / 64 / 512 | 60 s, 6 h | 176x93 | 120k | yes | yes |
| `fr255m` | Forerunner 255 Music | 5.2 | round 260x260 MIP | no | 256 / 64 / 64 / 768 | 60 s, 6 h | 176x93 | 240k | yes | yes |
| `fr255s` | Forerunner 255s | 5.2 | round 218x218 MIP | no | 256 / 64 / 64 / 512 | 60 s, 6 h | 140x79 | 120k | yes | yes |
| `fr255sm` | Forerunner 255s Music | 5.2 | round 218x218 MIP | no | 256 / 64 / 64 / 768 | 60 s, 6 h | 140x79 | 240k | yes | yes |
| `fr265` | Forerunner 265 | 5.2 | round 416x416 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 275x120 | 240k | yes | yes |
| `fr265s` | Forerunner 265s | 5.2 | round 360x360 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 240x104 | 240k | yes | yes |
| `fr955` | Forerunner 955 / Solar | 5.2 | round 260x260 MIP | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 176x93 | 240k | yes | yes |
| `fr965` | Forerunner 965 | 5.2 | round 454x454 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 299x148 | 240k | yes | yes |
| `marq2` | MARQ (Gen 2) Athlete / Adventurer / Captain / Golfer / Carbon Edition / Commander - Carbon Edition | 5.2 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 248x103 | 240k | yes | yes |
| `marq2aviator` | MARQ (Gen 2) Aviator | 5.2 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 248x103 | 240k | yes | yes |
| `venu3` | Venu 3 | 5.2 | round 454x454 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 48 h | 303x164 | 240k | yes | yes |
| `venu3s` | Venu 3S | 5.2 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 48 h | 260x141 | 240k | yes | yes |
| `vivoactive5` | vívoactive 5 | 5.2 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 48 h | 260x141 | 240k | yes | yes |
| `approachs50` | Approach S50 | 5.1 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 48 h | 260x141 | 240k | yes | yes |
| `approachs7042mm` | Approach S70 42mm | 5.1 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 248x103 | 240k | yes | yes |
| `approachs7047mm` | Approach S70 47mm | 5.1 | round 454x454 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 274x103 | 240k | yes | yes |
| `descentg2` | Descent G2 | 5.1 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 248x103 | 240k | yes | yes |
| `descentmk343mm` | Descent Mk3 43mm / Mk3i 43mm | 5.1 | round 390x390 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 248x103 | 240k | yes | yes |
| `descentmk351mm` | Descent Mk3i 51mm | 5.1 | round 454x454 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 6 h | 312x103 | 240k | yes | yes |
| `d2airx10` | D2 Air X10 | 5.0 | round 416x416 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 48 h | 288x133 | 240k | yes | yes |
| `venu2` | Venu 2 | 5.0 | round 416x416 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 48 h | 288x133 | 240k | yes | yes |
| `venu2plus` | Venu 2 Plus | 5.0 | round 416x416 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 48 h | 288x133 | 240k | yes | yes |
| `venu2s` | Venu 2S | 5.0 | round 360x360 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 48 h | 249x115 | 240k | yes | yes |
| `venusq2` | Venu Sq 2 | 5.0 | rectangle 320x360 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 48 h | 254x114 | 240k | yes | yes |
| `venusq2m` | Venu Sq 2 Music | 5.0 | rectangle 320x360 AMOLED | yes | 256 / 64 / 64 / 768 | 60 s, 48 h | 254x114 | 240k | yes | yes |
| `descentg1` | Descent G1 / G1 Solar | 3.4 | semioctagon 176x176 MIP 1-bit | no | 32 / 32 / 32 / 96 (64) | 60 s, 6 h | 164x62 (static) | 120k | yes | yes |
| `descentmk2` | Descent Mk2 / Mk2i | 3.4 | round 280x280 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 191x63 | 240k | yes | yes |
| `descentmk2s` | Descent Mk2 S | 3.4 | round 240x240 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 151x63 | 240k | yes | yes |
| `enduro` | Enduro | 3.4 | round 280x280 MIP | no | 32 / 32 / 32 / 128 (64) | 60 s, 6 h | 191x63 (static) | 120k | yes | yes |
| `fenix6` | fēnix 6 / 6 Solar / 6 Dual Power | 3.4 | round 260x260 MIP | no | 32 / 32 / 32 / 128 (64) | 60 s, 6 h | 176x93 (static) | 120k | yes | yes |
| `fenix6pro` | fēnix 6 Pro / 6 Sapphire / 6 Pro Solar / 6 Pro Dual Power / quatix 6 | 3.4 | round 260x260 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 176x93 | 240k | yes | yes |
| `fenix6s` | fēnix 6S / 6S Solar / 6S Dual Power | 3.4 | round 240x240 MIP | no | 32 / 32 / 32 / 128 (64) | 60 s, 6 h | 151x63 (static) | 120k | yes | yes |
| `fenix6spro` | fēnix 6S Pro / 6S Sapphire / 6S Pro Solar / 6S Pro Dual Power | 3.4 | round 240x240 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 151x63 | 240k | yes | yes |
| `fenix6xpro` | fēnix 6X Pro / 6X Sapphire / 6X Pro Solar / tactix Delta Sapphire / Delta Solar / Delta Solar - Ballistics Edition / quatix 6X / 6X Solar / 6X Dual Power | 3.4 | round 280x280 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 191x63 | 240k | yes | yes |
| `fr55` | Forerunner 55 | 3.4 | round 208x208 MIP | no | 32 / 32 / 32 / 128 (64) | 60 s, 6 h | 144x75 (static) | 120k | yes | yes |
| `fr945lte` | Forerunner 945 LTE | 3.4 | round 240x240 MIP | no | 128 / 32 / 64 / 1280 (1024) | 60 s, 6 h | 161x83 | 240k | yes | yes |
| `instinct2` | Instinct 2 / Solar / Dual Power / dēzl Edition | 3.4 | semioctagon 176x176 MIP 1-bit | no | 32 / 32 / 32 / 96 (64) | 60 s, 6 h | 164x62 (static) | 120k | yes | yes |
| `instinct2s` | Instinct 2S / Solar / Dual Power | 3.4 | semioctagon 163x156 MIP 1-bit | no | 32 / 32 / 32 / 96 (64) | 60 s, 6 h | 144x62 (static) | 120k | yes | yes |
| `instinct2x` | Instinct 2X Solar | 3.4 | semioctagon 176x176 MIP 1-bit | no | 32 / 32 / 32 / 96 (64) | 60 s, 6 h | 164x62 (static) | 120k | yes | yes |
| `instinctcrossover` | Instinct Crossover | 3.4 | semioctagon 176x176 MIP 1-bit | no | 32 / 32 / 32 / 96 (64) | 60 s, 6 h | 110x60 (static) | 120k | yes | yes |
| `marqadventurer` | MARQ Adventurer | 3.4 | round 240x240 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 151x63 (static) | 240k | yes | yes |
| `marqathlete` | MARQ Athlete | 3.4 | round 240x240 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 151x63 (static) | 240k | yes | yes |
| `marqaviator` | MARQ Aviator | 3.4 | round 240x240 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 151x63 (static) | 240k | yes | yes |
| `marqcaptain` | MARQ Captain / MARQ Captain: American Magic Edition | 3.4 | round 240x240 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 151x63 (static) | 240k | yes | yes |
| `marqcommander` | MARQ Commander | 3.4 | round 240x240 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 151x63 (static) | 240k | yes | yes |
| `marqdriver` | MARQ Driver | 3.4 | round 240x240 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 151x63 (static) | 240k | yes | yes |
| `marqexpedition` | MARQ Expedition | 3.4 | round 240x240 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 151x63 (static) | 240k | yes | yes |
| `marqgolfer` | MARQ Golfer | 3.4 | round 240x240 MIP | no | 128 / 32 / 32 / 1280 (1024) | 60 s, 6 h | 151x63 (static) | 240k | yes | yes |
| `fenix5plus` | fēnix 5 Plus | 3.3 | round 240x240 MIP | no | 128 / – / 32 / 1280 (1024) | 60 s, 6 h | – | 240k | yes | yes |
| `fenix5splus` | fēnix 5S Plus | 3.3 | round 240x240 MIP | no | 128 / – / 32 / 1280 (1024) | 60 s, 6 h | – | 240k | yes | yes |
| `fenix5xplus` | fēnix 5X Plus | 3.3 | round 240x240 MIP | no | 128 / – / 32 / 1280 (1024) | 60 s, 6 h | – | 240k | yes | yes |
| `fr245` | Forerunner 245 | 3.3 | round 240x240 MIP | no | 32 / 32 / 32 / 128 (64) | 120 s, 4 h | 151x63 (static) | 120k | yes | yes |
| `fr245m` | Forerunner 245 Music | 3.3 | round 240x240 MIP | no | 128 / 32 / 64 / 1280 (1024) | 120 s, 4 h | 151x63 | 240k | yes | yes |
| `fr745` | Forerunner 745 | 3.3 | round 240x240 MIP | no | 128 / 32 / 64 / 1280 (1024) | 120 s, 4 h | 151x63 | 240k | yes | yes |
| `fr945` | Forerunner 945 | 3.3 | round 240x240 MIP | no | 128 / 32 / 64 / 1280 (1024) | 60 s, 6 h | 161x83 | 240k | yes | yes |
| `legacyherocaptainmarvel` | Captain Marvel | 3.3 | round 218x218 MIP | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | yes | yes |
| `legacyherofirstavenger` | First Avenger | 3.3 | round 260x260 MIP | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | yes | yes |
| `legacysagadarthvader` | Darth Vader | 3.3 | round 260x260 MIP | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | yes | yes |
| `legacysagarey` | Rey | 3.3 | round 218x218 MIP | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | yes | yes |
| `venu` | Venu | 3.3 | round 390x390 AMOLED | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | yes | yes |
| `venusq` | Venu Sq | 3.3 | rectangle 240x240 LCD | yes | 32 / – / 32 / 128 (64) | 120 s, 6 h | – | 240k | yes | yes |
| `venusqm` | Venu Sq. Music Edition | 3.3 | rectangle 240x240 LCD | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | yes | yes |
| `vivoactive4` | vívoactive 4 | 3.3 | round 260x260 MIP | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | yes | yes |
| `vivoactive4s` | vívoactive 4S | 3.3 | round 218x218 MIP | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | yes | yes |
| `d2air` | D2 Air | 3.2 | round 390x390 AMOLED | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | **no** | yes |
| `fr645m` | Forerunner 645 Music | 3.2 | round 240x240 MIP | no | 64 / – / 64 / 1024 (512) | 120 s, 4 h | – | 240k | **no** | yes |
| `venud` | Venu Mercedes-Benz Collection | 3.2 | round 390x390 AMOLED | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | **no** | yes |
| `vivoactive3m` | vívoactive 3 Music | 3.2 | round 240x240 MIP | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | **no** | yes |
| `d2delta` | D2 Delta | 3.1 | round 240x240 MIP | no | 128 / – / 32 / 1280 (1024) | 60 s, 6 h | – | 240k | **no** | yes |
| `d2deltapx` | D2 Delta PX | 3.1 | round 240x240 MIP | no | 128 / – / 32 / 1280 (1024) | 60 s, 6 h | – | 240k | **no** | yes |
| `d2deltas` | D2 Delta S | 3.1 | round 240x240 MIP | no | 128 / – / 32 / 1280 (1024) | 60 s, 6 h | – | 240k | **no** | yes |
| `descentmk1` | Descent Mk1 | 3.1 | round 240x240 MIP | no | 128 / – / 32 / 1280 (1024) | 120 s, 4 h | – | 120k | **no** | yes |
| `fenix5` | fēnix 5 / quatix 5 | 3.1 | round 240x240 MIP | no | 32 / – / 32 / 128 (64) | 120 s, 4 h | – | 120k | **no** | yes |
| `fenix5s` | fēnix 5S | 3.1 | round 218x218 MIP | no | 32 / – / 32 / 128 (64) | 120 s, 4 h | – | 120k | **no** | yes |
| `fenix5x` | fēnix 5X / tactix Charlie | 3.1 | round 240x240 MIP | no | 128 / – / 32 / 1280 (1024) | 120 s, 4 h | – | 120k | **no** | yes |
| `fenixchronos` | fēnix Chronos | 3.1 | round 218x218 MIP | no | 32 / – / 32 / 128 (64) | 120 s, 4 h | – | 120k | **no** | yes |
| `fr645` | Forerunner 645 | 3.1 | round 240x240 MIP | no | 32 / – / 32 / 128 (64) | 120 s, 4 h | – | 120k | **no** | yes |
| `fr935` | Forerunner 935 | 3.1 | round 240x240 MIP | no | 32 / – / 32 / 128 (64) | 120 s, 4 h | – | 120k | **no** | yes |
| `vivoactive3` | vívoactive 3 | 3.1 | round 240x240 MIP | yes | 32 / – / 32 / 128 (64) | 120 s, 6 h | – | 120k | **no** | yes |
| `vivoactive3mlte` | vívoactive 3 Music LTE | 3.1 | round 240x240 MIP | yes | 32 / – / 64 / 1024 (512) | 120 s, 6 h | – | 240k | **no** | yes |
| `approachs62` | Approach S62 | 3.0 | round 260x260 MIP | yes | 128 / – / 64 / 1024 (64) | 120 s, 6 h | – | 240k | **no** | yes |
| `d2charlie` | D2 Charlie | 3.0 | round 240x240 MIP | no | 128 / – / 32 / 1280 (1024) | 120 s, 6 h | – | 120k | **no** | **no** |
| `vivoactive3d` | vívoactive 3 Mercedes-Benz Collection | 3.0 | round 240x240 MIP | yes | 32 / – / 32 / 128 (64) | 120 s, 6 h | – | 120k | **no** | **no** |

## Appendix B: how this was produced

All in CI's pinned image, so anyone can rerun it on Linux with Docker:

1. `docker pull ghcr.io/matco/connectiq-tester:v2.10.0@sha256:6495…2105` (the tag and digest in
   `.github/workflows/ci.yml`). Device definitions live in `/root/.Garmin/ConnectIQ/Devices/<id>/`.
2. For each device, read `compiler.json` (`appTypes[].memoryLimit`, `deviceGroup`,
   `deviceFamily`, `displayType`, `bitsPerPixel`), `simulator.json` (`display.isTouch`,
   `display.shape`, `keys`, `glance.contentArea`, `glance.liveUpdates`, `sensorHistory`,
   `watchdogCount`) and `<id>.api.debug.xml` (`<functionEntry name=… parent=…>` for API
   presence).
3. Copy the repo, run `tools/gen_shared.py`, add the products to both manifests, and run
   `monkeyc -f apps/<app>/monkey.jungle -d <id> -y <throwaway key> -l 3` per device.
4. With Xvfb and `simulator` running, `monkeydo <prg> <id>`, and read the console for
   `Out Of Memory Error` and the glance's `HEALTH` line (fields 11 and 12 are the glance and
   background peaks in bytes).

None of this was committed as a tool. Recommendation 3 turns it into one.
