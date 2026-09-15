# Decisions

The durable half of the original brief: the choices that shaped the product, and **why**. These
do not drift when features ship, so this is the file to read before proposing something that
contradicts one.

Extracted from `PROJECT_BRIEF.md`, which is kept frozen as the origination document.

**Scope.** Decisions and reasoning only. Rule *values* live in `source/PointsConfig.mc` and
`reference/*.csv`; how the code is arranged lives in `CLAUDE.md`; what is built and what is next
lives in [ROADMAP.md](ROADMAP.md); why the product exists lives in [VISION.md](VISION.md).

**Status vocabulary.** `confirmed` — checked against the programme's own rules or observed on the
device. `assumed` — chosen deliberately without confirmation; the app behaves this way until
evidence says otherwise. `provisional` — a known-incomplete answer with a roadmap item against it.
`rejected` — considered and ruled out.

**Changing one.** Supersede it with a new entry that says what changed and why. Don't rewrite
history: a decision log is only useful if it records what was believed at the time.

---

## Platform and shape

### D-001 — Capture happens inside the activity, as a data field

**Status:** confirmed.
Connect IQ cannot read completed activities. There is no API for saved FIT files, no activity
history, no way to ask what Tuesday's average HR was. This is true of every app type, so a
different app type does not solve it. `Toybox.Activity.getActivityInfo()` exposes the session's
stats only while a recording is live, which forces capture into a data field running during the
activity. Those are the same numbers the watch writes into the FIT file, so this is as accurate as
any server-side approach could be.

### D-002 — The field must be on every activity profile, and that is the main correctness risk

**Status:** confirmed.
A data field only runs if the user added it to that profile's data screens. If they forget
Cycling, every ride silently scores zero. Accepted as the cost of D-001, but it is the single
largest threat to the product's one goal, so it earns product-level handling rather than a line in
onboarding. See ROADMAP #010.

### D-003 — Anything outside the capturing app needs an explicit bridge

**Status:** confirmed.
`Application.Storage` is sandboxed per app ID, so a separate device app cannot read the data
field's sessions. Any glance or device app depends on solving this first, most likely with
Complications. See ROADMAP #016 and #017.

## Rule semantics

The values are in `PointsConfig`. These entries record which semantics were chosen, and how sure
we are.

### D-004 — Duration is elapsed time, not timer time

**Status:** confirmed. Paused time counts towards the session's duration.

### D-005 — Maximum heart rate is 220 minus age

**Status:** confirmed.
Exactly that formula, with age from the birth date. A user override exists for people with a
measured max HR. With no birth date, the Garmin profile's birth year is used, which is
year-accurate only. An unknown max HR scores as unknown, never as zero-by-default.

### D-006 — The week starts Saturday 00:00

**Status:** confirmed.

### D-007 — Only the best session per calendar day counts

**Status:** confirmed. A second, lower-scoring session on the same day adds nothing.

### D-008 — A session belongs to the day its timer ends

**Status:** assumed.
For a session straddling midnight, the end decides the day and therefore the week. Chosen because
it is the only boundary the field can observe reliably. Unverified against the programme.

### D-009 — There are no speed or pace sanity limits

**Status:** confirmed.
The brief anticipated minimum-pace and implausibility checks. The published rules have none, so
neither does the app.

### D-010 — Every activity type is scored the same way

**Status:** confirmed. Sport type does not change the tier table.
**Superseded by D-023:** still true of the heart-rate tiers, but the speed-workout category
depends on sport type.

### D-011 — The points total is never capped

**Status:** confirmed.
The published 600 / 900 / 1,200 figures are the ceiling the *weekly goal* can rise to, not a cap
on points earned. The goal is dynamic and is therefore a user setting, not a rule in
`PointsConfig`. Not mixing these two up matters: it changes what the display means.

### D-012 — Multisport counts as one session

**Status:** provisional. Unconfirmed, and the simplest behaviour to implement. See ROADMAP #011.

### D-024 — The HR percentage is rounded up before the tier comparison

**Status:** assumed. Replaces the original behaviour, a raw float comparison with no rounding.
The wear test turned up a session on Sat 12 Sep 2026: 91 minutes at an average of 116 bpm against
a max HR of 196, which is 59.18%. We scored it 0. The programme paid the 60% tier, and its record
shows the same 116 bpm, so the heart rate matches and only the comparison differs. Rounding the
percentage up to a whole number explains it. Rounding to nearest doesn't (59%), and neither does
rounding the threshold in bpm (60% of 196 is 117.6).

The rule is assumed to apply at every threshold (70% and 80% as well), though only 60% has been
observed. A percentage that is already whole stays as it is: exactly 60% is 60, not 61.

**How to reverse it:** set `HR_PCT_EXACT` instead of `HR_PCT_CEIL` in
`PointsConfig.adults2026()`. That single edit brings back the old behaviour for scoring, the
preview and the display, and `classifier_hrPctRoundsUp` already covers the exact mode. Reverse it
if a session between N−1% and N% misses a tier officially, or if the programme publishes a
different rule. The `SESSION` log keeps the raw `hr_pct_x10`, so any such session is easy to spot.
Stored sessions keep the points they were scored with. ROADMAP #024 and
`docs/features/024-hr-tier-threshold-rounding.md` hold the details. It covers only the heart-rate
tiers: the speed tiers (D-023) are still compared exactly.

### D-023 — Speed workouts are a second way to score, and they depend on sport type

