# 025 — Speed-based workouts

**Status:** agreed
**Roadmap:** ROADMAP.md #025 · **Area:** rules
**Branch:** `feat-speed-workouts`

## Goal

The programme has a second way to earn workout points that we don't model at all:

| Rule | Points |
|---|---|
| **30+ minutes speed workout\*** | **100** |
| Running at an average of **5.5+ km/h** | qualifies |
| Swimming at an average of **1.5+ km/h** | qualifies |
| Cycling at an average of **10+ km/h** | qualifies |

(Rule text supplied by the user on 2026-09-15; recorded in
`reference/fitness_points_speed_2026_18-64.csv` and D-023.)

The wear test caught it: the Tue 15 Sep run (start 17:07, 1,939 s elapsed, 5,695 m, avg HR 114
/ max 196 = 58.1%) was officially awarded 100 points as "30+ min workout (speed data only)". We
logged `0,below_tiers`. That run averaged 10.6 km/h, well clear of the 5.5 km/h bar.

This is VISION's one measure, *reproduce the programme's own tally*. Any run, ride or swim that
qualifies on speed but not on heart rate is currently a silent 100-point shortfall (principle 3).
For a slow, steady runner that can be most of their week.

## Not in scope

- Walking, hiking, e-biking or any other sport qualifying on speed. **Assumed rule:** the user has
  to select the Run, Swim or Bike activity type; speed alone doesn't count (see Resolved questions).
