# screen-catalogue — Screen catalogue: every screen in one page

**Issue:** #155
**Roadmap:** `screen-catalogue` · **Area:** tooling · **Branch:** `chore-screen-catalogue`

## In short

- One page showing every glance-app screen, with what it should say.

## Where it sits

- Needs first: nothing; it builds on the screenshots tour.
- Affects: development only; nothing on the watch changes.
- Next: you agree this spec; the agent builds it.

## Changes

- One command builds the page and opens it.
- Each situation lists its inputs in plain words.
- Each situation lists the numbers the screens should show.
- A screen that disagrees with its numbers is marked red.
- Every screen has an ID to quote in an issue.
- All four watches side by side, real simulator screenshots.
- A list of every notification and message, and when it appears.
- Published as a private page when you ask.

## Your call

1. Where screens come from? **Decided (7 Nov):** real simulator screenshots only
2. Which watches? **Decided (7 Nov):** vívoactive 5, both Forerunner 165s, fēnix 7X
3. Join the screenshot check? **Decided (7 Nov):** no, catalogue only
4. Where captured? **Decided (7 Nov):** in CI, only when you ask
5. Raising issues? **Decided (7 Nov):** quote the screen's ID
6. Who writes the expected numbers? **Decided (8 Nov):** written by hand, never copied from the app
7. First situations? **Decided (8 Nov):** the twelve under For the builder, plus today's five
8. Which screens per situation? **Decided (8 Nov):** glance, week, days, day; menus once
9. Command name? **Decided (8 Nov):** Catalogue, beside the other shortcuts

## Not doing

- Hand-drawn mock screens.
- Turning page comments into issues.
- The data field or the vívoactive 4 widget.
- Running it on every change.

## Risks

- Sessions and scoring: none, nothing that ships changes.
- Memory: none on the watch; the catalogue build never ships.
- Existing installs: none.
- Slower CI: none, it runs only when asked.
- Wrong expected numbers: possible; a red mark means check both.
- Other watches missing in CI: unlikely; the watch is skipped, not failed.

## Done when

- You run the command and the page opens.
- Every situation shows on all four watches.
- A deliberately wrong expected number shows red.
- The notification list matches what the watch sends.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**The catalogue build**
- [x] A catalogue build of the glance app (`tools/screens/catalogue.jungle`) seeds each state
  in `states.json` and shows its screens; `tools/screens/approved/` is untouched and the catalogue
  code is annotated out of `screens.jungle`, so the Screens check is unchanged (CI: the Screens
  job on this PR passes as before).
- [x] Each state prints its real day and week figures (`DAYS,<state>,…`) and the notifications
  the real `Alerts` / `StepAlert` would send at that clock (`NOTIFY,<state>,<first line>|<second line>`),
  through their test hooks, never the watch's notifications (simulator).
- [x] The release build is byte-for-byte what it was: nothing catalogue-only lands in
  `apps/glance/source/` except test hooks that already exist or are mirrored (compile check).

**CI**
- [ ] `.github/workflows/catalogue.yml` runs only on `workflow_dispatch`, captures every glance-app
  product in `apps/glance/manifest.xml` in one job, and uploads `catalogue`. It is not in
  `CI passed`'s needs (CI, after merge: see Verification).
- [x] A device the image can't build is reported on the page, not a failed run.

**The page**
- [ ] `Catalogue.cmd` (`py tools/screens/catalogue.py`) pushes HEAD if needed, starts the
  workflow on the branch, waits, downloads into `tools/screens/bin/catalogue/`, writes
  `index.html` and opens it. `--from <dir>` builds the page from a capture already on the PC, `--run <id>` from a given run.
- [x] Each state shows its words, the expected numbers from `states.json`, and each screen per
  watch, labelled `<state>-<screen>@<device>`. Real figures that differ from expected are red,
  with both values shown.
- [x] A notifications section lists each state's `NOTIFY` lines and every `toast("…")` literal
  in `apps/glance/source/`, with the `when` text from `states.json`.
