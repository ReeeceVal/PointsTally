# PointTally

A Garmin Connect IQ **data field** for the **Vivoactive 5** that tallies weekly wellness rewards
programme points on the watch.

Add the field to an activity profile. Each session is scored from its elapsed time and average
heart rate (as a % of max HR) against the programme's points table, and the field shows
`this week's total / weekly goal`. Only the best session per day counts, and the week starts on
Saturday.

Status: Milestone 1, verified on the watch. Next up is a 1-week wear test against the official tally.

- `apps/field/`: the data field. `apps/glance/`: the device app with a glance, which is becoming
  the product (D-032).
- `shared/`: the rule code both apps compile (`shared/source/`, all rule values in
  `PointsConfig.mc`) and its unit tests (`shared/test/`).
- `reference/`: official points tables (CSV). `tools/`: simulator, deploy and FIT file helpers.
  `tools/ci/`: the checks CI runs.
- `docs/VISION.md`: what the product is for. `docs/ROADMAP.md`: the feature list.
  `docs/DECISIONS.md`: the choices behind the design, and why. `CLAUDE.md`: build, test and
  sideload commands. `PROJECT_BRIEF.md` is the frozen origination document.
- `CONTRIBUTING.md`: branches, commit messages, pull requests and CI.
