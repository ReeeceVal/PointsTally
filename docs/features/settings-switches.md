# settings-switches — Settings as a switch plus a checked box

**Issue:** #149
**Roadmap:** `settings-switches` · **Area:** platform · **Branch:** `feat-settings-switches`

## In short

- Max HR override and birth year become a switch plus a box.

## Where it sits

- Needs first: nothing; phone settings are already merged.
- Affects: the store listing, which needs phone settings that can't break scoring.
- Next: the phone check, in the store's private beta.

## Changes

- Phone: "Use my own max HR" switch, then a 100–240 box.
- Phone: "Use Garmin profile birth year" switch, then a year box.
- The phone refuses a value outside the box's range.
- The watch menus look the same as today.
- The watch's birth year list ends 5 years before this year.
- Existing overrides and birth years carry over on the next open.

## Your call

1. Which birth years can the box take? **Decided (7 Nov):** to this year − 5.
2. Does the field get the switches too? **Decided (5 Nov):** yes, it shares the max HR rule.
3. Keep the watch menus as they are? **Decided (5 Nov):** yes, "Off" still first.
4. Box values while the switch is off? **Decided (5 Nov):** 190 and 1990, unused.

## Not doing

- Birth month and day stay boxes where 0 means not set.
- The widget gets the new settings, but no phone page.
- No change to how max HR is worked out from age.

## Risks

- Sessions and scoring: none; old settings still count until moved.
- Memory: four small settings per app; the field builds and tests.
- Existing installs: overrides and birth years carry over, tested.

## Done when

- The phone's max HR box refuses 60.
- An old override of 190 still scores at 190 after updating.
- The field, glance app and widget score the same as before.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**Rules**
- [x] `MaxHr.current` takes the override and birth year from `Switches`: the box when its
      switch says so, else the old key (unit tests, `shared/test/SwitchesTest.mc`, CI).
- [x] With the switches at their defaults, every existing MaxHr and Rebuild test passes
      unchanged in all three apps (CI).

**Phone (glance app and field)**
- [x] `settings.xml`: `maxHrOverrideOn` boolean then `maxHrOverrideBpm` numeric 100–240;
      `birthYearFromProfile` boolean then `birthYearValue` numeric 1920–2030; each box has an
      `errorMessage` (compile; real phone check in 021's private store beta).

**Migration**
- [x] On every start (glance app and widget open, field's initial view), an old
      `maxHrOverride` or `birthYear` above 0 turns its switch over, fills the box and is set to
      0 (unit test).
- [x] Turning the override off afterwards stays off (unit test).
- [x] A new install's box defaults (190, 1990) are not used (unit test).

**Watch menus (glance app, widget, field)**
- [x] Picking "Off" / "Garmin profile" sets the switch; picking a number sets the switch and
      the box. Sublabels unchanged (unit test of the mapping; screens in CI).

### Existing paths this mirrors

- Watch menu save (`SettingPickerDelegate.onAccept`, glance and field): writes the property,
  then `storeMaxHr()` and `_menu.refresh()`. The new mapping writes two properties and keeps
  both calls.
- Phone change (`Lifecycle.settingsChanged`): snap, both Storage copies, reload the view. The
  snap learns the new keys (a box out of range is clamped; switches need none).
- App open (`Lifecycle.opened`): snap first, then the copies. The migration runs before the
  snap.
- Background (`Rebuild.resolveMaxHr`, `Confirm`): read `MaxHr.current`, which reads the new
  switches; the `KEY_MAX_HR` copy stays the fallback.

### Approach

- New keys for the box values (`maxHrOverrideBpm`, `birthYearValue`) and the switches
  (`maxHrOverrideOn` false, `birthYearFromProfile` true) in all three `properties.xml`. The
  old keys stay, still read while their switch is at its default, so an update scores the same
  before the app is first opened. This replaced the agreed plan to reuse the old keys as boxes:
  that needed a Storage flag, couldn't tell a new install's default 190 from a real override,
  and left the background ignoring overrides until the first open.
- `shared/source/Switches.mc`: `overrideBpm()` and `birthYear()` for MaxHr; `value(key)` and
  `set(key, value)` let the watch menus keep one picker keyed by the old key (0 = off or
  Garmin profile; `set` clears the old key); `migrate()` moves an old key over, idempotent
  because the old key is 0 afterwards, so no flag. A switch already off its default was set
  on the phone between the update and the first open, so `migrate()` then only clears the old
  key and the phone's choice stands (found in review). The moved value is clamped into the
  box's range (`OVERRIDE_MIN`/`MAX`, `BIRTH_YEAR_MIN` to `birthYearMax(year)`), since the field
  has no snap; `migrate(year)` takes this year from its caller (the glance app's `Clock`).
  `set` writes the box before the switch and clears the old key last, so a failed write
  never leaves a switch on over the box's default (found in review).
- Both watch pickers' birth year list runs `Switches.BIRTH_YEAR_MIN` to
  `birthYearMax(thisYear())`, this year − 5. `settings.xml` can't follow the year, so its
  boxes take 1920 to `PHONE_BIRTH_YEAR_MAX` (2030); a later year typed on the phone is
  clamped on the next open (snap, or the move). The watch offers a year the phone refuses
  only from 2036; raise 2030 before then.
- `MaxHr.current` reads `Switches`; `resolve` and `ageOn` are unchanged.
- Box defaults 190 and 1990, so the phone never shows a box outside its range. A Garmin profile year outside
  the list opens the picker on "Garmin profile" rather than on the list's first or last year.
- Migration: `Lifecycle.opened` (glance app and widget), before the snap; the field's
  `getInitialView`. Foreground only: the background may not write Properties.
- Rejected: MaxHr ignoring out-of-range values (the phone would still accept them silently),
  and lists on the phone (about 250 string resources and a list that needs a yearly entry).

### Rollback

Revert the PR. An older build reads only the old keys, which are 0 after the move, so a
moved override or birth year falls back to off and the Garmin profile until set again on the
watch. Nothing scores higher by mistake.

### Verification

- (5 Nov) Spec written and agreed in chat.
- (5 Nov) Built; `Check-Repo.cmd` passed with every glance, screens, widget and field test build compiled.
- (5 Nov) CI: field, glance and widget tests passed; screens unchanged.
- (5 Nov) Review fixes: the move no longer overwrites a phone choice made before the first open.
- (7 Nov) Review fixes: the move clamps into the box ranges, `set` writes box before switch,
  and an out-of-range profile year no longer opens the picker on a year it would save.
- (7 Nov) Birth year limit softened to this year − 5 on the watch, 2030 on the phone.
- (8 Nov) Accepted as they are (user): before the first open the phone shows the override
  off (no store install can have an old key); the field doesn't snap (it has no store
  listing, so no phone page); a switch turned on with the box untouched scores with the 190
  or 1990 shown in the box. The phone checks moved to 021's private store beta.
