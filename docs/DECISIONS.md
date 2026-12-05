# Decisions

The durable half of the original brief: the choices that shaped the product, and **why**. These
do not drift when features ship, so this is the file to read before proposing something that
contradicts one.

Extracted from `PROJECT_BRIEF.md`, which is kept frozen as the origination document.

**Scope.** Decisions and reasoning only. Rule *values* live in `source/PointsConfig.mc` and
`reference/*.csv`; how the code is arranged lives in `AGENTS.md`; what is built and what is next
lives on the maintainer's private [roadmap board](https://github.com/users/ReeeceVal/projects/2); why the product exists lives in [VISION.md](VISION.md).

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
**Amended by D-025:** "no activity history" was too strong. The watch does list recent
activities, and keeps an HR sample history, but a completed activity's own heart-rate data is
still out of reach. The field remains the only exact capture.

### D-002 — The field must be on every activity profile, and that is the main correctness risk

**Status:** confirmed.
A data field only runs if the user added it to that profile's data screens. If they forget
Cycling, every ride silently scores zero. Accepted as the cost of D-001, but it is the single
largest threat to the product's one goal, so it earns product-level handling rather than a line in
onboarding. See ROADMAP #010.
**Amended 2026-10-01:** for some profiles there is nothing to forget. The VA5's Soccer profile
can't take a Connect IQ data field at all (`docs/PLATFORM.md`), so those sessions are out of the
field's reach whatever the user does. That is one of the reasons for D-032: the glance app
rebuilds activities from every profile.

### D-003 — Anything outside the capturing app needs an explicit bridge

**Status:** confirmed.
`Application.Storage` is sandboxed per app ID, so a separate device app cannot read the data
field's sessions. Any glance or device app depends on solving this first, most likely with
Complications. See ROADMAP #016 and #017.
**Amended by D-026:** Complications turned out not to work for this, and no other on-device
bridge exists.

### D-025 — The watch knows an activity happened, but not its heart rate

**Status:** confirmed from the docs. Amends D-001. What the data is worth for scoring is
unmeasured: ROADMAP #027.
Three APIs reach into the past, and none of them existed in the brief's reading of the platform:

- `UserProfile.getUserActivityHistory()` (API 3.3.0) lists recent activities with `startTime`,
  `duration`, `distance` and sport `type`, but no heart rate. Forum reports say it holds only the
  last few activities.
- `Background.registerForActivityCompletedEvent()` (API 3.0.10) wakes a device app's background
  service whenever any activity finishes, from any profile, with its sport and sub-sport.
- `SensorHistory.getHeartRateHistory()` and `ActivityMonitor.getHeartRateHistory()` return the
  watch's all-day HR samples, with no guaranteed interval or range. Forum reports suggest about one
  sample every 2 minutes, for about 4 hours.

Together they might let a device app **rebuild** a finished session: its window from the
activity history, its average HR from the samples in that window. That is a different thing from
the rejected intensity-minutes proxy (D-018), which had no session boundaries at all. Whether
sampled HR lands in the same tier as the FIT file's average is unknown, and it is exactly what
decides the product's shape (D-028). The activity-completed event and the activity history also
give #010 (profile coverage) a way to notice an activity the field never saw. Every fact, with
its source, is in `docs/PLATFORM.md`.

### D-026 — No on-device bridge from the data field to another app

**Status:** confirmed from the docs. Amends D-003.
The Complications docs say "Connect IQ device apps and audio content providers can publish
complication data, but only watch faces can subscribe." So a data field can't publish, a device
app can't subscribe, and the bridge D-003 expected isn't there. Storage, Properties and settings
stay per app ID; background services belong to device apps; and the docs describe no shared files
or messages between apps. A phone relay is ruled out by D-021.

What this means: a glance or device app can never show the field's sessions, and a setting
changed in one app (weekly goal, birth date, max HR) never reaches the other. ROADMAP #017 is
parked on this entry. Revisit only if Garmin opens a channel that a data field can write and a
device app can read.

### D-028 — Product shape: the data field plus a glance app that rebuilds sessions

