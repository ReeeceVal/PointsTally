# Commands

Run from the repo root. In Claude Code, prefix with `!` (e.g. `! ./Sim.cmd open`). The `.cmd`
files also work by double-click.

| Command | What it does |
|---|---|
| `./Sim.cmd open` | Build, restart the simulator, load the field |
| `./Sim.cmd open -Demo` | Same, with a fake live session (`-DemoHr 140 -DemoMinutes 20`; add `-DemoKmh 10` for a run, `-DemoSport 2` for a ride) |
| `./Sim.cmd close` | Close the simulator |
| `./Sim.cmd test` | Build and run the unit tests |
| `./Sim.cmd build` | Only build `apps\field\bin\PointTally.prg` |
| `./Deploy-Watch.cmd` | Build and copy to the watch (`-NoBuild` skips the build). Unplug to install |
| `./Check-Watch.cmd` | Copy logs and FIT files off the watch, report missed sessions and weekly totals, then the glance app's quality report |
| `py tools/fit_session.py <file.fit>` | Show a FIT file's session: start, elapsed, avg HR, sport, distance, avg speed |
| `py tools/test_check_sessions.py` | Tests for the missed-workout check |
| `./Sim.cmd test -Project glance` | Build and run the glance app's unit tests (its own and the shared rules') |
| `./Sim.cmd open -Project glance` | Load the glance app (`Tally.prg`) in the simulator (Simulation → Trigger Background Event) |
| `./Sim.cmd open -Project glance -Demo` | Same, with a demo week seeded: a range, an unknown session, a manual entry, past weeks |
| `./Deploy-Watch.cmd -Project glance` | Put the glance app on the watch, alongside the field, and create its `TALLY.TXT` log (on a watch that had the spike, it logs to `ReconSpike.TXT` instead). Unplug to install |
| `py tools/gen_shared.py` | Regenerate the glance app's annotated copies of `shared/source/*.mc` (the builds do this) |
| `py tools/quality_report.py` | Quality report (#032): rebuilt sessions against the FIT files, the calibration ledger (`watch_data\quality\sessions.csv`), capture and health (reads `RECONSPIKE*` and `TALLY*`) |
| `py tools/test_quality_report.py` | Tests for the quality report and the generated shared files |
| `./Check-Repo.cmd` | Run the CI checks locally (`-MonkeyC` adds both apps' simulator unit tests) |
| `./Check-Repo.cmd -InstallHooks` | Turn on the Git hooks (`commit-msg`, `pre-push`), once per clone |
| `./New-Branch.cmd feat on-watch-settings` | Start `feat/on-watch-settings` from `origin/main` (`-Worktree` for a separate worktree) |
| `./Ship-Docs.cmd <slug> "<subject>"` | Ship uncommitted doc changes as a `docs/<slug>` PR in one step (`-Scope`, `-Body`, `-DryRun`, `-KeepLocal`). Merge it when green |
| `gh pr create --fill` | Open a PR for the pushed branch |
| `gh pr merge --squash --delete-branch` | Merge it once CI is green |
| `./tools/setup_github.ps1` | Apply the GitHub merge settings and the `main` ruleset |

`-Project spike` still works as the old name for `-Project glance`, with a warning.

VS Code: the jungles are in `apps/<app>/`, so set `"monkeyC.jungleFiles": "apps/field/monkey.jungle"`
in `.vscode/settings.json` (or open `apps/field` as the folder).

`CONTRIBUTING.md` explains the branch, commit and PR conventions.
