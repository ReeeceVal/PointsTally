# 032 — Quality monitoring

**Status:** building: part A done, part B built (awaiting the wear check)
**Roadmap:** ROADMAP.md #032 · **Area:** tooling
**Branch:** `chore-quality-report` (part A, PC), then `feat-health-screen` (part B, watch)

## Goal

Know the glance app is right without the field, both on the PC and on the watch. On the PC, the
spike report becomes a permanent quality report. It compares every rebuilt session with its FIT
file, keeps a ledger across pulls so the evidence builds up even though the watch's log rotates,
and measures the tentative bands (D-033, D-036) against that evidence. On the watch, a health
screen tells the user, in plain words, whether the app is keeping up. That screen matters most
for store users, who have no logs and no PC (VISION: silent loss is the enemy).

Now because #008 passed: two weeks matched the official tally exactly. From here, quality has to
be watched continuously, not proven once. The 11 Oct pull also showed three things the spike
report gets wrong.

## Not in scope

- **Changing the bands or adding a bias correction.** This item measures and recommends. A change
  to `REBUILT_BAND_*` in `PointsConfig` is a separate `rules` PR, with a new decision superseding
  D-036, once the evidence meets the bar (Settled with the user).
- The field's `check_sessions.py`, except where the two reports share code. The field is being cut
  down (#033), and its `SESSION` lines remain the reference only where it ran.
- Steps against the programme's daily counts (spike Q8). The tally match covers it for now.
- Notifications about health (#020): the screen is pull-only.
- Reading `CIQ_LOG` on the watch. Apps can't, so a crash is detected another way (B2).

## Acceptance criteria

**Part A: PC quality report** (`chore-quality-report`)

- [x] `py tools/quality_report.py` replaces `spike_reconstruct.py`, with the spike-only parts
      removed: estimators, tuning set, holdout and verdict, the HR probes (Q3), the history gate
      (Q11) and `GLANCE` lines. Git history keeps them. Unit test: the old fixtures still parse.
- [x] **Ledger.** Each run upserts one row per rebuilt session, keyed by start, into
      `watch_data/quality/sessions.csv` (gitignored). It holds sport, minutes, samples, the
      rebuilt average, the FIT average and per-second mean, the field's average if any, low, high
      and points, any answered window, and when it was first and last seen. A session that has
      rotated out of the log keeps its row. Unit test: two pulls with overlapping lines give one
      row per session.
- [x] **Per session:** the rebuilt average against the FIT average (error in bpm), the band it
      had, whether the FIT average was inside it, and whether the points match the points the FIT
      average would earn (from the logged boundary columns, D-015). An answered window is checked
      against the FIT average, as now.
- [x] **Calibration table** over the whole ledger, per D-036 length bucket (under 30, 30–89,
      90+ minutes): n, mean error (the bias), worst |error|, how many sessions the current band
      covered, and the narrowest whole-bpm band that would have covered them all. Once a bucket
      reaches the evidence bar, the report says so ("enough to revisit D-036"). Unit test on a
      synthetic ledger.
- [x] **Log continuity, not time gaps.** "Lost log" means a break in the `JOURNAL` sequence
      numbers between consecutive prints (the next `first` isn't the last `last + 1`), or a rise
      in the evicted count. It never comes from quiet hours. A `Write log` reprint (it starts at or
      before what was already printed) isn't a break. Unit test: the 11 Oct pull's log reports no loss.
- [x] **Health:** the latest `HEALTH` line decoded by name (last wake and what woke it, wakes,
      abandons, Storage failures, glance and background peaks, longest wake), with each peak
      against its limit. Plus any `CIQ_LOG` crash from this app.
- [x] `Check-Watch.cmd` runs the quality report after `check_sessions.py`, and saves it to
      `watch_data\quality_report.txt`.
- [x] `Deploy-Watch -Project glance` creates `TALLY.TXT` only when there's no `ReconSpike.TXT`
      in `LOGS`, because a watch that had the spike logs to that name.
- [x] `py tools/test_quality_report.py` passes, and so does CI.

**Part B: health screen on the watch** (`feat-health-screen`)

- [x] Settings gets a **Health** item, above `Write log`. It opens a read-only list:
      - **Updated:** time since the last background wake and what woke it ("12 min ago, after
        an activity").
      - **Waiting:** activities seen in the history but not rebuilt yet.
      - **Unknown:** sessions given up as unknown this week (shown as `+?`), and the total ever.
      - **To check:** tentative sessions that would change a day.
      - **Problems:** killed wakes and Storage failures, with "None" when both are 0.
      - **Memory:** app, glance and background peak, each as a % of its limit.

      Unit test on the text it builds; checked on the watch.
- [x] **Killed wakes are counted.** A wake sets a marker as it starts and clears it when it
      finishes. A wake that finds the marker set counts one killed wake, journalled as a
      `KILLED` problem line. It's the watch-side stand-in for `CIQ_LOG`. Unit test.
- [x] **Waiting** is counted by the background, which already reads the history, and stored as
      a health counter. The foreground never reads the history for this.
- [x] The app's own peak memory (`System.getSystemStats`) is recorded when the week view, check
      and manual screens open, as a new health counter. This closes #029's open memory check.
- [x] **Stale glance:** when the last wake is more than 6 hours old, the glance says so
      ("since 14:05", see Verification). It's the one health signal a store user sees without
      looking for it. Simulator (with a faked last wake) and on the watch.
- [x] The new counters appear in the `HEALTH` line, appended at the end, and the part A report
      decodes them. Old logs still parse.
- [x] Glance peak stays ≤ 40 KB and background ≤ 48 KB (#016's limits). `Check-Repo.cmd
      -MonkeyC` passes.

## Approach

**A.** Rename `spike_reconstruct.py` to `quality_report.py` and its test file to match, keeping
the parsers it shares with `check_sessions.py`. Remove the spike's estimator machinery: the
production app logs one estimator (`SH-M`). The ledger is CSV through `csv.DictWriter`, keyed on
start epoch: a row is updated when a pull has newer facts, and never deleted. The FIT side comes
from `watch_data/fit/`, which already keeps every activity it has pulled, so old sessions keep
their FIT average even after the log forgets them. The bucket edges are read from
`shared/source/PointsConfig.mc` (`REBUILT_BAND_FROM_MINUTES`, `REBUILT_BAND_BPM`) by a small
regex, so the report always measures the bands the app actually uses. `pull_watch.ps1` is
unchanged. `deploy_watch.ps1` only checks for `ReconSpike.TXT` before creating the log.

**B.** `HealthView.mc` (foreground) is a `Menu2` of non-selectable items built from
`Health.values()` and the week summary, with no new Storage reads beyond those. In `Journal.mc`,
`Health` gains `H_KILLED`, `H_WAITING` and `H_APP_PEAK`, appended before `H_SIZE`, so old
counter arrays still load (missing values read as 0). The wake marker is one Storage key,
`"waking"`, holding the start epoch. `TallyGlance` already loads `Health` for its peak counter,
so the stale line reads `H_LAST_WAKE` from there.

**Two PRs, A first.** A is independent of the watch code, needs no sideload, and fixes the
report's false alarm before the next pull. B needs a sideload and a wear check.

**Rejected:**

- *Keeping the spike report and adding to it.* Its holdout and verdict framework answered #027's
  question, and every pull now prints a "No verdict" section that means nothing.
- *Calibrating from resampled FIT files only* (the D-033 method). It measures sampling error but
  missed the steady −1.8 bpm bias that real rebuilds showed on 11 Oct, so real rebuilds are the
  evidence. Resampling can come back if a bucket stays empty.
- *Health in the glance itself.* Glance memory is the tightest budget, and only the stale line
  earns a place there.
- *A health line per wake in the journal.* That would spend the 6 KB budget on diagnostics.
  Counters already carry it.

## Settled with the user (11 Oct)

- **Evidence bar for revisiting D-036:** 10 sessions in a length bucket. The report then
  recommends the narrowest band that covered every one, plus 1 bpm. Today, by timer minutes: 0
  under 30, 8 in 30–89 and 1 at 90+.
- **The bias is measured, not corrected.** All 9 rebuilds read low (mean −1.8 bpm, worst −4.4: a 30-minute row outside its ±4 band). Reading low
  is the safe side: the week counts low ends, and a low rebuild under-scores. Correcting it would
  make more sessions tentative, which means more questions. Revisit it alongside the bands, in a
  `rules` PR.
- **Stale threshold: 6 hours.** Temporal wakes are hourly, and a long activity can delay them,
  so 6 hours flags a stalled background without false alarms after a long workout.
- **Two PRs, A then B.**

## Risks and rollback

- No effect on scoring, sessions or weeks. A reads files on the PC, and B only reads and adds
  counters.
- B adds Storage writes (the wake marker) to every wake. A failed write is a counted Storage
  failure, never a crash.
- The ledger lives in the gitignored `watch_data/`, so deleting that folder resets the
  calibration. The FIT files can rebuild the FIT side, but not the rebuilt side.
- Rollback: revert either PR. The appended counters are ignored by older code.

## Verification

**Part A (11 Oct).** `py tools/test_quality_report.py`: 43 tests pass. They cover the production
and spike `RECON` lines, every production line kind, part B's appended `HEALTH` columns, crashes
matched by file name, the bands read from `PointsConfig.mc`, the ledger (two overlapping pulls,
no blank overwrite, a CSV round trip), the calibration table and the evidence bar, capture against
the ledger, journal breaks (within a pull and between pulls through `state.txt`, reprints, quiet
days), and `main()` end to end. `Check-Repo.cmd` passes.

Run on the 11 Oct pull: 9 sessions went into the ledger, and every activity since the log begins
was rebuilt, 2–6 s after it ended. The journal has 0 breaks, so the old `LOST LOG` alarm is gone.
The only crash is the spike's 1 Oct watchdog. The calibration table shows the 30–89 min bucket
at 8 sessions with a bias of −1.9 and a worst of −4.4. **One session is outside its band**: the
8 Oct row, 147.6 against the watch's 152, outside ±4, so the report says to review D-036 now.
Its points still matched (200), because 152 is 3 bpm below the next tier line. The earlier
figures (mean −1.7, worst −4.0, all inside their bands) were measured against the per-second
mean instead of the watch's own average. They are corrected in the roadmap and the #016 spec.

Checked 13 Oct, deploying part B: `Deploy-Watch -Project glance` on the VA5, which has a
`ReconSpike.TXT`, left `LOGS` alone and created no `TALLY.TXT`.

**Part B (13 Oct), built.** `HealthView.mc` holds the screen (`HealthMenu`), its words
(`HealthText`, pure, so tested) and `recordAppPeak`. `Sim.cmd test -Project glance`: 95 tests
pass, 6 of them new (`health_*`): a stale wake mark counts one killed wake, journals `KILLED` and
is cleared; a killed wake leaves its mark, and a mark under a minute old isn't counted; Waiting
falls 3 → 2 → 0 as a three-activity history is rebuilt; a ten-counter array from before part B
still loads; the screen's text; unknown sessions are counted for this week only.

Where the build differs from the wording above, by choice:

- **Memory** is three rows (app, glance, background), each "45% of 64 KB", since one row with
  three figures doesn't fit a Menu2 sublabel. The app's limit is its own `totalMemory`; the
  glance and background use the report's 64 KB.
- **Unknown** reads "1 this week, 2 given up": this week's sessions shown as `+?`, and the
  abandons counter for "ever", the one total the app keeps.
- **Updated** reads "12 min ago (activity)": the trigger in brackets, because a `", "` literal
  crashes the SDK 9.2.0 compiler alongside `"+?"` (CLAUDE.md).
- **Killed wakes** ignore a mark under 60 s old, which could be a wake still running in the
  other process (the app opened during a background wake). The mark is written past
  `Store.put`, so the existing kill-at-every-write tests count the same writes as before.
- **Stale glance** keeps #016's suffix ("450 / 600 since 14:05", shortened to `!` when narrow)
  rather than adding a line the glance has no room for, and reads the summary's update time,
  which every wake writes, so the screens build can fake it. Only the threshold changed, from
  3 to 6 hours; the screens' `stale` state moved from 20:30 to 22:30 to stay stale.
- The peak is recorded with the counters reloaded first, so the app never saves a stale copy
  over what a background wake wrote while it was open.

CI (#38): 95 tests pass, and the screens job found 13 screens with 0 changed, the `stale`
glance included, and a glance peak of 36.4 KB of 40 (34.3 KB before). On the VA5 (13 Oct,
sideloaded from the PR): every Health row reads sensibly, and the background peak is 46% of
64 KB (29.4 KB, under 48).

Still to check with wear: "Updated" after an activity or scheduled wake, "Waiting" back to None
after a workout, a `KILLED` line if one ever happens, and the app peak in a log pull, which
closes #029's memory check. The stale glance on the watch shows only if the background stalls.

**Log pull (18 Oct), five days of part B on the VA5.**

- Activity wakes: the 13 Oct run and the 14 Oct training session each got a `COMPLETED` wake
  and were rebuilt 2–6 s after they ended. The `HEALTH` line written by each wake has Waiting at
  0, so "Waiting" goes back to None after a workout. Not yet read off the screen itself.
- Killed wakes: 0 in 526 wakes, and no `KILLED` line. The longest wake took 1,429 ms of 30 s.
- Peaks: app 71.6 KB on 13 Oct, then 79.6 KB from 15 Oct; glance 32.6 KB (36.4 KB in CI's
  capture build); background 30.7 KB, under 48. This closes #029's memory check.
- Journal: lines 1–74 with 0 breaks and nothing evicted. The only crash in `CIQ_LOG` is still
  the spike's 1 Oct watchdog.
- Ledger: 11 sessions, 2 new (13 Oct run −2.0 bpm, 14 Oct training −0.8), both inside their
  band. All 11 read low, bias −1.8. The 30–89 min bucket has 10 sessions; its worst is still the
  8 Oct row (−4.4), so the report still says to review D-036 (ROADMAP #044).
- The stored week of 10 Oct is 950 of 650 (100 of it manual), the same as the official tally
  (#008).
- On the Health screen the user has never caught a workout still waiting: it clears too quickly
  to see, which matches the log (each workout rebuilt within 2–6 s, Waiting back to 0). With that,
  part B's wear checks are closed.
