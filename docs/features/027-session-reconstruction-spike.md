# 027 — Session reconstruction spike

**Status:** closed by decision (D-032, 2026-10-01). The app and tooling were built; the verdict was not reached.
**Roadmap:** ROADMAP.md #027 · **Area:** platform
**Branch:** `chore-reconstruction-spike`

## Goal

Find out, with real sessions from the Vivoactive 5, whether a **device app with no data field**
can score a finished workout exactly as the field does. It would rebuild the session afterwards:
the activity's window from `UserProfile.getUserActivityHistory()`, its average heart rate from
the watch's HR sensor history, woken by `Background.registerForActivityCompletedEvent()`.

This one answer decides the product's shape (D-028). Complications can't carry the field's data
to another app (D-026), and recording workouts inside our own app is ruled out (D-030). So a
glance showing the week's workout points (#016) is only possible if reconstruction is faithful.
A reconstructed number that is close but wrong is worse than none (VISION: *reproduce the
programme's own tally*). The spike therefore has to produce a **go / no-go decision against
criteria fixed before any data is seen**, not a demo.

Why now: it blocks the design of #016 and #018's display, and it runs alongside the wear test
(#008) without touching the field.

It is **not** the rejected intensity-minutes proxy (D-018). That one had no session boundaries,
so two brisk walks looked like one workout. Reconstruction takes each session's own start and
duration from the watch's activity history and averages HR over exactly that window.

## Questions the spike must answer

Each gets a recorded answer, with numbers, in [Verification](#verification).

| # | Question | Why it matters |
|---|---|---|
| Q1 | **Trigger.** Does `onActivityCompleted` fire in the background for every saved activity, from every profile? Does it fire for a **discarded** activity? How long after save? Are `:sport` / `:subSport` correct? | A missed trigger is a silently lost session (VISION principle 3). A fired discard is a phantom session. |
| Q2 | **Activity history.** When the trigger fires, is the new activity already in `getUserActivityHistory()`? How many entries are kept? Does `startTime` match the FIT start (±2 s)? Is `duration` **elapsed** or **timer** time? Do `distance` and `type` match the FIT session? | The session window, D-004's elapsed duration, D-008's day-by-end and D-023's speed test all depend on it. |
| Q3 | **HR history.** For `SensorHistory.getHeartRateHistory()` and `ActivityMonitor.getHeartRateHistory()`: sample interval **during** an activity and **outside** one; how far back each goes; how invalid samples appear; whether the whole session window is still present when read at completion; what a reboot does. | It sets the ceiling on accuracy, and how late a catch-up can still succeed. |
| Q4 | **Fidelity — the decision.** How far is the reconstructed average HR from the FIT file's `avg_heart_rate`, for each estimator? Do the reconstructed **points** equal the field's points for the same session? | Points agreement is VISION's measure; HR error is how close to a tier boundary it can be trusted. |
| Q5 | **Speed workouts.** Can the speed tier (D-023) be scored from history alone: `distance` plus a duration that is timer time, or an honest fallback when only elapsed time is available? | A run that qualifies on speed but not HR is 100 points (the 15 Sep wear-test run). |
| Q6 | **Budget.** Peak memory and wall time of the background task for a short and a 90+ minute session, against 64 KB and 30 s. Storage bytes per session. | A task killed halfway is a lost session. |
| Q7 | **Robustness.** Back-to-back activities; an activity when the app hasn't been opened for days; a reboot before an activity; a missed trigger caught by the periodic catch-up (and how late it still has HR). | The real app needs a recovery path, not just the happy path. |
| Q8 | **Steps.** Does `ActivityMonitor.getHistory()` cover the whole Saturday-to-Friday week? Does it ever include today? Do `startOfDay` values align with local midnight? Do daily steps match Garmin Connect's daily totals, and the days the programme paid step points? | #018 depends on it, and it's almost free to check here. |
| Q9 | **Glance budget.** Peak memory of a minimal glance that reads a stored week summary and today's steps and draws them, against 64 KB. | Tells #016 whether its glance design fits. |
| Q10 | **Coexistence.** With the field and the spike app both installed, does the field still capture every session (a clean `Check-Watch.cmd`)? Is there a noticeable battery cost? | The hybrid shape (D-028) runs both. |
| Q11 | **Does the activity history ever gain a new activity?** Not "is it there yet when the trigger fires" (Q2), but whether an activity recorded today appears in `getUserActivityHistory()` at all, ever, and how long it takes. | Added 20 Sep 2026: the first pull found 8 entries, all from May 2025, unchanged over two days, while the watch held 20 activities from Aug–Sep 2026. If the history never updates, nothing downstream can save reconstruction. **This is the gate.** |
| Q12 | **Can the spike record its own findings?** Lines logged per session against the watch log's rotation and the 150-line Storage buffer; whether background `println` reaches the file; what a Storage write does when it throws. | Added 20 Sep 2026: the first two days lost every `RECON` line, and the buffer's oldest-first eviction would have dropped the raw samples *and* both SensorHistory estimators before the ActivityMonitor tail. A lost line is a lost wear day. |

## The gate: Q11 before any wear days

**Run this before the session protocol, and stop if it fails.** One short activity, then
`Check-Watch.cmd` and `py tools/spike_reconstruct.py`, which prints an *Activity history
freshness* block naming every activity recorded since the log begins and whether it ever reached
the history.

- **Passes** — the activity appears in `getUserActivityHistory()`, with a plausible start and
  duration: carry on to the protocol.
- **Fails** — it never appears, over at least 24 hours and several hourly catch-ups: the spike
  stops here at **NO-GO**, because there is nothing to rebuild a session from. Record it as such,
  with the follow-up taken, rather than spending 7–10 days of wear proving it again.

The criteria below stay exactly as they were fixed; the gate only decides whether there is any
point collecting the data they judge.

## Decision criteria (fixed now, before data)

**Truth.** Inputs: the FIT session message (`start_time`, `total_elapsed_time`,
`total_timer_time`, `total_distance`, `avg_heart_rate`), which is what the watch records and
what the programme is assumed to receive. Points: the field's `SESSION` line, scored on the watch
by `Classifier`. Reconstructed points are also scored on the watch by the same `Classifier`, so
nothing is re-scored on the PC (D-015).

**Estimators.** Each one is computed and scored on the watch for every session, so the choice is
made by data:

| Id | HR source | Average |
|---|---|---|
| `SH-M` | `SensorHistory` | plain mean of valid samples with `start ≤ t ≤ start + duration` |
| `SH-T` | `SensorHistory` | time-weighted mean: each sample holds until the next, clipped to the window |
| `AM-M` | `ActivityMonitor` | plain mean, same window |
| `AM-T` | `ActivityMonitor` | time-weighted mean, same window |

A window with no valid samples gives **unknown** (`no_hr`), never zero (principle 5).

**Holdout, so the estimator isn't chosen by the data that judges it.** The first **8** qualifying
sessions, in time order, are the tuning set: pick the one estimator (and nothing else) that does
best there. The remaining sessions, **at least 7**, are the holdout, and the verdict is taken
on the holdout alone. The choice is recorded in Verification before the holdout is analysed.

**Verdict for the chosen estimator on the holdout:**

- **GO:** Q1's trigger (or the catch-up) captured **every** saved activity; **every** session's
  reconstructed points equal the field's; and the absolute HR error is **≤ 1 bpm on every**
  session. The app may show reconstructed workout points as firm numbers.
- **CONDITIONAL GO:** capture is complete; points match on every session whose FIT average HR is
  more than **E bpm** from a tier boundary, where E is the largest error seen (E ≤ 3 bpm); sessions
  inside that band are the only mismatches. The app could show those as "near a tier boundary"
  rather than a firm number. **This needs the user's explicit sign-off**, because it trades
  VISION's "close but wrong" rule for coverage.
- **NO-GO:** anything else, including any mismatch outside the band, an error above 3 bpm, or an
  activity that neither trigger nor catch-up captured. Workout points then can't come from a
  device app. Record which of the follow-ups below is taken.

On a speed-only session (Q5), "points match" includes the speed tier. If history can't give timer
time, the speed test uses elapsed time. That can only under-score a paused run, never over-score
it, and every under-score counts as a mismatch.

**Tier boundary** (for CONDITIONAL GO): the bpm at which the session's rounded HR % (D-024)
crosses into another tier for the logged max HR. The watch logs it alongside each result (see the
log format), so the PC tool never works out tiers itself.

## Not in scope

- The real glance, week view, settings or any UI beyond a debug list (#016).
- Step **points** or any rule change (#018). Q8 only checks the raw data.
- The monorepo restructure (#028). The spike borrows the shared rule files in place (Approach).
- Manual session entry (#029), other devices (#022), store packaging (#021).
- Changing the field's behaviour. The field keeps capturing throughout, as the reference.
- Production quality. The spike app is never deployed to anyone else and is removed or promoted
  when the decision lands.

## Acceptance criteria

The spike is done when a decision can be made, **not** when reconstruction passes.

- [ ] The spike app builds strict (`-l 3`) for the VA5, sideloads alongside the field, and shows
      up in the apps list with a debug view. On the watch.
- [ ] The field's behaviour is unchanged: `./Check-Repo.cmd -MonkeyC` passes with every existing
      field test, before and after the shared-file changes.
- [ ] The estimator unit tests below pass. `Sim.cmd test` on the spike project.
- [ ] `py tools/test_spike_reconstruct.py` passes, covering FIT record parsing, spike-log parsing,
      matching, error statistics, the tuning/holdout split and the verdict rules.
- [ ] At least **15** activities are recorded over at least **7** days, covering every row of the
      [session protocol](#session-protocol). On the watch.
- [ ] Every question Q1–Q12 has a numeric or yes/no answer in Verification.
- [ ] The gate (Q11) is answered before any wear day is spent on the protocol.
- [ ] `py tools/spike_reconstruct.py` prints the per-session table, per-estimator summary and the
      verdict. It's quoted in Verification.
- [ ] The decision is recorded: a new DECISIONS entry resolving D-028, ROADMAP rows updated
      (#016, #018, #028), and `docs/PLATFORM.md` updated with every fact the spike measured.
- [ ] No personal data is committed: the spike's log file name is gitignored and covered by
      `repo_checks.py`'s private-file check.

## Approach

### Spike app: `spikes/reconstruct/`

A separate Connect IQ project with its own `manifest.xml` (`type="watchApp"`, a **new** app ID,
VA5 only, `minApiLevel` 3.3.0) and its own `monkey.jungle`. Permissions: `Background`,
`SensorHistory`, `UserProfile`. Name it generically, for example "Recon Spike" (D-017).

- **Background (`(:background)` ServiceDelegate).**
  - `onActivityCompleted(info)`:
    1. Log `COMPLETED`.
    2. Read the newest few `getUserActivityHistory()` entries and log each as `UAH`.
    3. For the newest entry not already processed (Storage key `"done"`, a short list of start
       epochs), read both HR histories over `[start − 5 min, now]`. Log the samples inside the
       window as `HRS`.
    4. Compute the four estimators, score each with `Classifier.classify` using `MaxHr.current`,
       and log `RECON` per estimator.
    5. Log `BUDGET` (used memory, elapsed ms). Mark the entry done.
  - `onTemporalEvent()` every **60 min** (catch-up and probe):
    - Run the same processing for any unprocessed history entry, logging `CATCHUP` instead of
      `COMPLETED`.
    - Log `HRPROBE` for each source: sample count, oldest and newest sample time, median interval.
    - Once a day, log `STEPS` for today and every history day.
- **Foreground.** A plain list of the last few `RECON` results, and a button that logs `STEPS`
  and re-runs the probe on demand. Settings: reuse the field's property keys (`birthYear`,
  `birthMonth`, `birthDay`, `maxHrOverride`) so `MaxHr.current` works unchanged. Set them to the
  same values as the field's.
- **Glance (`(:glance)`, Q9).** Draws the latest `RECON` points and today's steps from Storage.
  Logs `GLANCE` with peak used memory.
- **Fallback if `System.println` from the background never reaches the log file** (check this on
  day one): append the same lines to a capped Storage buffer. The foreground dumps and clears it
  when opened. Record which path was used.

### Shared rule code, borrowed, not copied

D-015 forbids a second scoring implementation, so the spike compiles the field's own
`Classifier.mc`, `PointsConfig.mc`, `MaxHr.mc` and `NumberRange.mc`.

- Move those four files to `source/shared/`. The field's `base.sourcePath = source;test` picks up
  subdirectories, so the field build needed no change (**checked first**, as planned).
- **Corrected during the build.** The plan above said "add `(:background)` and `(:glance)`
  annotations to the shared modules … annotations don't change a data field's behaviour". That is
  false, and the spike measured it: a background service cannot call un-annotated code, but the
  annotation in the field's own sources makes the compiler treat the *field* as a background
  application, demanding the `Background` permission and pulling `PointTallyApp` and the settings
  menu into background scope. The errors are recorded in `docs/PLATFORM.md`.
- So the rules stay un-annotated in `source/shared/`, and `tools/spike_shared.py` generates
  `(:background)` copies into a gitignored `spikes/reconstruct/gen/shared/` at build time
  (inserting nothing but the annotation). The spike's jungle uses `gen/shared;source;test`.
  Recorded as **D-031**, amending D-029; #028 inherits it.
- **Rejected:** copying the files into the spike, which is two implementations on day one.
  **Rejected:** a Monkey Barrel, which is more ceremony and memory than a throwaway needs, and is
  #028's call. **Rejected:** the field carrying the `Background` permission and annotations
  throughout, which changes the shipped field mid-wear-test. **Rejected:** scoring in the spike's
  foreground instead of its background service, which would move scoring away from the moment of
  capture that this spike exists to measure.

### Estimators: a pure `HrWindow` module in the spike

`HrWindow.mean(samples, start, end)` and `HrWindow.timeWeighted(samples, start, end)` take an
array of `[epoch, bpm]` pairs, already filtered of invalid values, and return a `Float` or `null`.
The window is inclusive at both ends. Time-weighted: each sample's weight is the overlap of
`[its time, next sample's time)` with the window. The last sample holds until the window's end.
A sample before the window that holds into it counts for the overlapping part. No device access,
so it is fully unit-tested:

A sample holds forward for at most `MAX_HOLD_SEC` (300 s), which the tests forced out: without a
staleness limit, "the last sample holds until the window's end" let a reading from hours earlier
fill a window with no samples in it at all, which is exactly the "close but wrong" number VISION
rules out. Time no sample stands for is left out of the average instead.

- `hrWindow_meanOfSamplesInsideWindow`
- `hrWindow_samplesOutsideWindowIgnored`
- `hrWindow_boundarySamplesInclusive`
- `hrWindow_emptyWindowIsUnknown` (returns `null`, never 0)
- `hrWindow_timeWeightedUnevenIntervals` (a 10 s sample at 100 and a 110 s sample at 160 average
  155, not 130)
- `hrWindow_timeWeightedClipsFirstAndLastSample`
- `hrWindow_priorSampleHoldsIntoWindow`
- `hrWindow_singleSample`
- `hrWindow_unsortedInputHandled` (the SensorHistory iterator is newest-first by default)
- `hrWindow_staleSampleDoesNotHoldForever` (added: the staleness limit above, and that a gap
  between samples is a gap rather than a plateau)
- `hrWindow_medianIntervalOfSamples` (added: the median gap `HRPROBE` reports)
- `recon_scoresThroughClassifier` (a reconstructed summary for the 12 Sep and 15 Sep wear-test
  sessions gives the same points as their logged `SESSION` lines)

### Log format (spike log only)

One CSV line per record, prefixed like the field's lines. Epochs are UTC seconds; `-1` means
unknown.

```text
COMPLETED,<now>,<sport>,<sub_sport>
CATCHUP,<now>,<start>
UAH,<now>,<index>,<start>,<duration_s>,<distance_m>,<type>
HRS,<start>,<source sh|am>,<sample_epoch>,<bpm>
RECON,<start>,<estimator>,<n_samples>,<avg_hr_x10>,<duration_s>,<distance_m>,<sport>,<max_hr>,<points>,<reason>,<lower_boundary_bpm_x10>,<upper_boundary_bpm_x10>
BUDGET,<start>,<used_bytes>,<peak_bytes>,<elapsed_ms>
HRPROBE,<now>,<source>,<count>,<oldest>,<newest>,<median_interval_s>,<requested_s>,<capped 0|1>
HRGAPS,<now>,<source>,<gaps per bucket: <=1,<=2,<=5,<=10,<=15,<=30,<=60,<=120,<=300,>300 s>
UAHN,<now>,<entries offered>,<we stopped asking 0|1>
TRUNC,<start>,<source>,<samples kept>
STOREFAIL,<now>,<which write threw>
STEPS,<now>,<start_of_day>,<steps>,<step_goal>,<is_today 0|1>
GLANCE,<now>,<peak_bytes>
```

Added while building, and parsed by the PC tool:

```text
MAXHR,<now>,<max_hr>,<source live|stored|none>   which max HR scored, and where it came from
REGISTER,<now>,<temporal_minutes>                the background events were registered
REGISTER_FAIL,<now>,<message>                    ... or could not be
SKIP,<start>,<why>                               a history entry that can't be reconstructed
DUMP,<now>,<lines>,<dropped>                     the foreground emptied the Storage buffer
BUF,<any line above>                             a line recovered from that buffer
```

`BUF,` lines are the fallback for `System.println` not reaching the log file from a background
process (unknown until day one on the watch). Every line is buffered in Storage as well as
printed; the foreground dumps the buffer when opened, and the PC tool strips the prefix and
drops exact duplicates, so a line that arrived both ways is counted once.

`HRPROBE` reads the history **newest first** and streams it, so its span and its "how old is the
newest sample" are the watch's limits: the first version read oldest first and stopped at a
400-sample cap, which made every probe report the same 6.65 h span and a newest sample 81 minutes
old — its own cap, reported as if it were the watch's. `capped` says when the probe stopped
early, so the number can never be mistaken for a limit again. `HRGAPS` is the distribution the
median hides, and answers the one thing that sets the ceiling on Q4: whether the watch samples
faster during an activity than the 60 s it uses at rest.

The boundary columns are the average HR (×10) at which the session would move down or up a tier,
worked out on the watch by probing `Classifier.classify` with the other inputs held, so the PC
tool never re-implements tiers. They are `-1` if there is no tier in that direction.

### PC analysis: `tools/spike_reconstruct.py`

Stdlib only, like the other tools, and reusing `fit_session.parse`. It reads `watch_data\fit\`,
the field log and the spike log (`pull_watch.ps1` already copies `LOGS\*`).

- Extend `fit_session.py` to decode **record** messages (global 20: `timestamp` 253,
  `heart_rate` 3), so the report can also show the true per-second mean. That tells us whether
  errors come from sampling or from how Garmin averages.
- Match each FIT activity to its `COMPLETED`/`CATCHUP`, `UAH`, `RECON` lines and the field's
  `SESSION` line by start time (±2 s, as `check_sessions.py` does).
- **Per-session table:** start, sport, FIT elapsed/timer, UAH duration (and which one it equals),
  FIT distance vs UAH distance, FIT avg HR, per-second mean, sample count and each estimator's
  avg HR and error, field points, each estimator's points, distance to boundary, trigger path
  (`completed`, `catchup` or `missed`).
- **Per-estimator summary:** n, points-match rate, mean and max absolute error, error histogram
  (≤1, ≤2, ≤3, >3 bpm).
- **Verdict:** `--tuning-count 8` (default) splits by time; `--estimator <id>` names the choice
  made on the tuning set; the tool applies the rules above to the holdout and prints `GO`,
  `CONDITIONAL GO (E = x bpm)` or `NO-GO` with every failing session listed. Without
  `--estimator` it prints the tuning summary only, so the holdout can't be peeked at by accident.
- **Also reported:** Q1 latency and discard behaviour (a `COMPLETED` with no FIT file), Q3 probe
  statistics, Q6 budget maxima, Q8 step table per programme week.
- Writes `watch_data\spike_report.txt` (gitignored).

Tests in `tools/test_spike_reconstruct.py`, building small FIT byte streams and log text in
memory, as `test_check_sessions.py` does: record-message decoding; each line type parses;
unknowns stay unknown; matching tolerance; error statistics; the tuning/holdout split is by time
and holds exactly 8; each verdict branch (GO, CONDITIONAL GO with E, NO-GO on a mismatch outside
the band, NO-GO on a missed activity, NO-GO on E > 3); refusing to print a verdict without
`--estimator`.

### Tooling touched

- `tools/deploy_watch.ps1` / `Deploy-Watch.cmd`: a `-Project spikes/reconstruct` option (default:
  the field) that builds and copies that project's `.prg`.
- `tools/sim.ps1`: the same option for `build` and `test`.
- `tools/ci/conventions.py` and `CONTRIBUTING.md`: a `spike` scope.
- `.gitignore` and `repo_checks.py`: the spike's log file name as private.
- CI keeps building only the field; the spike is built and tested locally.

### Session protocol

Wear both apps through normal life **and** make sure these happen at least once. Note the
details in a private notes file under `watch_data\` (gitignored), not in the repo.

| Id | Session | Answers |
|---|---|---|
| P1 | Steady walk, 35+ min | Q2, Q4 baseline |
| P2 | Run, 30+ min, with a **3+ minute pause** | Q2 elapsed vs timer, Q5 |
| P3 | Strength or intervals, 20–40 min (spiky HR) | Q4 worst case for sparse samples |
| P4 | **Boundary** session held near a tier edge (for max HR 196: about 116–120 bpm, the 59–61% band), 30+ min, at least **3 times** | Q4 where it matters |
| P5 | Long session, 90+ min | Q3 retention within one session, Q6 budget |
| P6 | Short session, under 15 min | Q4: no false points |
| P7 | Two activities back to back, under 10 min apart | Q1, Q7 |
| P8 | An activity that is **discarded** | Q1 discard behaviour |
| P9 | Watch rebooted, then an activity within the hour | Q3 power cycle, Q7 |
| P10 | A ride of 30+ min (speed tier), if a bike is available | Q5 |
| P11 | A day where the app isn't opened at all | Q7 catch-up, Q10 |

Also: log steps for **at least 5 days**, and write down Garmin Connect's daily step totals for
those days, to compare (Q8).

### Order of work

1. Move the shared files and add annotations; field tests green. Make this the first commit, so
   it can be reverted on its own.
2. `HrWindow` and its tests.
3. The background task, log lines and the println check on the watch (day one: one walk).
4. Catch-up, probe, steps, glance.
5. `fit_session.py` record decoding, `spike_reconstruct.py` and tests.
6. **The gate.** One short activity, a pull the same day and another the next, and read the
   *Activity history freshness* block. Stop here if it fails (see [The gate](#the-gate-q11-before-any-wear-days)).
7. Wear through the protocol (7–10 days), pulling with `Check-Watch.cmd` every day or two, so a
   broken log is caught early rather than at the end. Read the *Instrumentation health* block on
   every pull: dropped buffer lines, `TRUNC` windows or `STOREFAIL` lines mean the days being
   worn are not being recorded.
8. Choose the estimator on the tuning set, write it in Verification, then run the verdict.
9. Record the decision (DECISIONS, ROADMAP, PLATFORM) in the same PR.

Timebox: about 2 days of build, 7–10 days of wear, half a day of analysis. If the build overruns 4
days, stop and report what's blocking rather than cutting a question.

## Open questions

- **Does the programme score FIT `avg_heart_rate`, or its own average from the HR samples?**
  Assumed the former, as the field's agreement with the tally so far suggests. The per-second mean
  in the report shows whether the two ever differ enough to matter.
- **Background `UserProfile` / `Properties` access** for `MaxHr.current`. Assumed available. If
  not, score with the max HR the foreground stored last time it ran, and log that as the source.
- **Does `source`'s sourcePath include subdirectories?** Assumed yes (Approach, step 1). Checked
  first.
- **A 60-minute catch-up** is assumed frequent enough given about 4 h of HR history. Q3's
  retention measurement confirms or shortens it.
- **Where did the May 2025 activities come from?** They are the user's own, but the watch was not
  new then, so they may have arrived with a restore from Garmin Connect at setup rather than from
  the watch's own recording. Either way the history has not moved since. Q11 decides whether that
  matters.
- **Are the two HR sources the same data?** Every probe so far gave `sh` and `am` an identical
  count, span and interval. If the first real session's `HRS` lines agree sample for sample, the
  four estimators are really two, and the tuning set is larger than the choice needs.
- **Does a 60 s sampling interval leave room for a GO at all?** A 32-minute session is about 32
  samples. If the interval does not tighten during an activity (`HRGAPS` says), the error against
  the FIT file's own average may exceed the 1 bpm GO bar for reasons no estimator can fix. Worth
  knowing from the first session rather than the fifteenth.

## Risks and rollback

- **Disturbing the wear test (#008).** The shared-file move changes the field's sources, not its
  behaviour. Existing tests must pass before redeploying. If in doubt, don't redeploy the field
  during the wear week: the spike app is separate and needs no field redeploy.
- **Battery.** A 60-minute temporal event and one wake per activity are light. Q10 records it;
  lengthen the interval if needed.
- **Personal data.** Raw HR samples and step counts are personal; they stay in `watch_data\` and
  the gitignored spike log.
- **Bias.** Choosing the estimator after seeing all the data would make the verdict meaningless.
  The fixed holdout and the tool's refusal to print a verdict without `--estimator` guard it.
- **A GO that's really luck.** 7 holdout sessions far from any boundary prove little, which is why
  P4 has to happen at least 3 times, and the report shows distance to boundary for every session.
- **Rollback:** delete `spikes/reconstruct/` and the spike tooling options; `git mv` the shared
  files back if #028 doesn't adopt them.

## Verification

<!-- The build half is filled in. The wear days, the estimator choice, each Q1–Q10 answer and the
verdict follow in a second PR, as agreed with the user. -->

### Build (2026-09-16)

Order of work steps 1–5 are done; steps 6–8 (wear, choose the estimator, record the decision)
need the watch and the wear days.

**Platform findings, which changed the approach.** Measured against SDK 9.2.0 and recorded in
`docs/PLATFORM.md` with the exact compiler errors:

- A jungle's `sourcePath` **does** include subdirectories, so moving the four rule files to
  `source/shared/` needed no jungle change (the spec's first open question).
- A background service cannot call un-annotated code, *and* the `(:background)` annotation cannot
  live in the field's own sources. The spec's assumption that "annotations don't change a data
  field's behaviour" was wrong. Resolved with generated annotated copies (**D-031**), chosen by
  the user; see the Approach section.
- Several annotations go in one list, `(:background, :glance)`; an un-annotated declaration is
  foreground-only. An app class marked `(:background)` has every method checked against all three
  scopes, so the foreground-only ones carry
  `(:typecheck([disableBackgroundCheck, disableGlanceCheck]))`.
- The manifest app type is `watch-app`, not `watchApp`.

**Field unchanged.** `./Sim.cmd test`: **33 passed, 0 failed** — every existing test, before and
after the move, with no edit to any field source file. `py tools/ci/repo_checks.py` passes (its
rules check now reads `source/shared/PointsConfig.mc`).

**Spike app.** `spikes/reconstruct/`, its own app ID and `watch-app` manifest (VA5,
`minApiLevel` 3.3.0, permissions `Background`, `SensorHistory`, `UserProfile`), builds strict
(`-l 3`): `./Sim.cmd build -Project spike`. `./Sim.cmd test -Project spike`: **12 passed, 0
failed** (`hrWindow_*`, `recon_scoresThroughClassifier`).

- `recon_scoresThroughClassifier` scores rebuilt summaries of the 12 Sep walk (300, `ok`) and the
  15 Sep run (100, `ok_speed`) through the shared `Classifier`, and an unknown HR as `no_hr`.
- The estimator tests forced one design change: a sample holds forward for at most 300 s, so an
  empty window stays unknown instead of being filled by a stale reading.
- Choices made while building: the reconstructed average is rounded to the nearest bpm before
  scoring (the FIT file's own average is an integer) while the log keeps the unrounded value ×10;
  the history's single duration is used as *both* timer and elapsed time, which can only
  under-score a paused session; tier boundaries are found by probing `Classifier` on the watch, so
  the PC tool never works out tiers itself; and the glance deliberately has no rule code in
  glance scope, which is what Q9 measures.

**PC tooling.** `py tools/test_spike_reconstruct.py`: **28 passed**. It covers FIT record
decoding (including that `parse()` still yields no records by default, so `check_sessions.py`
stays fast), every spike log line type, unknowns staying unknown, `BUF` de-duplication, the ±2 s
matching tolerance, the error statistics, the tuning/holdout split being by time and holding
exactly 8, all six verdict branches (GO, CONDITIONAL GO with E, NO-GO on a mismatch outside the
band, NO-GO above 3 bpm, NO-GO on a missed activity, NO-GO on a session with no reconstructed HR,
and NOT ENOUGH DATA), the refusal to print a verdict or even summarise the holdout without
`--estimator`, and the generated shared copies being current.

**Not yet verified** (needs the watch, and it is what the wear days are for): that
`onActivityCompleted` fires at all and for every profile, whether `System.println` reaches
`RECONSPIKE.TXT` from the background, the real memory and time cost of a wake, the glance's peak
memory, and every Q1–Q10 number.

### First wear week (20–27 Sep 2026): nothing usable, from spike bugs

Pulled 27 Sep: 3 new activities (20 Sep soccer, 22 Sep training, 27 Sep soccer) and a log
covering only the last ~10 hours. The report said **GATE FAILED** (0 of 16 activities ever
reached the history). That verdict was wrong. Three spike bugs, not the platform:

1. **Q11 (the gate) was read from the wrong end.** The history iterator returns **oldest
   first**, and the spike stopped at 25 entries, so it only ever saw May–Jul 2025. The history
   *does* update: each new activity pushed the oldest entry off the front (index 0 went from
   13 May to 15 May 2025 after two activities, then to 21 May after the third). The hourly
   catch-up spent every wake "rebuilding" May 2025 entries (`no_hr`). The report's
   `first_seen()` also took those entries' starts, which put a year of activities in the table.
2. **The hourly probe tripped the watchdog.** Three `Code Executed Too Long` crashes (19:39,
   20:39, 21:39 local), in `HrHistory.logProbe`, which walked up to 5,000 samples per source.
   The budget is far smaller than assumed: a later manual probe died after ~700 samples of one
   source. A crash loses the whole wake.
3. **The log kept ~10 hours of the week.** Background `println` never reached the file (Q12:
   the Storage buffer is the only path). The buffer held ~3 hours of hourly wakes (25 `UAH` + 8
   `STEPS` lines each), the file rotates at ~5 KB, a single dump was bigger than that, and the
   dropped-line counter restarted at 0 every wake — so the health block said "none were dropped".

What survived: `COMPLETED` fired **4 s** after the 27 Sep soccer ended, sport 7 (Q1, n = 1).
HR history at rest: 60 s interval (Q3). Background peak memory 27 KB, glance 22 KB (Q6, Q9).

Separate from the spike: the **field is not on the soccer profile**, so both soccer sessions
are MISSING from the wear test (#008).

**Fixes (27 Sep):** walk the whole history and keep the newest 5 (`UAH` logged only when it
changes, `UAHN` gives the total); skip entries older than 7 days; rebuild each session as a
resumable **job** of at most 500 samples per wake (`HrAccumulator`, state in Storage), with the
temporal event at 5 minutes while a job is pending, a failed chunk retried at half size and then
`ABANDON`ed as unknown; flush the log before the probe; probe one source per wake, capped at
1,500; `STEPS` once a day; no raw `HRS` lines; the dropped count kept in Storage; the glance dumps
the buffer whenever it's shown, so the app never needs opening. New lines: `CHUNK,<start>,
<source>,<samples>,<more 0|1>,<used_bytes>,<ms>`, `WINDOW,<start>,<source>,<samples>,<duration_s>,
<wakes>` (samples per second inside a session, Q3) and `ABANDON,<start>,<source>,<samples>`.
The report now prints the hours the log covers, any silence over 2 h as **LOST LOG**, and the
spike's crashes from `CIQ_LOG`.

**Glance (added at the user's request, 27 Sep).** So the spike is worth wearing while it
measures, its glance shows this week's points against the weekly goal as a bar that turns green
at the goal, and the week's steps. Each day is the better of its step points and its best
rebuilt session (D-027), scored in the background by the shared `Classifier` (step tiers added to
`PointsConfig`, `Classifier.stepPoints` / `dayPoints`, tested in the field's suite). A session
that couldn't be rebuilt shows as `+?`, never 0. It is still the throwaway spike, not #016: its
workout points are exactly what the verdict is judging.

**Offline check (from `br/friendly-euler-4v1znn`'s #030, check 1).** The FIT files' own HR
records, sampled every N seconds and compared with the FIT `avg_heart_rate`, for the 11
sessions of 20+ minutes:

| Sampling | Mean \|error\| | Max | Over 1 bpm | Over 3 bpm |
|---|---|---|---|---|
| Records as stored (1–5 s), time-weighted | 0.47 | 2.49 | 1 | 0 |
| Every 60 s | 0.93 | 3.16 | 4 | 1 |
| Every 120 s | 1.51 | 3.91 | 5 | 2 |

**The interval is 60 s, during activities too** (a manual probe after the fixed build went on:
707 samples over 12 h including the 81-minute soccer game, all 60 s apart but one). So the
second row is the realistic ceiling: GO (every session within 1 bpm) is out of reach, and the
one session over 3 bpm would make even CONDITIONAL GO fail. The wear days now mostly confirm
this on `SensorHistory` itself; #031 (the field's own week view) is the likely fallback.

**Second deploy (27 Sep, same evening).** The glance was too cramped: it now shows only the
total, goal and bar. The app's debug items (manual catch-up, probe — which crashed with the
watchdog — and dump) are gone; opening the app now catches up on its own, and "This week" shows
each day's points and whether steps or a workout earned them.

**Next:** the gate. One short activity with the fixed build, then a same-day pull.

### Second pull and closure (1 Oct 2026)

Pulled 1 Oct: 4 activities in the week from Sat 26 Sep (27 Sep soccer, 28 Sep run, 29 Sep
training, 1 Oct run). The log covered only 30 Sep 12:52 to 1 Oct 18:50 again (64 `GLANCE` lines
took much of the ~10 KB), so only the 1 Oct run has `RECON` lines.

- **1 Oct run:** `COMPLETED` 3 s after the end (Q1). The history's duration of 1809 s is the
  **timer** time, not elapsed time, and its distance of 5228 m matched the FIT file's 5229 m
  (Q2). Rebuilt averages: 112.1 (SH-M, AM-M) and 111.6 (SH-T, AM-T), against the FIT file's 114.
  That's an error of −1.9 to −2.4 bpm from 30 samples, one per 60.3 s, inside the session (Q3,
  Q4). All four estimators scored it **100, `ok_speed`**. That's right by the rules (10.4 km/h
  over 30:09). The field logged 0, `below_tiers`, because the field on the watch is a build from
  before speed scoring (Q5).
- **Budget:** background peak 28,848 bytes and 685 ms, glance peak 26,336 bytes (Q6, Q9).
- **Crashes:** two more watchdog crashes in the hourly probe (`logProbe` on 29 Sep, `bucketFor`
  on 1 Oct), so even the 1,500-sample cap is too slow.
- **The glance's week:** 450, the same as a hand count from the FIT files and the step history
  (Sat 50 from steps, Sun 200 from soccer, Mon 100 from speed, Tue 0, Wed 0, Thu 100 from speed).
  The field logged 0 for the same week: it isn't on the soccer profile, and it can't score speed.

**Calibration for a tentative band.** Every ≥ 20-minute FIT session on hand (21) was resampled
every 60 s at 12 different offsets and compared with its FIT average (252 rebuilt averages):
mean |error| 0.73 bpm, p95 2.27, max 3.16, mean signed error −0.09. A fixed ±3 bpm band covers
99.2% of them, and ±4 bpm covers 100%. Bands worked out per session from its own samples
(SD/√n, or successive differences) were no better. Recorded in D-033.

**Closed by decision, not by verdict.** The user made the glance app the product (D-032) on the
strength of this week. The pre-registered verdict was never reached: 1 usable session, not 15.
The evidence it would have used points to CONDITIONAL GO at best. The user's sign-off for that is
D-032, and D-033 keeps VISION's "close but wrong" rule by never showing a session near a tier
line as firm. Q7, Q8 (Garmin Connect's daily step totals) and Q10 are still open, and pass to
#032's quality monitoring. The spike code passes to #028 and #016.
