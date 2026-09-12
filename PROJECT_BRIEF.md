> **Frozen — the origination document.** Written before any code existed, and kept as the
> record of what was believed at the start. It is **not** maintained: the roadmap in section 4,
> the environment steps in section 5 and the open questions in section 7 have all been overtaken.
>
> The durable half — the platform constraints, the rule semantics and the rejected approaches,
> with their reasoning — lives in [docs/DECISIONS.md](docs/DECISIONS.md). Direction is in
> [docs/VISION.md](docs/VISION.md), the feature list in [docs/ROADMAP.md](docs/ROADMAP.md), and
> the build and test commands in `CLAUDE.md`. Read those first; read this one for history.

# PointTally — Garmin Connect IQ wellness points tracker

Working name. **Do not use the programme's brand names anywhere** (they're listed in
`BRAND_WORDS` in `tools/ci/repo_checks.py`): not in the app name,
icon, description, colour scheme, or store metadata. Those are third-party trademarks and
using them would block store review and invite a legal complaint. Refer to the scheme
generically ("the wellness rewards programme") in all user-facing text.

---

## 1. What this is

A Garmin Connect IQ app for the **Vivoactive 5** that unofficially tracks the wellness
points a user accumulates each week, so they can see their progress on the watch without
opening a phone app.

The rewards programme in question awards points **per exercise session**, based on that
session's duration and average heart rate as a percentage of the user's age-related
maximum HR. Roughly:

| Session avg HR (% of max) | Duration | Points |
|---|---|---|
| 60–69% | 30+ min | 100 |
| 70–79% | 30–59 min | 200 |
| 80%+ | 30+ min | 300 |

There are also step-based points (e.g. 50 points for 5,000–9,999 steps in a day) and a
weekly goal that caps at 900 points for most members (600 for at-risk, 1,200 for the
endurance/high-performance category).

**These figures are indicative and change roughly annually.** Before hardcoding anything,
pull the current fitness points table from the provider's own published PDF and put the
thresholds in a single config file so they can be updated without touching logic.

Different points schemas are important with users possibly able to select their own and/or define their own custom scores (later feature)

### Why accuracy is the whole point

A rough approximation is worthless here — the user can already get a vague sense of their
progress. The app is only useful if its tally closely tracks the official one. Every design
decision below flows from that.

---

## 2. The critical platform constraint

**Connect IQ cannot read completed activities.** There is no API to read saved FIT files,
no activity history list, no way to ask "what was my average HR on Tuesday's run". This
applies to every app type — widgets, device apps, watch faces — so it is not something a
different app type solves.

Two separate data sources exist:

- **`Toybox.Activity`** — `getActivityInfo()` exposes `timerTime`, `elapsedTime`,
  `averageHeartRate`, `currentHeartRate` and more, but **only while a recording session is
  live**. This is a view onto the in-progress activity in memory.
- **`Toybox.ActivityMonitor`** — daily wellness aggregates (steps, calories, intensity
  minutes split into moderate/vigorous), with `getHistory()` giving per-day values going
  back roughly 30 days.

Intensity minutes were considered as a retrospective proxy and **rejected**: they
accumulate across the whole day rather than per session, so two brisk walks would look
identical to one qualifying 30-minute workout. That fails the accuracy requirement.

**Therefore the capture mechanism must be a data field** that runs during the activity and
records the session's stats at the moment the timer stops. Those are the same values the
watch writes into the FIT file, so this is as accurate as any server-side approach.

### The known weakness

A data field only runs if the user has added it to that activity profile's data screens.
If they forget to add it to, say, Cycling, every ride silently scores zero. This is the
main correctness risk in the design and needs to be handled through onboarding
instructions and, later, a sanity check in the UI.

---

## 3. Milestone 1 (build this first, nothing else)

A **data field** that:

1. Runs during any activity.
2. On timer stop, captures session duration and average heart rate.
3. Classifies the session against the HR band thresholds to produce a points value.
4. Appends the result (timestamp, duration, avg HR, HR %, points awarded) to
   `Application.Storage`.
5. Displays the running weekly total as its on-screen value during the activity — this is
   the only UI in milestone 1.

Configuration via app settings: **date of birth or max HR**, since the bands are
percentages of age-related maximum. Default to a standard age formula but let the user
override, because some people have a measured max HR.

### Definition of done

The developer wears it for a week, then compares the app's tally against the official one
in the provider's phone app. Official points take 24–48 hours to reflect, so allow for
that lag when comparing.

This milestone is deliberately UI-light. **Do not build the glance or the detail screens
until the classification logic has been validated against real data.** The purpose of
milestone 1 is to find out whether our reading of the rules is correct.

### Edge cases to think about early

- Paused time — does the official scheme use elapsed or moving time?
- Sessions that straddle midnight, and where the "week" boundary falls.
- Multisport activities (does each leg count separately?).
- Very short or auto-detected activities that shouldn't count at all.
- The published speed sanity checks (e.g. minimum average pace to qualify, and an upper
  bound above which a workout is disqualified as implausible).
- What "max heart rate" formula the scheme actually uses.

---

## 4. Roadmap (context only — do not build yet)