**Status:** rule values confirmed; the activity-type requirement is assumed. Supersedes D-010.
The published rule is **"30+ minutes speed workout\*" = 100 points**, qualifying by average speed:
running 5.5+ km/h, swimming 1.5+ km/h, cycling 10+ km/h (values in
`reference/fitness_points_speed_2026_18-64.csv`). The wear test confirmed the category exists: a
32-minute run on 2026-09-15 at 58% of max HR, below every HR tier, was officially awarded 100
points as "30+ min workout (speed data only)".

It sits alongside the heart-rate tiers. A session earns the higher of the two, and the best session
per day (D-007) applies across both. Speed data alone is enough; heart rate isn't needed.
**Assumed:** the recorded activity has to be a Run, Swim or Bike, so a fast walk doesn't qualify on
speed. Chosen because the rule names those three sports, and because the watch reports the
activity's sport directly. Revisit if a Walk session is ever officially scored this way.

Also **assumed**: every sub-sport counts as its sport (treadmill, indoor cycling, pool swim);
average speed is taken over timer time, as Garmin records it, while the 30-minute test stays on
elapsed time (D-004); the speed is compared exactly, with no rounding; and the thresholds are the
same for every age band. **Confirmed on the device:** Connect IQ data fields can be added to the
Vivoactive 5's swim profiles, so swims are capturable. The rule text's asterisk refers to
something unrelated.

D-009 is unaffected. A speed threshold is a way to qualify, not a sanity limit, and it never
disqualifies an HR score. The spec is `docs/features/025-speed-workouts.md`.

## Implementation

### D-013 — The session is committed on timer reset, not timer stop

**Status:** confirmed on the device.
Stop also fires on resumable pauses, so committing there would log a session per pause. Reset
fires on both save and discard, and the two cannot be told apart, which is why discarded
activities appear as orphan `SESSION` lines. Known risk: if reset never fires, the session is
lost — observed once. See ROADMAP #009. **Amended by D-022:** stop now commits as well.

### D-014 — Values are cached only while the timer is running

**Status:** confirmed on the device.
`elapsedTime` keeps counting on the save screen, and saving can zero the timer before
`onTimerReset` runs. So the field snapshots values while the timer is on, plus an exact snapshot
at stop and pause, and never lets zero or null overwrite a good value. Timer callbacks are not in
step with `compute()`: `EVENT,start` has been logged with the timer already at ~600 ms.

### D-015 — Scoring is one pure implementation, and nothing else re-implements it

**Status:** confirmed.
`Classifier` has no thresholds, no device access, no UI and no storage, so it can be tested off
the watch and the live preview can reuse the same path as the committed score. PC tools compare
captured inputs; they never re-score. Two implementations of the rules would mean two answers.

### D-016 — Validation is by diff against the official tally

**Status:** confirmed.
Every session is logged as a CSV line, and every timer event alongside it, so a week of watch
activity can be put next to the official total and each divergence explained. The programme's own
numbers lag 24 to 48 hours, which the comparison has to allow for. This is what makes D-001's
accuracy claim checkable rather than asserted.

### D-017 — The programme's brand names appear nowhere

**Status:** confirmed.
They are third-party trademarks; using them would block store review and invite a complaint. Say
"the wellness rewards programme". Enforced by `tools/ci/repo_checks.py` and the commit-msg hook,
with no exceptions.

### D-022 — Timer stop commits too, and reset overwrites it

**Status:** confirmed. Amends D-013.
D-013's known risk turned real: a session was lost because reset appears never to have fired.
Losing a session is worse than logging one twice, so stop now commits as well, and both commits
go through an upsert keyed on the session's start epoch — which comes from `Activity.Info`, never
moves, and is already how the PC tools match a `SESSION` to its FIT file. Stop keeps firing on
resumable pauses, but each one overwrites the same entry rather than adding another, so a
stop → resume → stop → reset sequence still leaves exactly one session.

D-013's reasoning is untouched: reset is still the commit that matters, still the only one that
refreshes the on-screen totals, and discards are still indistinguishable from saves. The stop
commit is a floor, not a second opinion. The `SESSION` line gains a `commit` column
(`stop` | `reset`) so the two are distinguishable in the log, and a `stop` with no `reset`
becomes the visible fingerprint of the bug that motivated this.

## Rejected

Do not revisit these without a new reason.

### D-018 — Intensity minutes as a retrospective proxy

**Status:** rejected.
`ActivityMonitor` gives about 30 days of daily moderate and vigorous minutes, which is tempting
because it needs no data field. But it accumulates across the whole day rather than per session,
so two brisk walks look identical to one qualifying workout. That fails the one thing the product
is for.

### D-019 — The Garmin Activity API and a backend

**Status:** rejected.
Part of the Garmin Connect Developer Program, which is separate from Connect IQ: business use
only, with an application, an approval step, an integration call, a publicly hosted HTTPS webhook
and per-user OAuth. Decisively, it reads the same watch-computed numbers the data field already
has, so it buys **no accuracy** — only plumbing, at the cost of a server and an account system
that VISION rules out.

### D-020 — Strava as a data source

**Status:** rejected. Same conclusion as D-019, plus a sync dependency the user has to maintain.

### D-021 — Relying on internet from the watch

**Status:** rejected.
The watch has no independent connection. `makeWebRequest` tunnels through the Garmin Connect app
on a paired phone over BLE and fails when the phone is absent, with no queuing and no retry.
Wi-Fi is generally not available on these watches. Anything that needs the network is a feature
that silently stops working mid-run.
