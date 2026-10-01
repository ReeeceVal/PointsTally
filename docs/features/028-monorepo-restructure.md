# 028 — Monorepo restructure

**Status:** shipped (merged 2026-10-01, #11)
**Roadmap:** ROADMAP.md #028 · **Area:** tooling
**Branch:** `refactor-monorepo-restructure`

## Goal

Give the repository the shape D-032 asks for: two apps that ship, side by side, and the rule code
they share in one place. Today the field sits at the root as if it were the only app, and the
product (the glance app) is hidden in `spikes/` and built through spike-named options. Every
later item (#016, #032, #033, #029) would otherwise start by fighting the layout. This is moves
and path changes only, with **no behaviour change in either app**, so it can be checked by
"everything still builds, passes and runs as before".

## Not in scope

- Any behaviour change: no new features, no fixes, no UI changes, no new log lines. The glance
  app's name ("Recon Spike"), app ID, PRG name and log file name stay as they are. Promoting it
  (#016) and the field cut-down (#033) come afterwards, on the new layout.
- Renaming the PC analysis tools (`spike_reconstruct.py`, `test_spike_reconstruct.py`). They
  become the quality report in #032, which names them then. Only their paths change here.
- Replacing D-031's generated `(:background)` copies with something better. The generator moves
  and gets a generic name; how it works doesn't change.
- A Monkey Barrel (rejected in D-029 and D-031).
- Rewriting history in `docs/DECISIONS.md` or the frozen documents. Old paths there stay as they
  were written.

## Target layout

```text
shared/
  source/                   rule code both apps compile (was source/shared/)
    Classifier.mc  MaxHr.mc  NumberRange.mc  PointsConfig.mc
  test/                     tests of the shared rules only, run by BOTH apps' test builds
apps/
  field/                    the data field (was the repo root)
    manifest.xml  monkey.jungle  source/  resources/  test/
  glance/                   the device app + glance (was spikes/reconstruct/)
    manifest.xml  monkey.jungle  source/  resources/  test/  gen/ (generated, gitignored)
reference/  tools/  docs/   unchanged in place
*.cmd                       stay at the root, now taking -Project field|glance
```

Jungles:

- `apps/field/monkey.jungle`: `base.sourcePath = source;test;../../shared/source;../../shared/test`
  (built as `shared/source/`, not the drafted `shared/*.mc`: a source path pulls in its
  subfolders, so listing `shared` put the test helpers in the release build)
- `apps/glance/monkey.jungle`: `base.sourcePath = gen/shared;source;test;../../shared/test`, and
  `base.resourcePath = resources;../field/resources/drawables` (the launcher icon, as today).

## Acceptance criteria

- [x] `git ls-files` shows the target layout: nothing under `source/`, `test/` or `spikes/`, and
      no `manifest.xml` or `monkey.jungle` at the root. Every move is a `git mv`, so
      `git log --follow` still finds each file's history. Checked in the PR diff (renames, not
      deletions plus additions).
- [x] **The field is unchanged on the watch.** Its app ID, manifest, PRG name
      (`PointTally.prg`), settings keys and log file name are the same. ~~Its release build is
      byte-identical to `main`'s~~ **Amended:** a byte-identical build is impossible after any
      move, because the `.prg` records source paths (see Verification). Instead, built without
      test folders, its code, data, symbols, entry points, class imports and permissions
      sections are identical to `main`'s, and only the path-carrying sections differ.
- [x] **The glance app is unchanged**, with the same check: app ID, PRG name (`ReconSpike.prg`),
      and every non-path section identical to `main`'s (its resources too).
- [x] `./Sim.cmd test -Project field` and `./Sim.cmd test -Project glance` pass. The field still
      runs all 35 of today's tests. The glance runs its own tests **plus the shared ones**, which
      now also check D-031's generated copies. Test counts are recorded in Verification.
- [x] `./Sim.cmd open`, `./Sim.cmd open -Demo` and `./Sim.cmd open -Project glance` load and
      draw in the simulator. The field's settings file is still passed with `-a`.
      *Edit Application.Properties* wasn't clicked through: the PRG name and app ID it depends on
      are unchanged.
- [x] `./Deploy-Watch.cmd` and `./Deploy-Watch.cmd -Project glance` build and copy the right
      `.prg`. Checked on the watch: one deploy of each. Settings and the stored week survive,
      because the app IDs are unchanged.
- [x] `./Check-Repo.cmd -MonkeyC` builds and tests **both** apps. CI builds and tests both apps.
      The required check names stay the same, so the `main` ruleset needs no edit.
- [x] `Check-Watch.cmd` and `py tools/spike_reconstruct.py` still run on an existing
      `watch_data\`, with the same output.
- [x] `-Project spike` still works for one release, as an alias of `glance` that prints a
      deprecation line, so old notes and muscle memory don't break.
- [x] CLAUDE.md, COMMANDS.md, CONTRIBUTING.md and README.md describe the new paths. A grep for
      `spikes/`, `source/shared` and root `monkey.jungle` outside `docs/DECISIONS.md` and the frozen
      documents finds nothing stale.

## Approach

Three commits, each green on its own, so any one can be reverted:

1. **Move the rules.** `git mv source/shared shared`. The shared tests (the `classifier_*`,
   `preview_*` and `settings_*` tests, and the speed tests except
   `sessionLog_csvCarriesSpeedColumns`) go into `shared/test/`. `SpeedTest.mc` is split so the
   SessionLog test stays with the field. Update the field's jungle, `spike_shared.py`'s source
   path and `repo_checks.py`'s `CONFIG_REL`.
2. **Move the apps.** `git mv` the field's `manifest.xml`, `monkey.jungle`, `source/`,
   `resources/` and `test/` into `apps/field/`, and `spikes/reconstruct/` to `apps/glance/`. Fix
   both jungles' relative paths.
3. **Teach the tooling.**
   - `tools/sim.ps1` and `tools/deploy_watch.ps1`: `-Project field|glance` (and the `spike`
     alias) resolve to `apps\<name>`, with the PRG name looked up per project. `Sim.cmd -Demo`
     copies the field **and** `shared/` into `%TEMP%`, keeping their relative layout, so the
     jungle's `../../shared` still resolves.
   - `tools/spike_shared.py` → `tools/gen_shared.py`, writing to `apps/glance/gen/shared/`.
     Sim and Deploy call it as they do now.
   - `tools/ci/monkeyc.sh` takes the app folder as an argument. `ci.yml` runs it for `field`
     and `glance` within the existing "Build and unit tests" job, so the check names don't change.
   - `tools/check_repo.ps1 -MonkeyC` tests both apps.
   - `repo_checks.py`: the manifest check covers both manifests, and the demo-marker check
     looks in `apps/field/source/`.
   - `conventions.py`: new scopes `glance` (the device app and glance) and `shared` (the
     shared rule code). Retire `spike`, but keep accepting it so old commits still pass.
     `rules` and `classifier` keep their meaning, at their new paths.
   - `.gitignore`: `bin/` and `gen/` are already unanchored, so nothing changes. Check it anyway.

**Rejected:** keeping the field at the root with `apps/glance` beside it. It's fewer moves, but
it keeps the asymmetry that makes the field look like the main app, and every tool would need a
special case for "the root project". **Rejected:** a top-level `glance/` and `field/` without
`apps/`. It's flat, but `tools/`, `reference/` and `docs/` would sit among the apps as peers.

## Open questions

- **Folder names `apps/field` and `apps/glance`.** Assumed. "Glance" is a slight misnomer for a
  full device app with a glance, but it's what we call it, and #016 can rename the folder if the
  product gets a name.
- **The glance app's ID.** This item keeps the spike's ID, so the week stored on your watch
  survives. Whether the store listing gets a fresh ID is #021's decision.
- **VS Code.** The Monkey C extension looks for `monkey.jungle` in the workspace root. Assumed:
  add `"monkeyC.jungleFiles"` (or open `apps/field` as the folder) in `.vscode/settings.json`.
  Note it in COMMANDS.md.

## Risks and rollback

- **A silently different field on the watch.** The byte-identical build check is the guard.
  Nothing in this item needs deploying to the watch except the acceptance check itself, so
  the wear test (#008) is unaffected.
- **The simulator's app cache.** It stores an app under the first PRG name it saw (CLAUDE.md).
  PRG names don't change, so this shouldn't trigger. If *Edit Application.Properties* says "no
  settings file", the existing fix applies.
- **Stale paths in docs and scripts.** Covered by the grep in the acceptance criteria.
- **Rollback:** revert the squash commit. Nothing on the watch or in stored data depends on
  repository paths.

## Verification

Built on 2026-10-01 in three commits: the rules to `shared/`, the apps to `apps/`, then the
tooling and docs.

**Byte-identical was the wrong bar, and the replacement is stronger.** Builds are deterministic
at a fixed path (two builds of `main` had the same hash), but the *same* source built from two
different folders gives different bytes. Splitting the `.prg` into its sections (a 4-byte tag and
a length, then the body) shows why: four sections record file paths: `0xd0000d1e` (source file
names), `pc-to-line`, `resources` (resource paths) and `signature`. Every other section is
identical across folders. So "no behaviour change" is checked section by section:

| Built without test folders | Code | Data | Symbols | Entry points | Class import | Permissions | Resources |
|---|---|---|---|---|---|---|---|
| Field, `main` vs this branch | same | same | same | same | same | same | paths only |
| Glance, `main` vs this branch | same | same | same | same | same | same | same |

Partway through, the field's code was the same size but reordered: the compiler orders files by
full path, so `shared\` compiled before `source\`. Building `main` with its shared folder renamed
to sort first made it identical again, which proved that order was the only difference. With
the apps under `apps\` (which sorts before `shared\`), the original order came back on its own.

**Found on the way:**

- **Test helpers ship in release builds.** Only `(:test)` functions are stripped. Helpers such
  as `testSession`, `expectPoints` and `testEntry` are compiled into the field's `.prg`, which is
  why the comparison leaves test folders out. That's memory the field pays for nothing; noted in
  CLAUDE.md.
- **A source path includes its subfolders**, so `shared/*.mc` beside `shared/test/` would have
  put the shared test helpers into every release build. Hence `shared/source/`.
- **SDK 9.2.0 compiler crash:** "Redefinition of label (data) str___1396". String constants are
  labelled by Java's `String.hashCode`, and the shared tests' `", "` and the glance's `"+?"` both
  hash to 1396, which the glance's test build only met once it compiled the shared tests. A test
  message was reworded. Noted in CLAUDE.md.
- Some tests looked shared but tested field code: `settings_*` (the field's settings menu),
  `preview_hrScalePosition` (`FieldDisplay`) and the `sessionLog_*` tests. They stay in
  `apps/field/test/`.

**Tests.** `./Check-Repo.cmd -MonkeyC`: field **35 passed** (10 of its own plus the 25 shared),
the same 35 as before; glance **43 passed** (18 of its own plus the same 25 shared, now run
against the generated `(:background)` copies). Python: 29 + 39 + 19 passed, ruff clean.
`test_spike_reconstruct.py` checks that `apps/glance/gen/` is current, so run it after a glance
build (CI has no `gen/`, so it skips that test there).

**Simulator.** `Sim.cmd open`, `open -Demo` (128 bpm × 35 min: `100/600`, `+100 this session`,
68%, "200 pts in 25:00") and `open -Project glance` (the glance showing `0 / 600 pts` with the
field's launcher icon, so the cross-app resource path works) all load and draw. `-Project spike`
prints the deprecation line and builds the glance.

**PC tools.** `check_sessions.py` (63 lines) and `spike_reconstruct.py` (77 lines), run from
`main` and from this branch on the same `watch_data\`, gave identical output.

**On the watch (1 Oct, 20:45).** `Deploy-Watch.cmd` built `apps\field\bin\PointTally.prg` and
`-Project glance` built `apps\glance\bin\ReconSpike.prg`. Both were copied to `GARMIN\Apps`
and read back, and the hashes matched the builds. Same app IDs, so settings and the glance's
stored week carry over when they install.
