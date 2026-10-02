# 037 — Glance app icon

**Status:** shipped
**Roadmap:** ROADMAP.md #037 · **Area:** ui
**Branch:** `feat-glance-icon`

## Goal

The glance app gets its own launcher icon: the new tally-mark design (a ring with tally marks).
Today the glance app borrows the field's icon, so the two apps look the same in the app list.

## Not in scope

- The field's icon. It stays as it is.
- Store artwork (#021) and icons for other devices (#022).
- Any change to the glance view itself. It draws no icon.

## Acceptance criteria

- [x] The glance app's launcher icon is the new PNG. Checked on the watch.
- [x] The field's launcher icon has not changed. The PR does not touch `apps/field/`.
- [x] Both apps build, and the tests pass (`Check-Repo.cmd -MonkeyC`).

## Approach

1. Add `apps/glance/resources/drawables/launcher_icon.png`. It is the user's
   `pointstalley_B.png`, renamed. It is 56 × 56, the same size as the field's icon.
2. Add `apps/glance/resources/drawables/drawables.xml` with the `LauncherIcon` bitmap. The
   manifest already refers to `@Drawables.LauncherIcon`, so it needs no change.
3. In `apps/glance/monkey.jungle`, remove `../field/resources/drawables` from
   `base.resourcePath`. Update the comment above it.
4. Delete the untracked `resources/` folder at the repo root after the copy.

## Risks and rollback

No risk to sessions, stored data or memory. The icon is a resource only. To roll back, revert
the PR.

## Verification

- `Check-Repo.cmd -MonkeyC` passed on 2 Oct: both apps built, and 70 tests passed.
- On the watch (VA5, 2 Oct): `Deploy-Watch.cmd -Project glance` installed the build. The app
  list shows the new icon, and the user confirmed it.