- [x] `py tools/screens/test_catalogue.py` covers the generator, the expected-vs-real check and
  the toast scan (unit test, run by CI's repo job).
- [x] `bin/` keeps everything generated out of git; `repo_checks.py` passes.

### Approach

**One source of truth: `tools/screens/catalogue/states.json`.** Each state: `id`, `words`
(plain-language inputs), `clock`, `goal`, the seed (`steps` per day; `workouts` as day, hour,
minutes, bpm, sport; `manual`; `past`; or `demo` for the GlanceDemo week), which alerts are `due`,
`expected` (week low/high, each day's low/high/unknown, last week, the notifications) and `screens`. `when` texts for notifications sit beside it.
Expected numbers are worked out by hand from `PointsConfig` and the rules, never pasted from a
run: the page is only useful if "should" is independent of the code.

**Generated Monkey C.** `tools/screens/catalogue/gen.py` turns `states.json` into
`tools/screens/gen/CatalogueStates.mc` (already gitignored via `gen/`), the same way
`gen_shared.py` feeds the app. Plain states write steps and manual entries through Storage as
`GlanceDemo.seed` does, and score each workout with the real `Rebuild.scoreRow` from its inputs
(so a scoring bug shows red), then run the real `Week.update`. Today's five reuse the demo seed.

**Generalise the tour, don't fork it.** `Tour` and `TourGlance` take their states, clocks,
screen list and seed function from `TourList` and `TourSeed`, which `StandardTour.mc`
(`:standardTour`) and `CatalogueTour.mc` plus the generated tables (`:catalogueTour`) each provide;
each jungle excludes the other annotation. The screens build must produce the same 13 PNGs; the
Screens check proves it.

**The glance needs two passes.** The simulator wipes Storage between the app and glance runs,
so the glance tour reads a summaries table (`TourList.SUMMARIES`, hand-kept in the standard tour). For the
catalogue, `capture.py --catalogue` runs the app tour, takes its `SUMMARY` lines, regenerates
the table, rebuilds (seconds) and runs the glance tour. No hand-kept summaries for 17 states.

**Screens per state.** Glance, week, days, day for every state. Settings, Health, the manual
menu, the to-check list, a question and a past week once each, in the states where they say
something (`screens` in the JSON).

**First states** (plus today's midweek, tocheck, goal, stale, newweek):
`empty` (Saturday 09:30, nothing yet, last week's recap due), `steps-only` (steps at each tier, no workouts),
`under-tier` / `over-tier` (one walk either side of a tier line), `tentative` (band across a
line: range and `+?`), `unknown-hr`, `speed-run` (30 min at 10.4 km/h, heart rate below every tier), `manual`,
`best-of-day` (steps, workout and manual on one day; only the best counts), `goal-exact`
(600/600), `goal-900` (goal setting 900), `frozen-week` (a past week after it froze).

**CI job.** `catalogue.yml`: dispatch only, same pinned image, running `tools/ci/catalogue.sh`:
for each product in the manifest it builds the catalogue build and runs
`capture.py --catalogue`, in one job, and uploads `tools/screens/bin/catalogue/`. A script of its
own, because it shares nothing with `monkeyc.sh`'s test run but the display setup.
`workflow_dispatch` needs the file on `main`, so while building, a `push` trigger on this branch
ran it; that trigger is removed before merge, and the dispatch path is checked right after.

**Command.** `catalogue.py` reuses `ci_test.py`'s push and run-waiting helpers (import them, don't
copy), then `gh run download`. `Catalogue.cmd` wraps it; COMMANDS.md and README's developer
half get one line each.

**Rejected:** comparing catalogue screens pixel-for-pixel (that's the Screens check's job, and
17 states × 4 watches would make every UI change an approval chore); expected numbers taken
from the app (it would agree with itself); a capture in every CI run (the user ruled it out).

### Existing paths this mirrors

- **The screens tour** (`ScreenTour.mc`, `capture.py`): seeds by clearing Storage, running
  `GlanceDemo`-style writes, `Week.update`, then `Celebrate.mark` so the resting screen shows.
  The catalogue seed does all four, and the same calibration and `SCREEN` lines, so `capture.py`
  needs only the second pass, not a new protocol.
- **`ci_test.py`**: pushes under the real branch name (`conventions.py remote-branch`) and
  finds or starts a run for HEAD. `catalogue.py` calls the same helpers.
- **`approve_screens.ps1`**: downloads a run's artifact into `tools/screens/bin/`. Same folder
  convention (`bin/catalogue/`), same `gh run download`.

### Rollback

Delete `tools/screens/catalogue/`, `catalogue.jungle`, `CatalogueTour.mc`, `catalogue.yml`,
`tools/ci/catalogue.sh` and `Catalogue.cmd`, and fold `StandardTour.mc` back into the tour. Nothing ships, so no
install or Storage is affected. If the tour generalisation changes a screen, the Screens check
goes red on that PR: fix it there rather than approving.

### Verification

- (7 Nov) Spec written from #155.
- (8 Nov) CI capture (temporary push trigger, run 42483331808): 76 screenshots on each of the four
  watches, all 17 situations matching their hand-worked numbers, every notification as expected,
  the 900-goal glance showing /900.
- (8 Nov) `page.py` built the page from that run with `--run`. A wrong number shows red (unit test,
  `test_a_wrong_number_marks_the_state`), and so does a watch that printed nothing.
- (8 Nov) Still to check after merge: `Catalogue.cmd` end to end, starting the workflow by
  `workflow_dispatch`, which GitHub only allows once the file is on `main`.
