# Commands

Run from the repo root. In Claude Code, prefix with `!` (e.g. `! ./Sim.cmd open`). The `.cmd`
files also work by double-click.

| Command | What it does |
|---|---|
| `./Sim.cmd open` | Build, restart the simulator, load the field |
| `./Sim.cmd open -Demo` | Same, with a fake live session (`-DemoHr 140 -DemoMinutes 20`) |
| `./Sim.cmd close` | Close the simulator |
| `./Sim.cmd test` | Build and run the unit tests |
| `./Sim.cmd build` | Only build `bin\PointTally.prg` |
| `./Deploy-Watch.cmd` | Build and copy to the watch (`-NoBuild` skips the build). Unplug to install |
| `./Check-Watch.cmd` | Copy logs and FIT files off the watch, report missed sessions and weekly totals |
| `py tools/fit_session.py <file.fit>` | Show a FIT file's session: start, elapsed, avg HR |
| `py tools/test_check_sessions.py` | Tests for the missed-workout check |