**Status:** superseded by D-032 (2026-10-01). Was provisional, pending ROADMAP #027.
Chosen by the user on 2026-09-15, as the combination of two shapes:

- **The data field stays** as the in-activity half: exact capture, and the live answer to "what
  is this session worth, and what would get me more" while there is still time to act (VISION).
- **A device app with a glance** (a "super app", #016) becomes the between-activities half: the
  week's `total/goal` in the glance list, and a weekly breakdown when opened, including step
  points (#018) and on-watch settings. Because of D-026 it can't read the field, so its workout
  points must come from reconstruction (D-025), and its steps from `ActivityMonitor`.

The two apps share rule *code* (D-029), never data, so they can disagree: the field from exact
inputs, the app from rebuilt ones. That is only acceptable if #027 shows reconstruction scores
like the field. #027's spec fixes its GO / CONDITIONAL GO / NO-GO criteria in advance. On a
NO-GO, the app can't show workout points, and this entry is superseded with the alternative
chosen then (for example, the field gaining step points and a week screen, and no glance).

### D-029 — One repository, with shared rule code and a folder per app

**Status:** assumed. The restructure itself is ROADMAP #028, after #027.
The field and the glance app stay in this repository. Both compile the same `Classifier`,
`PointsConfig` and `MaxHr` source through their jungle files' source paths, so there is one
implementation of the rules (D-015, VISION principle 1) and no Monkey Barrel to maintain. The CI,
brand-word checks, hooks, planning documents and FIT validation tools all apply to both apps
without being copied.

The store doesn't care: each app has its own manifest, app ID and `.iq`, and gets its own
listing. The expected layout is a shared rules folder, one folder per app, and the existing
`reference/`, `tools/` and `docs/`. The field's app ID never changes, so installed settings and
stored sessions survive the move. A separate repository would only make sense if the field were
retired entirely and a clean public history outweighed the tooling. #023's history scan covers
the history concern anyway.

### D-031 — Shared rule code is compiled twice: directly by the field, as generated annotated copies by the background app

**Status:** assumed, and measured against SDK 9.2.0 on 2026-09-16. Amends D-029, whose
"both compile the same `Classifier` … through their jungle files' source paths" turns out not to
be possible as written. Revisit at ROADMAP #028, which inherits this.

A background service can only call code marked `(:background)`, but that annotation in a *data
field's* sources makes the compiler treat the field as a background application: it then demands
the `Background` permission and drags `PointTallyApp` and the settings menu into background
scope. So one annotated file cannot serve both apps. The facts and the exact errors are in
[PLATFORM.md](PLATFORM.md).

The rules therefore live once, un-annotated, in `source/shared/`. The field compiles that folder
directly. `tools/spike_shared.py` derives `(:background)` copies into a gitignored
`spikes/reconstruct/gen/shared/` at build time, inserting nothing but the annotation, and the
spike compiles those. This keeps D-015 (one implementation, never a second hand-written one) and
VISION principle 1, at the cost of a generated folder and a build step.

Alternatives rejected: giving the field the `Background` permission and annotating it throughout
(changes the shipped field's permissions and scope for a throwaway spike, mid-wear-test); copying
the files into the spike by hand (two implementations on day one); a Monkey Barrel (more ceremony
and memory than a throwaway needs, and #028's call); and scoring in the spike's foreground
instead of its background service (workable, but it moves scoring away from the moment of
capture, which is what #027 has to measure). The user chose the generated copies on 2026-09-16.

### D-032 — Product shape: the glance app is the product; the field shows the current workout only

**Status:** confirmed, chosen by the user on 2026-10-01. Supersedes D-028. Closes ROADMAP #027
early, by decision rather than by the pre-registered verdict.

The spike's glance, worn for the week of 26 Sep, showed 450 points and agreed with a hand count
from the FIT files and step totals, including a 200-point soccer game that the field missed (not
on that profile). The field showed 0 for the same week. Covering every activity profile
automatically is worth more than exact heart rate on the profiles that happen to carry the
field. So:

- **The device app with a glance (#016) is the main product.** It owns the week: rebuilt
  sessions, steps, manual sessions (D-034), the per-day breakdown, past weeks and settings.
- **The field shows only the current workout** (#033): the points it would earn now, and what
  would earn more. No week total, no goal, no week ring. The field can't see the app's week
  (D-026), so a week number on the field could only disagree with it. The week-related field code
  is archived under a Git tag before it is removed.

**What the pre-registered criteria would have said.** Only one session reached the spike log
before the decision (the rest rotated out), so there is no holdout verdict. The offline check
(#027 Verification) put 60-second sampling at a mean error of 0.7–0.9 bpm and a maximum of
3.2 bpm: a GO (every session within 1 bpm) was never reachable, and a CONDITIONAL GO needed the
user's sign-off. This decision is that sign-off, with VISION's "close but wrong" rule kept by
D-033: a rebuilt number that could be wrong is never shown as firm.

### D-033 — A rebuilt session near a tier line is tentative until the user confirms it

**Status:** assumed, calibrated on 2026-10-01 from 21 FIT sessions. Recalibrated by the quality
report (#032) as rebuilt sessions accumulate.

A rebuilt average heart rate (60-second samples) is within a band of the FIT file's average,
which is what the programme is assumed to score. A rebuilt session is **tentative** when the
points it earns could change anywhere within ±*band* of the rebuilt average. Otherwise it is
firm. Duration and distance come exactly from the activity history, so only heart rate carries
the uncertainty.

**The band is ±4 bpm, a fixed value in `PointsConfig`.** Every ≥ 20-minute FIT session on hand
(21 of them) was resampled every 60 s at 12 different offsets (252 rebuilt averages) and compared
with the FIT average:

| Band | Rebuilt averages whose true value was inside it |
|---|---|
| ±2 bpm | 93.3% |
| ±3 bpm | 99.2% |
| ±4 bpm | 100% |

A **per-session** band, computed from the session's own samples, was tested and rejected. The
naive standard error (SD / √n) is 1–4 bpm, wider than the real error and no better at covering
it. A successive-difference estimate gives a narrower band on average, but it only covers 95–97%.
The error comes mostly from how the watch's own average differs from minute samples, which the
samples can't show. So a fixed band from measured errors beats a statistic from the session.

**Logical rules on top of the band, so the user is only asked when the answer matters:**

- A session is firm if every average HR in ±band gives the same points.
- A tentative session only needs confirming if the answer would change **the day's** points. For
  example, a session that is either 0 or 100 on a day that already has 100 from steps doesn't
  need confirming. Until then the glance shows the day as a range (`100–200?`) and the week total
  uses the lower figure, never the higher.
- A window with too few samples (under 80% of one per minute) is tentative whatever its average,
  and one with none is unknown (`+?`), never zero.

**Confirming.** The app asks one question with the exact line, for example "Your workout's
average heart rate looked like ~112 bpm. 116 or more earns 200. Check the activity in the watch's
history: was its average HR 116 or more?" There are three answers: yes, no, or entering the exact
average. The answer becomes the session's heart-rate input, marked *confirmed*, and is scored by
`Classifier` like any other. The line itself comes from probing `Classifier`, as the spike does,
never from tier arithmetic in the UI.

### D-036 — The tentative band narrows as sessions get longer

**Status:** assumed, chosen by the user on 2026-10-01 and measured the same day. Amends D-033,
whose band was a single ±4 bpm.

The principle, from the user: fewer minutes means fewer samples and a broader band; more minutes,
a tighter one. The FIT files on hand bear it out, though not smoothly. Each of the 16 sessions of
10+ minutes was resampled every 60 s at 12 offsets, and the largest error per length was:

| Length | Sessions | Max \|error\| | Band |
|---|---|---|---|
| under 30 min | 2 (18 min) | 4.44 bpm | ±5 |
| 30–89 min | 10 | 3.16 bpm (a 63-minute session) | ±4 |
| 90+ min | 2 | 1.12 bpm | ±3 |

The 18-minute session alone was outside D-033's ±4, which is why short sessions need the wider
band. A formula such as k/√minutes was tried and rejected: any k wide enough for the 18-minute
session is too narrow for the 63-minute one. So the bands are a step table,
`REBUILT_BAND_FROM_MINUTES` / `REBUILT_BAND_BPM` in `PointsConfig`, looked up by
`Classifier.rebuiltBand`. Two sessions per end is thin evidence: #032's report recalibrates the
table per length as rebuilt sessions accumulate. Everything else in D-033 stands.

### D-034 — Manual sessions compete for the day like any other session

**Status:** confirmed by the user, 2026-10-01. Extends D-007 and D-027.

Some points can't be detected by the watch, for example 100 points for checking in at a gym. The
user can add a manual session: a date and a points amount, with an optional label ("Gym"). It is a
session like any other. The day earns the single best of its steps, its sessions (rebuilt, field,
or manual) and its manual entries, never their sum. Honesty is the user's: the app doesn't check a
manual amount against the rules, but it marks every manual entry as manual wherever it appears,
and the week total says how much of it is manual. Points are entered directly, not as session
inputs: whatever the programme awards for something the watch can't see, it's the official
number, not something we score.

### D-035 — Past weeks are kept as final tallies; the weekly goal's movement is unknown

**Status:** provisional. The goal rule is not known yet: ROADMAP #035.

When a week ends (Saturday 00:00, D-006), the app stores that week's final total, its per-day
points and the goal it had, for the last 12 weeks. Older detail isn't needed: the activity and HR
histories don't reach back that far, so a past week can't be rebuilt anyway. The programme's
weekly goal moves up or down with recent performance, between published caps (D-011). The rule
isn't known, so the goal stays a user setting until it is. Storing the past weeks now means the
rule can be applied as soon as it is known, with no wait to collect history.

### D-037 — The app never suggests cutting a workout short

**Status:** confirmed by the user, 2026-10-11.

The programme scores a session on its average heart rate over the whole session, and a pause
doesn't split it (D-004), so a longer workout at an easier pace can score less than its first
part would have. On the 4 Oct walk, the
first 80 minutes averaged 120 bpm (200 points at the pause), but the full 2 h 25 min averaged
114 bpm and scored 0, which the official tally confirmed. A "stop now to keep 200" cue was
considered and rejected: the product never tells anyone to stop, shorten or ease off a workout.
The field may show what the session is worth now and the time to the next tier (#033), but no
display, alert or notification frames continuing as a loss.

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

### D-027 — Steps and workouts compete for the day; only the better counts

**Status:** confirmed by the user from the programme's rules, 2026-09-15. Extends D-007.
The step tiers (5,000–9,999 steps = 50, 10,000+ = 100, in
`reference/fitness_points_2026_18-64.csv`) are not added to a day's workout points. A day earns
the single best of its step points and its best session, whether that session scored on heart rate
or on speed (D-023). So 7,000 steps and a 30-minute session at 70% is 200, not 250; 12,000 steps
and no qualifying session is 100.

What follows: step points only change a day's total when no session that day beat them, and
best-of-day has to be applied across steps and sessions together, in `Classifier`, as it already
is across HR and speed. A day's steps are the watch's daily total, which includes steps taken
during activities. Which day's total counts is the local calendar day (`ActivityMonitor` history
is per day, from `startOfDay`). ROADMAP #018.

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

### D-038 — Roadmap items are named, not numbered

**Status:** confirmed by the user, 2026-10-28 (#053).
Numbers came from "the highest in my checkout, plus one", and agents add roadmap rows in
parallel sessions, each shipped as its own PR, so nothing allocated them: two rows became 052
within four days. Roadmap numbers also shared `#` with pull request numbers in commit titles.
From #053 on, an item's ID is a short name that never changes (`install-cutoff`), tagged
`[install-cutoff]` in commit titles. Two sessions rarely pick the same name for different ideas,
and the repo checks catch it when they do. Items 001–053 keep their numbers, because hundreds of
references in code comments and commits on `main` can't be rewritten. Rejected: GitHub issues as
IDs (a network call per idea and a second place to keep current, though worth revisiting once
strangers file bugs on the public repo), random IDs (meaningless in conversation), and numbers
with a duplicate check (two open PRs still clash). Decision numbers stay as they are: decisions
are written one at a time.

### D-039 — The roadmap lives on a GitHub Project board

**Status:** confirmed by the user, 2026-10-29 (`github-projects`). Supersedes the planning
process's "ROADMAP.md is the only file that changes when priorities shift".
Each item is one issue, titled `<title> [<id>]`, on a free GitHub Project board whose Status and
Area fields are the only copy of its state. The issue's body is the item's pre-spec (summary,
what's known, what's decided, open questions, what's left), edited in place; comments are the
dated research log. Specs, decisions, the vision and platform notes stay as files, because they
are reviewed in PRs and sit beside the code. `docs/ROADMAP.md` became the frozen
`docs/ROADMAP-HISTORY.md`. Why: an item's status was kept by hand in four places, every idea
cost a PR, and rows had grown into specs. This keeps D-038's names as IDs: issue numbers share
their space with PRs and are only links. D-038's objection to issues ("a second place to keep
current") falls away because the board is now the only place. Rejected: Notion (a connector in
every session and a sync for the repo checks), a two-way sync between markdown and a board (two
masters), a pre-spec file per item in the repo (the bookkeeping this removes), and the board's
own text fields for the pre-spec (single-line, no formatting). The cost: the brand-word rule
can't block an issue, only flag it after it's posted (the Issue check workflow).

### D-040 — One PR per change: specs, releases and close-outs ride along

**Status:** confirmed by the user, 2026-11-02 (`lighter-process`). Supersedes "give each spec
its own small PR", the spec's Status line, and the Ship-Docs PR that marked a spec shipped.
A small UI fix (`kit-howto-design`) took three PRs: the change, a release PR that only set the
version, and a docs PR that only changed the spec's Status word. Process, not work, was the
cost. Now: a spec has no Status line (D-039 already made the board the only copy of an item's
state; the spec viewer reads the card through the spec's Issue line), so closing an item is a
board move and never a PR. A spec is written in the branch that builds it and ships in that PR,
except when the build is going to wait. A small item (no scoring rule, Storage layout or
background change, about a day's work) needs no spec file: its issue's Decided section is the
spec. A release can ride in the change's PR (`Release.cmd -Beta -Here`), and `-Tag` finds it
because it tags the commit that last changed `Version.mc`. Older specs keep their Status lines
as history; for any spec with an Issue line, the board wins. Rejected: keeping the Status line
but updating it in the last code PR (still two copies of the state, and it drifts whenever a
close-out comes after the merge), and tagging releases straight from `main` with no version
commit (the version lives in `Version.mc`, which the apps compile, so it has to change in a PR).

### D-041 — The Personal API version is a second build of the glance app

**Status:** superseded by D-044 (2026-12-05). Was decided by the user, 2026-11-28
(`api-watch-spike`), for the spike and the build after it. A new reason to revisit D-019 and D-021: the Personal API (Oct 2026) needs no server
or application, and since D-032 the rebuilt average is only an estimate, so the API's exact one
does buy accuracy (it matched the FIT file 40 of 40, `personal-api`). It runs after the workout
and never replaces a working path in the store app, so D-021's mid-run failure doesn't apply.
The shape: `apps/api/` compiles the glance app's source as the widget does (D-029, #052), with
its own `AppTraits`, manifest and app ID, so it installs beside the store app and a store update
never replaces it (switching starts the history fresh). Every screen, rule and Storage layout is
shared; a difference is an `AppTraits` value or hook, and code only the API build needs lives
only in `apps/api/`, so the store build carries no web code or Communications permission. The
API version never asks #029's heart-rate questions: a tentative session counts its low end until
the API answers. A sideloaded watch gets the key from a settings file the friends' kit installer
writes. Rejected: one app with a runtime switch (the store build would carry the web code and
its permission into review), and a compile-time key (each friend would need the SDK).

### D-042 — The store description names the programme; nothing else does

**Status:** confirmed by the user, 2026-12-03 (`app-rename`). Narrows the brand rule for one
place only. Several data fields on the Connect IQ store already put the programme's name in their
own name and icon, so members search the store by it, and a listing that never names it is hard
to find. Now: the store description names the programme in full in its first lines, and its last
line says PointTally is independent, not affiliated with or endorsed by the programme or Garmin.
The name stays PointTally, and the app, icon, screens, kit, code, docs and commits stay
brand-free. The repo never holds the name either: `tools/store/listing.md` has a `{{PROGRAMME}}`
placeholder, typed in when pasting into the store form, so the repo checks don't change
and the public repo carries no mark. Rejected: a name built on the brand, as the other store
apps do or as a pun on it (looks official or endorsed, the likeliest use to draw a takedown, and
losing the listing loses its reviews too), and keeping the brand out of the description as well
(the app couldn't be found by the one word its users search for).

### D-043 — The repo goes public as it is

**Status:** confirmed by the user, 2026-12-08 (`fresh-public-repo`). Confirms the choice of 28 Oct
(023) not to rewrite history: this repo is made public as it stands, with its history, issues,
PRs and comments, and the roadmap board stays private for now. There is no fresh copy and no
second repo, so every `#NN` keeps pointing at the right issue or PR, and `tools/roadmap.py`,
the board and the PR flow carry on unchanged. The exposure the user accepted, after a history
scan: the author email on 251 old commits (from before the GitHub no-reply address),
the brand names in the first commit's files (from before the brand checks; removed the same
day), and every issue, PR and comment. The repo is meant to be cloned and changed with any
agent, not only contributed to: `AGENTS.md` holds what any developer needs (`CLAUDE.md` only
imports it, so Claude reads it even when a `CLAUDE.local.md` exists), and the maintainer's
process lives in `docs/MAINTAINING.md`, loaded only on the maintainer's machine through an
uncommitted `CLAUDE.local.md`. Rejected: a fresh public repo with no history and planning kept
in this one, private (considered on 8 Dec; two repos to keep in step, `#NN` references that would
mean a different repo, and the board and PR flow split across them).

### D-044 — The Personal API is an option in the store app, not a second build

**Status:** decided by the user, 2026-12-05 (`api-heart-rate`). Supersedes D-041.
The spike (`api-watch-spike`) showed the API's average equal to the FIT file for 3 of 3 sessions,
arriving as soon as the phone connects. Two builds would mean two listings, a second history and
a sideloaded key; a key box in the phone settings exists only for store installs. So the glance
app carries the API code, off until the user pastes their own Personal API key into a masked
phone setting. With a key it asks only on the app's normal wakes and when the app is opened,
with the phone connected; a Garmin average settles the session exactly and replaces any hand
answer. The heart-rate questions are hidden while Garmin can still answer, and come back when it
can't, when the key expires, or 48 h after the workout. Without a key nothing changes. The
vivoactive 4 widget compiles none of it. Accepted costs: every user sees the Communications
permission, about 5 KB more background memory with the option off, and a possible store
security-scan rejection. Garmin was not asked first, though its FAQ says the Personal API is
not meant for apps serving many users; each user's key stays theirs, and the request goes from
their phone to Garmin with no server of ours. Rejected: keeping two builds (D-041), and a key
typed on the watch.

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

### D-030 — Recording workouts inside our own app

**Status:** rejected by the user, 2026-09-15.
A device app can record its own activity (`ActivityRecording.createSession()`, present on the
VA5). It would capture exact session data in the same app as the glance, and sidestep D-026
entirely. But the user would have to start every workout from our app instead of Garmin's own
Run, Walk or Strength profiles, losing their screens, features and habits, and every spontaneous
walk started the normal way would score nothing. That breaks the point of the product for any
member (VISION: nothing that only works for one wrist, silent loss is the enemy). **Garmin's own
activity profiles are non-negotiable.** Capture stays inside them: the data field, or
reconstruction afterwards (D-025, D-028).
