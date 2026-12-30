# weekly-widget — Weekly Points for older watches

**Issue:** #258
**Roadmap:** `weekly-widget` · **Area:** platform · **Branch:** `br/project-thread-pwteox`

## In short

- Weekly Points on older Garmin watches, as a widget with its own store listing.

## Where it sits

- Needs first: Weekly Points, which is merged, and the user's own Garmin key.
- Affects: Weekly Points shares the code, and looks the same after this.
- Live: [its store page](https://apps.garmin.com/en-US/apps/1b3e016b-7b5e-4483-9bd0-7e1d87db5a96), first version 0.3.3658, released 28 Dec 2026.
- Next: the first try on a real watch, a vivoactive 4.

## Changes

- On a vivoactive 4, swipe from the watch face to see points and sleep.
- Tap it for the same Exercise, Sleep and last week pages.
- On a fenix 6 Pro or Forerunner 945 it is a glance in the list, as on newer watches.
- The key, goals, manual points and sleep estimate all work as now.
- The vivoactive 4 kind is built to update by itself, about every 30 minutes.
- The fenix 6 Pro and Forerunner 945 kind updates when opened, and says how old the figures are.

## Your call

1. Its own store listing? **Decided (25 Dec):** yes, separate from Weekly Points.
2. Same design as Weekly Points? **Decided (25 Dec):** yes, as far as the watch allows.
3. Pop-up alerts? **Decided (25 Dec):** none; these watches can't show them.
4. Which watches first? **Decided (25 Dec, by the project's coordinator after the user's go-ahead):** the 24 that work today; 15 more join as their faults are fixed.
5. The old PointTally Widget for the vivoactive 4? **Default:** this one replaces it.
6. Who tries it on a wrist? **Default:** the friend with a vivoactive 4.

## Not doing

- 19 watches with too little memory, such as the plain fenix 6, Forerunner 245 and Instinct 2.
- Workout detection on the watch; Garmin's figures only.

## Risks

- Garmin's server: not yet reached from any of these watches; the first test.
- Sessions and scoring: the same rules and code as Weekly Points.
- Memory: the glance is a lighter version; background updates are unmeasured on these watches.
- Existing installs: none affected; it is a new app with its own data.

## Done when

- A vivoactive 4 shows a real week that matches the newer app.
- Every listed watch starts and shows every screen with nothing cut off.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

- [x] Every listed watch builds, starts and shows every screen, no text cut off or touching (`older:all`, simulator).
- [x] The rules' tests and Weekly Points' own pass in this build on a vivoactive 4 (CI).
- [ ] A pasted key fetches steps, workouts and nights when the widget opens (on a vivoactive 4).
- [ ] A background wake updates it with the widget closed (on a vivoactive 4).
- [x] Without background updates, being swiped to asks Garmin once the figures are 30 minutes old, and sooner after
  a try that was cut short (unit test).
- [x] Each watch gets its launcher icon in its own size: 30, 35, 36 and 40x33 are new (compiler).
- [x] Weekly Points is unchanged: same app ID, same screens (`weekly-watches=types`).

### Approach

- `apps/weekly-widget/`, manifest type `widget`: on Connect IQ 3 only a widget gets into the glance
  or widget list. Its own app ID; the store's own goes into `app_ids.json`, and the store name
  comes from outside the repo, as Weekly Points' does (D-042).
- It compiles `apps/weekly/source` itself, file by file. Left out: the app class (it uses Connect
  IQ 4's glance theme), `Alert.mc`, `Estimate.mc` (weekly-alerts) and `WeeklyGlance.mc`. The watch's
  own steps count until Garmin has them (`Live.mc`), but a workout counts only once Garmin has it.
- Three builds, chosen per watch in `monkey.jungle`, by glance list and background memory:

| Kind | Glance list | Background | Updates | Example |
|---|---|---|---|---|
| `full` | no | 64 KB | by itself | vivoactive 4 |
| `openGlance` | 32 KB | any | when opened | fenix 6 Pro, Forerunner 945 |
| `openCarousel` | no | 32 KB | when opened | fenix 5 Plus |

- **Why no background on 32 KB.** The background's code and data alone are 32 KB, over the limit
  before a 4.4 KB reply arrives. An annotation loads code whether it's used or not, so
  `tools/gen_weekly_light.py` makes copies without them, as `gen_shared.py` does the other way.
- **Why no background on the Forerunner 945 kind.** Its background has 64 KB, but code annotated for
  the background loads in the glance too: 26.1 KB of code and 8.4 KB of data against 27.8 KB.
- **The light glance.** Weekly Points' glance loads 38 KB. `LightGlance.mc` draws the same rows,
  dot and warnings with nothing else loaded.
- **The front screen** (`FrontView.mc`) is the glance over a whole screen. In a widget list the
  first view gets no swipes, Up or Down, which move through the list, so a tap or Start pushes the
  week and the pages take over from there. Where the user has glances on, the week opens at once.
- A widget closes itself after a minute or two without input; everything is saved as it arrives.
- Without a key, opening it shows Weekly Points' QR code (`KeyScreen.mc`), from the front screen as
  from a glance (`FirstPage.mc`). Watches without toasts say what a tap did in the line under the code.
- Its phone settings are its own file: Weekly Points' without the alerts or the max heart rate override
  (the user, 26 Dec). A setting added there must be added here. The watch's Settings menu is shared.
- Weekly Points' menus work unchanged; Connect IQ 3 draws them white, which an app can't change.
- Rejected: one listing for all watches (the user wants two, and a Connect IQ 3 widget can't ask
  for notifications); a separate copy of the code.

### Later, one by one

- The 15 that fit but have faults (below): the missing symbol, and the MARQ's empty glance.

### Rollback

- Remove `apps/weekly-widget/` and take the listing down. No other app is touched.

### Verification

Simulator, made-up figures, 25 Dec 2026. All 24 pass `older:all`, and Weekly Points passes `types`
after the changes. Not yet tried on a real watch: Garmin's server, a background wake, and the
background's memory, since the simulator can do none of them here. The table is the first try, on
58 watches (runs 51838759195 and 51839716628).

| Result | Watches |
|---|---|
| Every screen shown (20) | vivoactive 4, 4S, 3 Music; Venu, D2 Air, Venu Sq Music, `venud`; Captain Marvel, Darth Vader; FR645 Music, 245 Music, 745, 945, 945 LTE; fenix 5 Plus, 5S Plus, 6 Pro, 6S Pro, 6X Pro; Descent Mk2 |
| Same family, not run (4) | First Avenger, Rey, fenix 5X Plus, Descent Mk2S |
| Crash, `Symbol Not Found`, called from `Tally.update` (7) | D2 Charlie, Descent Mk1, fenix 5X, vivoactive 3 Music LTE, D2 Delta; D2 Delta S and PX by family |
| App fine, glance shows nothing (8) | MARQ Aviator, Athlete; the other six by family |
| Too little memory, 64 KB for a widget (19) | FR245 and Descent G1 measured; vivoactive 3 and Approach S62 wouldn't load; the rest by the device table: fenix 5, 5S, Chronos, 6, 6S, FR55, 645, 935, Enduro, Instinct 2, 2S, 2X, Crossover, Venu Sq, vivoactive 3 (Daimler) |

- Memory: app 73 to 79 KB of 507 or 1,019; light glance 14.3 of 27.8 KB.
- Cut off: "No steps received" on the fenix 5 Plus, 5S Plus and FR645 Music; "Connect your phone",
  "No phone, 23 h ago" and "Updated 59 min ago" on the vivoactive 3 Music.
- The Forerunner 945, 245 Music and 745 ran out of memory with a background; they pass without it.