- Multisport / triathlon legs scoring speed per leg (#011). A multisport activity isn't one of the
  three sports, so it doesn't score on speed.
- HR threshold rounding (#024), a separate rule change. The two must compose, not merge.
- Speed or pace **sanity limits**. D-009 stands: a speed tier is a way to qualify, never a reason
  to disqualify an HR score. The unused `minAvgSpeedMps` / `maxAvgSpeedMps` stay null.
- A new display row for speed. The existing gain and time-to-next-tier just start counting speed
  tiers (see Approach).
- Step points (#018) and age bands other than 18–64 (#012).

## Acceptance criteria

- [ ] A run of ≥ 30:00 at ≥ 5.5 km/h average scores 100 with reason `ok_speed`, even with avg HR
      below every tier. Unit test, including exactly 30:00 at exactly 5.5 km/h (2,750 m).
- [ ] The same thresholds hold for swimming (1.5 km/h, 750 m in 30:00) and cycling (10 km/h,
      5,000 m in 30:00), and just under either bar (29:59, or 1 m short) scores 0. Unit tests.
- [ ] A **walk** (or any sport other than run/swim/bike) at 7 km/h for 45 min scores 0 on speed.
      Unit test.
- [ ] Sub-sports qualify like their sport: a treadmill run or a pool swim over the bar scores 100,
      and an indoor ride with no distance scores 0. Unit tests.
- [ ] Average speed uses timer time and the 30-minute test uses elapsed time: a run with a long
      pause, over 5.5 km/h on timer time but under it on elapsed time, scores 100. Unit test.
- [ ] A session with **no HR or no max HR** still scores 100 on speed. Speed data alone is enough,
      as the programme's own label says. Unit test.
- [ ] A session qualifying on both gets the higher of the two. For example, 60 min at 70% HR is
      300 (HR), not 100. Best session per day still applies across both categories. Unit tests.
- [ ] Replaying the captured 15 Sep run (sport 1, 1,939 s elapsed, 5,695 m, HR 114, max HR 196)
      scores 100 `ok_speed`. Unit test built from the logged values.
- [ ] The live preview's gain reflects a speed score, and the time-to-next-tier counts down to
      30:00 while a qualifying run is below it. Simulator, `Sim.cmd open -Demo` with a run
      profile, or a FIT replay of the 15 Sep run.
- [ ] The `SESSION` line carries sport, sub-sport, distance and average speed, and
      `check_sessions.py` flags a sport or distance mismatch against the FIT file. Covered by
      `py tools\test_check_sessions.py`; old log lines without the columns still parse.
- [ ] On the Vivoactive 5, a real run produces a `SESSION` line whose sport and distance match
      `py tools\fit_session.py`, and the week table shows its points.
- [ ] `./Check-Repo.cmd -MonkeyC` passes.

## Approach

**Config (`PointsConfig`).** Add a `SpeedTier(sport, minMetresPerHour, minMinutes, points)` class
next to `Tier`, and a `speedTiers` array on `Schema`, holding three entries for 2026:
`SPORT_RUNNING` 5,500 m/h, `SPORT_SWIMMING` 1,500 m/h, `SPORT_CYCLING` 10,000 m/h, each 30 min →
100. The thresholds are stored as **integer metres per hour** (km/h × 1000), so a boundary
compares `distanceM × 3600 ≥ minMetresPerHour × seconds` with no float rounding at exactly 5.5.
`PointsConfig` may name `Activity.SPORT_*`; `Classifier` only ever sees the `Number`.

**Capture (`PointTallyField`).** Read `Activity.getProfileInfo()` (API 3.2.0, already our floor for
`getSettingsView`) **once per activity**, as the max HR already is, and keep `sport` and
`subSport`. `SessionSummary` gains `sport as Number?`, where null means unknown and never
qualifies. Distance is already captured from `elapsedDistance` under the D-014 caching rules.

**Scoring (`Classifier.classify`).** Today it returns early on `no_max_hr` / `no_hr`, and that has to
stop: work out the HR result and the speed result independently, then keep the higher. On a tie
the HR reason wins, so existing logs read the same. If neither scores, keep the HR path's reason
(`no_hr`, `below_tiers`, …) because it is the more useful diagnosis. The new reason is `ok_speed`.
`sumSessions` and `weeklyGain` are unchanged, because they already work on points. `preview` /
`nextTimeTier` treat a speed tier as reachable when the sport matches and the current average
speed is at or above the bar, so the "time to next tier" shows the countdown to 30:00.

**Speed basis (assumed, see Resolved questions).** Duration for the 30-minute test is **elapsed**,
as D-004 says. Average speed is distance ÷ **timer** time, which is Garmin's own `avg_speed`: the
number the user sees, and what the programme most likely receives. This is the one place the two
clocks differ, so name it in config (`Schema.speedDurationSource`) rather than burying it.

**Log (`SessionLog`).** Append `sport,sub_sport,distance_m,speed_mph` (metres per hour) **after**
`commit`, so older parsers and older lines keep working. The stored entry layout doesn't need to
change, because the weekly total needs only points and day. `check_sessions.py` compares sport
exactly and distance within a small tolerance against the FIT session. `fit_session.py` already
reads `total_distance`. FIT `sport` codes and `Activity.Sport` values are the same numbers (1 run,
2 cycling, 5 swimming).

**Docs at implementation time:** supersede the CLAUDE.md lines "every activity type is scored the
same way" and "no speed limits", and add a `classifier_2026SpeedBoundaries` test next to
`classifier_2026TableBoundaries`.

**Rejected:** reusing `minAvgSpeedMps` as the speed rule. It is a disqualifying sanity limit
with the opposite meaning, and D-009 still says there are none. **Rejected:** qualifying on speed
regardless of sport. It contradicts the stated activity-type assumption and would score brisk
walks. **Rejected:** float km/h thresholds, because the boundary at exactly 5.5 would depend on
float rounding.

## Resolved questions

Answered by the user on 2026-09-15. "Assumed" means we build it this way and revisit only if the
wear test contradicts it.

1. **Activity type — assumed:** only Run, Swim and Bike count, whatever the speed. A 6 km/h walk
   logged as Walk scores 0. A Walk session officially scored "speed data only" would disprove it.
2. **Sub-sports — assumed:** they all count (treadmill, trail, indoor and virtual cycling, pool and
   open-water swims), because matching happens at sport level. A sub-sport that records no
   distance (indoor cycling without a sensor) can't qualify, and logs `distance_m` 0, not a guess.
3. **Speed basis — assumed:** average speed over **timer** time, Garmin's own recorded average
   speed. The 30-minute duration test stays on elapsed time (D-004).
4. **Rounding — assumed:** exact `≥` comparison, no rounding, independent of #024's HR rounding.
5. **Swim profiles — confirmed on the device:** Connect IQ data fields can be added to the swim
   profiles on the Vivoactive 5, so swims are captured like any other activity.
6. **The asterisk — confirmed irrelevant:** its footnote is about something else and doesn't
   affect this rule.
7. **Age bands — assumed:** the same thresholds for every age group (#012).

## Risks and rollback

- **Over-scoring** is the new failure mode. A wrong sport-type assumption turns walks into 100
  points each. It is bounded by best-session-per-day (at most 100 extra a day), and `ok_speed` in
  the log makes every speed-scored session easy to find and check against the tally.
- **Changing classify's early returns** could alter existing HR results. The existing boundary
  tests must pass unchanged; tie-break and reason precedence are pinned by tests.
- **Memory:** one extra small array and two cached numbers; `getProfileInfo()` is called once per
  activity, not every second.
- **GPS distance drift** makes a borderline session flaky. That can't be fixed, and the log records
  distance so a divergence can be explained.
- Stored data is unchanged and the log only gains trailing columns, so rollback is a revert.

## Verification

<!-- Filled in as the work happens. -->
