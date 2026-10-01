# Commands

Run from the repo root. In Claude Code, prefix with `!` (e.g. `! ./Sim.cmd open`). The `.cmd`
files also work by double-click.

| Command | What it does |
|---|---|
| `./Sim.cmd open` | Build, restart the simulator, load the field |
| `./Sim.cmd open -Demo` | Same, with a fake live session (`-DemoHr 140 -DemoMinutes 20`; add `-DemoKmh 10` for a run, `-DemoSport 2` for a ride) |
| `./Sim.cmd close` | Close the simulator |
| `./Sim.cmd test` | Build and run the unit tests |
| `./Sim.cmd build` | Only build `bin\PointTally.prg` |
| `./Deploy-Watch.cmd` | Build and copy to the watch (`-NoBuild` skips the build). Unplug to install |
| `./Check-Watch.cmd` | Copy logs and FIT files off the watch, report missed sessions and weekly totals |
| `py tools/fit_session.py <file.fit>` | Show a FIT file's session: start, elapsed, avg HR, sport, distance, avg speed |
| `py tools/test_check_sessions.py` | Tests for the missed-workout check |
| `./Sim.cmd test -Project spike` | Build and run the reconstruction spike's unit tests (#027) |
| `./Sim.cmd open -Project spike` | Load the spike in the simulator (Simulation → Trigger Background Event) |
| `./Deploy-Watch.cmd -Project spike` | Put the spike on the watch, alongside the field. Unplug to install |
| `py tools/spike_shared.py` | Regenerate the spike's annotated copies of `source/shared/*.mc` (the builds do this) |
| `py tools/spike_reconstruct.py` | Spike report: per session, per estimator, then the verdict with `--estimator <id>` |
| `py tools/test_spike_reconstruct.py` | Tests for the spike's report and its generated shared files |
| `./Check-Repo.cmd` | Run the CI checks locally (`-MonkeyC` adds the simulator unit tests) |
| `./Check-Repo.cmd -InstallHooks` | Turn on the Git hooks (`commit-msg`, `pre-push`), once per clone |
| `./New-Branch.cmd feat on-watch-settings` | Start `feat/on-watch-settings` from `origin/main` (`-Worktree` for a separate worktree) |
| `gh pr create --fill` | Open a PR for the pushed branch |
| `gh pr merge --squash --delete-branch` | Merge it once CI is green |
| `./tools/setup_github.ps1` | Apply the GitHub merge settings and the `main` ruleset |

`CONTRIBUTING.md` explains the branch, commit and PR conventions.