**M2 — Display app.** The Vivoactive 5 is a System 5 device where the legacy widget loop
has been replaced by glances. The right app type is a **device app with a glance view**:
a small card in the carousel showing weekly progress, opening into a fuller screen. Verify
this before building.

**M3 — The storage sandbox problem.** `Application.Storage` is sandboxed per app ID, so a
separate device app cannot read the data field's stored data. Options, in rough order of
preference: use **Complications** (CIQ 4.1+, supported on VA5) with the data field as
publisher; or ship the data field alone and accept in-activity-only display. Decide when
we get there.

**M4 — Steps points.** Add the step-based tier from `ActivityMonitor`, which is
straightforward and doesn't need the data field at all.

**M5 — Streaks and history.** Weekly streak tracking, past-week breakdown.

**M6 — Notifications.** Alerting when the weekly goal is close or missed. Explicitly a
late-stage feature.

**M7 — Store publication.** No fee and no annual membership; register a free Garmin
developer account, accept the Connect IQ Developer Agreement, export a `.iq` bundle
covering all target devices, upload with screenshots and description. Review typically
takes from same-day to a few business days. The app stays hidden until approved and can be
downloaded by the developer for testing meanwhile. Expect rejections over branding,
unjustified permissions, or poor screenshots.

### Explicitly rejected approaches (don't revisit without reason)

- **Garmin Activity API / a backend.** It's part of the Garmin Connect Developer Program,
  a separate programme from Connect IQ. No fee, but business-use only, requiring an
  application, an approval step, an integration call, a publicly hosted HTTPS webhook
  endpoint, and per-user OAuth. Crucially it would give **no better accuracy** than the
  data field, since both read the same watch-computed numbers. It only solves plumbing.
- **Strava API as a data source.** Same conclusion, plus an extra sync dependency.
- **Relying on internet from the watch.** The watch has no independent connection —
  `makeWebRequest` tunnels through the Garmin Connect app on the paired phone over BLE, and
  fails with error -104 when the phone isn't connected. Wi-Fi generally isn't used on
  watches. There is no request queuing or retry.

---

## 5. Development environment (Windows, starting from nothing)

Verify current version requirements against Garmin's docs — these change.

1. **JDK.** The Connect IQ SDK Manager and compiler need Java. Install a current JDK
   (17 or newer) and confirm `java -version` works from a fresh terminal.
2. **Garmin account.** Free, needed to download the SDK.
3. **Connect IQ SDK Manager.** Download from `developer.garmin.com/connect-iq/sdk`. Run it,
   sign in, install the **latest SDK**, and in the Devices tab download the
   **Vivoactive 5** device definition. Without that device installed the simulator can't
   target it.
4. **VS Code + the official Monkey C extension** (published by Garmin). It provides the
   build tasks, simulator launch, and project scaffolding.
5. **Developer key.** In VS Code, run `Monkey C: Generate a Developer Key` from the command
   palette. This produces a `.der` file used to sign every build.
   **Store it outside the repo and add `*.der` to `.gitignore`.** It is a private key; if
   it leaks, anyone can publish updates impersonating your apps. Back it up somewhere safe
   — losing it means losing the ability to update a published app.
6. **Create the project** with `Monkey C: New Project`, choosing **Data Field** as the type
   and Vivoactive 5 as the target. Set a conservative minimum API level.
7. **Run in the simulator** with `Monkey C: Run App`. The simulator can **replay FIT
   files**, which means past activities can be thrown at the classifier without waiting for
   real workouts. Use this heavily — it's the fastest validation loop available.
8. **Sideload to the watch:** build for device to produce a `.prg`, connect the watch over
   USB, and copy the file into `/GARMIN/APPS`. No developer account or store review is
   needed for personal use.

Notes:
- Monkey C is Garmin-specific. It's statically typed with an optional type checker; leave
  the checker on.
- Memory ceilings on Connect IQ devices are tight. The VA5 is more generous than older MIP
  watches, but check the Device Reference page for the actual data field budget before
  designing anything memory-hungry. Background processes get a much smaller budget than
  foreground ones.
- Font style names are literal and unforgiving (e.g. Inter is `"Semi Bold"`, not
  `"SemiBold"`).

---

## 6. Repo conventions

- Keep all points thresholds, HR bands, caps, and the weekly goal in **one config file**,
  separate from classification logic, so the annual rule changes are a one-file edit.
- Keep the classifier **pure and unit-testable** — input a session summary, output points —
  so it can be validated against real data independently of the watch.
- Log captured sessions in a form that can be dumped and diffed against the official tally.
  During milestone 1 the diff is the product.

---

## 7. Things to confirm before writing code

- [ ] Current official points table, pulled from the provider's published source.
- [ ] The max HR formula the scheme uses.
- [ ] Whether `averageHeartRate` is reliably populated on the Vivoactive 5 in a data field.
- [ ] `timerTime` vs `elapsedTime` semantics, and which matches the scheme's definition.
- [ ] Vivoactive 5 data field memory budget and CIQ API level.
- [ ] Whether the Vivoactive 5 supports glances and complications as assumed.
