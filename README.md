# PointTally

**Your wellness rewards programme points, tallied on your Garmin watch.** See where the week
stands at a glance, and know what a workout is worth before the programme's own tally catches
up a day or two later.

[![CI](https://github.com/ReeeceVal/PointsTally/actions/workflows/ci.yml/badge.svg)](https://github.com/ReeeceVal/PointsTally/actions/workflows/ci.yml)
[![Licence: GPL-3.0-only](https://img.shields.io/badge/licence-GPL--3.0--only-blue.svg)](LICENSE)

Current release: `1.0.3-b1`

![The glance, the week, a day and a check question on a Vivoactive 5](docs/images/readme-hero.png)

## What it does

- **Counts the week.** Steps, workouts and anything you log by hand (a gym class, an event) each
  earn points. Only the best of them counts each day, just as the programme counts it.
- **Shows it everywhere you look.** A glance in the watch's glance loop shows the week's total
  against your goal. Open it for the week day by day, and for what earned each day's points.
- **Scores your workouts for you.** Record a run, walk, ride, swim or anything else with the
  watch's own activities, as usual. When it ends, PointTally works out its points from the time,
  heart rate and speed, using the programme's published tables.
- **Asks when it isn't sure.** A workout close to a points line is marked to check, and one
  yes/no question settles it ("was your average heart rate 132 or more?").
- **Taps you on the wrist** when today's steps or a workout earn points, when you reach the
  week's goal, when a workout needs checking, and on Saturday morning with last week's result.
  *Settings → Alerts* turns them all off.

The week runs from Saturday to Friday, and the goal is yours to set.

## How it works

PointTally is a watch app with a glance. After each workout it reads the watch's own activity
history and heart-rate history, rebuilds the session, and scores it against the programme's
rules. Nothing leaves the watch: no phone app, no account, no internet. A separate data field,
PointTally Live, can show what the workout in progress is worth, if you add it to an activity.

Because the watch keeps only a summary of each workout and a heart-rate sample a minute, a
rebuilt score is an estimate. When the estimate sits close to a points line, PointTally says so
and asks, instead of guessing.

## Screenshots

These are taken automatically from the watch simulator with demo data, and update whenever the
app's screens change.

<details>
<summary>Every screen, in five situations</summary>

| | Glance | Week |
|---|---|---|
| **Mid-week** | <img src="tools/screens/approved/midweek-glance.png" width="180" alt="Glance mid-week"> | <img src="tools/screens/approved/midweek-week.png" width="180" alt="Week mid-week"> |
| **Goal reached** | <img src="tools/screens/approved/goal-glance.png" width="180" alt="Glance with the goal reached"> | <img src="tools/screens/approved/goal-week.png" width="180" alt="Week with the goal reached"> |
| **Not updated lately** | <img src="tools/screens/approved/stale-glance.png" width="180" alt="Glance when it hasn't updated lately"> | <img src="tools/screens/approved/stale-week.png" width="180" alt="Week when it hasn't updated lately"> |
| **A new week** | <img src="tools/screens/approved/newweek-glance.png" width="180" alt="Glance on the first day of a week"> | <img src="tools/screens/approved/newweek-week.png" width="180" alt="Week on its first day"> |

**A workout to check**

| Glance | Week | Days | A day | The question |
|---|---|---|---|---|
| <img src="tools/screens/approved/tocheck-glance.png" width="150" alt="Glance with a workout to check"> | <img src="tools/screens/approved/tocheck-week.png" width="150" alt="Week with a workout to check"> | <img src="tools/screens/approved/tocheck-days.png" width="150" alt="The list of days"> | <img src="tools/screens/approved/tocheck-day.png" width="150" alt="A day with a workout to check"> | <img src="tools/screens/approved/tocheck-question.png" width="150" alt="The check question"> |

</details>

## Supported watches

| Watch | PointTally app | PointTally Widget | Workout data field | Model ID |
|---|---|---|---|---|
| Garmin vívoactive 5 | ✓ |  | ✓ | `vivoactive5` |
| Garmin Forerunner 165 | ✓ |  |  | `fr165` |
| Garmin Forerunner 165 Music | ✓ |  |  | `fr165m` |
| Garmin fēnix 7X, tactix 7, quatix 7X Solar, Enduro 2 | ✓ |  |  | `fenix7x` |
| Garmin vívoactive 6 (store only, not in the friends' kit) | ✓ |  |  | `vivoactive6` |
| Garmin vívoactive 4 |  | ✓ |  | `vivoactive4` |
| Garmin vívoactive 4S |  | ✓ |  | `vivoactive4s` |

The vívoactive 4 has no glances, so it gets PointTally Widget instead: the same week, checks
and manual entries, shown in the watch's list of widgets. It has no alerts, because these
watches can't show them, and it asks about more workouts near a points line, because they keep
heart rate only every two minutes.

More watches are planned.

## Install

PointTally is in the Connect IQ store: install it from the Connect IQ app on your phone, or
open [its store page](https://apps.garmin.com/en-US/apps/3e48675e-6b61-4ae2-a8ff-506b27229895)
there.

Weekly Points is a separate app that gets the week from Garmin with your own Garmin key. Its
widget, for watches such as the vívoactive 4 and fēnix 6 Pro, has
[a store page too](https://apps.garmin.com/en-US/apps/1b3e016b-7b5e-4483-9bd0-7e1d87db5a96).
The store shows it under another name. It is new, and so far tested only in Garmin's simulator.

PointTally can also be copied onto the watch from a PC (sideloading). If you were sent a Tally kit (a
zip), unzip it and follow *How to install* inside: on Windows an installer does the copying,
with no developer tools. A school or work laptop may block the installer; the how-to also shows
how to copy the app by hand. Otherwise it needs the developer tools below.

The store copy is a separate install from a sideloaded one. Past weeks don't carry over, so
keep the sideloaded copy until you no longer need them. Then remove it, because while both are
on the watch both run and your alerts arrive twice.

## Using it

1. **Add the glance.** On the watch, scroll the glance loop, choose *Edit*, and add PointTally.
   On a vívoactive 4, PointTally Widget joins the widget list instead: swipe to it, and tap it
   for the week.
2. **Set it up.** The first time you open PointTally it asks once for your weekly goal and your
   birth date (your maximum heart rate comes from your age). To change them later, tap the week
   and choose *Settings*. Without a birth date it uses the birth year in your Garmin profile.
   Changing your birth date or max heart rate re-scores this week's workouts, and last week's
   while that week can still change.
   Installed from the store, PointTally also has the same
   settings in Garmin Connect on your phone. The last line of *Settings* says which version is
   installed: one ending in `-b` and a number, such as `1.0.0-b3`, is a beta.
3. **Train as usual.** Record workouts with the watch's own activities. A few minutes after one
   ends, it appears in the week.
4. **Answer a check** when one appears: tap the week, then *To check*. The workout's average heart
   rate is in the watch's activity history.
5. **Log the rest.** *Manual entries* adds points for a gym class or an event.

## Accuracy and limits

- The programme's own tally is the authority. PointTally aims to match it exactly, and is checked
  against it week by week, but it can't see what the programme sees.
- A workout close to a points line shows a range (such as *100–200?*) until you answer its check.
  The week counts the lower number until then.
- The programme's tally lags a day or two, so PointTally usually knows first.
- It starts with the week you install it in: earlier workouts that week count, older ones don't.
- Only the watches listed above are supported, and everyone is assumed to be 18–64, the age group
  the programme's main table covers.

---

## For developers

PointTally is written in Monkey C for Garmin Connect IQ (SDK 9.2.0). The apps share their
scoring code, and that code is tested on its own, off the watch.

### Make it yours

Clone or fork it and change what you like, by hand or with a coding agent: agents read
[AGENTS.md](AGENTS.md), and the maintainer's own process ([MAINTAINING.md](docs/MAINTAINING.md))
isn't needed. The shortcuts below are Windows `.cmd` files. On Linux or macOS you need only
Docker, Python 3 and Git: [COMMANDS.md](COMMANDS.md#linux-and-macos-docker) has the commands that
build and test there.

**Set up, once:**

1. Install a JDK (Temurin 21), Python 3, Git and the [GitHub CLI](https://cli.github.com/)
   (`gh`, signed in: the CI and screenshot shortcuts use it).
2. Install the [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/) with Garmin's SDK
   Manager (it needs a free Garmin account), set SDK 9.2.0 as current, put its `bin` folder on
   your PATH, and download the device files for every supported watch: `Check-Repo.cmd`
   compiles them all (vívoactive 5 and 6, Forerunner 165 and 165 Music, fenix 7X, vívoactive 4
   and 4S). The SDK runs on Windows, macOS and Linux; only the `.cmd` shortcuts are Windows-only,
   and AGENTS.md (Commands) has the plain `monkeyc` / `monkeydo` commands they wrap.
3. Make a developer key and keep it outside the repo, where the scripts look for it:

   ```powershell
   mkdir -Force $HOME\.garmin
   openssl genrsa -out $HOME\.garmin\developer_key.pem 4096
   openssl pkcs8 -topk8 -inform PEM -outform DER -in $HOME\.garmin\developer_key.pem -out $HOME\.garmin\developer_key.der -nocrypt
   ```

   (`openssl` comes with Git for Windows. VS Code's Monkey C extension can also make a key:
   *Monkey C: Generate a Developer Key*.)
4. Turn on the Git hooks and check everything builds: `Check-Repo.cmd -InstallHooks`, then
   `Check-Repo.cmd`.
5. On your fork, turn on GitHub Actions (the Actions tab), so `CI-Test.cmd` can run the tests.

**Try a change:** the screens' code is in `apps/glance/source/` (the week is `WeekView.mc`,
the glance `TallyGlance.mc`), and every colour is in `apps/glance/source/Palette.mc`.
`Sim.cmd open -Project glance -Demo` shows the app in the simulator with a demo week; `Deploy-Watch.cmd -Project glance` puts it on a watch plugged in over USB, as Tally Dev.

**A change is done when** `Check-Repo.cmd` passes, `CI-Test.cmd` passes (a change to a screen
fails its screenshots until you look at the new pictures and approve them with
`Approve-Screens.cmd`), and the commit messages follow [CONTRIBUTING.md](CONTRIBUTING.md#commit-messages).

**Publishing your own version on the store** is possible but not streamlined yet: the tools are
built around the published PointTally. What it takes:

1. A Connect IQ developer account (Garmin's
   [publishing guide](https://developer.garmin.com/connect-iq/core-topics/publishing-to-the-store/)),
   and your developer key kept safe: the store ties every future update to the key that signed
   the first upload.
2. Your own app IDs, 32 hex digits each (any random UUID without the dashes). The IDs in the repo
   are the published app's, and the "never change them" notes and tests guard that app. Replace
   every copy (`git grep -n` each old ID finds them: the four `apps/*/manifest.xml`,
   `tools/screens/gen/manifest.xml`, `tools/store/app_ids.json`), then update the tests in
   `tools/ci/test_ci.py` that pin them, which will fail until you do.
3. Your own name, words and pictures: `AppName` in each app's `resources/strings/strings.xml`,
   the dev build's name (`apps/glance/channel/dev/name/` and `DEV_NAME` in
   `tools/store/build_store.py`), the launcher icons in `apps/*/resources/drawables/` and
   `apps/glance/icons/`, and in `tools/store/` the description (written for one programme), the
   privacy note (its contact, and a page of your own to host it), the store images and the
   banner photo (the maintainer's wrist). `tools/store/assets.py` redraws the images; it needs
   the SDK's device files and fonts.
4. Releases: the steps in CONTRIBUTING.md (Versions and releases) are written for the maintainer
   but work the same on a fork. The store build takes only a version tag that is on GitHub
   (`Release.cmd -Tag` pushes it), and a release needs a beta first unless you pass `-SkipBeta`.
5. The store words' values the repo never holds: `Fill-Store.cmd` reads them from
   `~/.garmin/store-vars.env`, one `KEY=value` per line, one for every `{{KEY}}` left in
   `tools/store/listing.md` (today `PROGRAMME` and `PUBLISHER`).

The repo checks refuse the wellness programme's brand names everywhere (`BRAND_WORDS` in
`tools/ci/repo_checks.py`). That is this project's rule, to stay clear of its trademarks; keep
it unless you have a reason not to.

### Layout

| Path | What it holds |
|---|---|
| `apps/glance/` | The watch app and its glance: the product |
| `apps/widget/` | PointTally Widget for watches without glances; it compiles `apps/glance/`'s code and adds its own front screen |
| `apps/api/` | PointTally API, a test build that asks Garmin's Personal API for each workout's exact heart rate; it compiles `apps/glance/`'s code (`-Project api`; `tools/api_key.py` puts your key in its settings file) |
| `apps/weekly/` | Weekly Points, a separate, simple app on private trial for every recent Garmin watch, fed only by Garmin's Personal API (`Build-Api-Beta.cmd` builds its store file, `--public 2.0.0` the public one) |
| `apps/weekly-widget/` | Weekly Points for older watches such as the vívoactive 4, as a widget; it compiles `apps/weekly/`'s code (`Build-Api-Beta.cmd --widget`). In the store since 28 December 2026 |
| `apps/field/` | The data field for the workout in progress |
| `shared/` | The rule code both apps compile; every rule value is in `shared/source/PointsConfig.mc` |
| `reference/` | The programme's official points tables, as CSV |
| `tools/` | Simulator, deploy, watch-log and FIT-file tools; `tools/ci/` holds CI's checks; `tools/screens/` the screenshots; `tools/store/` the store build, its app IDs, and the store page's words, privacy note and images |
| `docs/` | Vision, decisions, platform notes, feature specs and the old roadmap's history |

### Build and test

You need a JDK, the Connect IQ SDK with the supported watches' devices, and a developer key
(kept outside the repo). On Windows the `.cmd` shortcuts at the root do the common jobs:

| Shortcut | What it does |
|---|---|
| `Sim.cmd open -Project glance [-Demo]` | Build, start the simulator and load the app (`-Demo` seeds a demo week); `-Project widget` for the widget |
| `CI-Test.cmd` | Run the unit tests and screenshots of each app the branch changes in GitHub's CI, and print the result (`--new` starts a fresh manual run, which tests every app) |
| `Sim.cmd test -Project glance` | Run the unit tests in the local simulator (slow; for working offline) |
| `Sim.cmd screens -Project glance -Device <id>` | Capture every screen for another supported watch, to look at by hand |
| `Check-Repo.cmd [-MonkeyC]` | Run CI's checks locally, compiling the apps a change touches (`-MonkeyC` adds every app's tests) |
| `Approve-Screens.cmd` | Approve a UI change's new screenshots from its CI run |
| `Catalogue.cmd` | Capture every screen on every watch in GitHub's CI and open one page showing each with the numbers it should show |
| `Deploy-Watch.cmd -Project glance` | Build and copy the app to a watch plugged in over USB, where it shows as Tally Dev |
| `Build-Kit.cmd` | Build the friends' kit zip in `dist\` from a release: the app for every supported watch except the store-only ones, the installer and the how-to |
| `Build-Store.cmd [-Beta]` | Build the store upload file in `dist\store\` from a release, with the store's own app ID (`-Beta`: the store beta's) and, in the release only, Settings' Health and Write log left out, and print the version to type into the upload form. A release needs a store beta of its version first |
| `Fill-Store.cmd` | Write the store page's words to `dist\store\text\` as text files ready to paste, filling the placeholders from `%USERPROFILE%\.garmin\store-vars.env` on your own PC |
| `py tools/store/assets.py --upload` | Write the store banner to upload to `dist\store\banner.png`, naming the programme in its tagline from the same `store-vars.env` (the banner in the repo leaves the name out) |
| `Release.cmd -Beta` | Release the next version: opens its pull request (`-Here` puts it in the current branch's instead), and `-Tag` marks it once merged |

Every build from the repo is the dev build: on the watch it is a separate app from the store's,
named Tally Dev with a DEV badge on its icon, and its logs say `dev` and the commit. Only
`Build-Store.cmd` makes the store's beta, whose icon has a BETA badge, and the release.
[CHANNELS.md](docs/CHANNELS.md) explains
the three builds and how a change goes from one to the next.

On Linux, and in CI, everything runs in a pinned Docker image with the simulator. See
[COMMANDS.md](COMMANDS.md) for every command and [AGENTS.md](AGENTS.md) for the architecture
in depth.

The store ties the app to the developer key that signed its first upload: without that exact
key, no update can ever be uploaded. Keep copies of it off this PC before the first upload.

### Screenshots

CI captures every screen of the app in the real simulator, on the vívoactive 5 for every
change and on one watch of each other screen type for a release, compares each one pixel for
pixel with that watch's images in `tools/screens/approved/`, and fails on any change until it
is approved. Approving also
rebuilds this README's hero image, so the pictures here always show the current app. See
[CONTRIBUTING.md](CONTRIBUTING.md#checks).

The [Supported watches](#supported-watches) table is checked too: its model IDs must match the
products in each app's `manifest.xml`, so adding a watch to an app means adding it there.

### Docs

- [VISION.md](docs/VISION.md): what the product is for, and how to judge a design.
- [AGENTS.md](AGENTS.md): the architecture in depth and the rules for any coding agent (or person).
- [MAINTAINING.md](docs/MAINTAINING.md): the maintainer's process: a private roadmap board, specs and releases. You don't need it to change the app.
- [features/](docs/features/): the spec for each feature, agreed before it's built.
  `Spec.cmd` shows one as a page in the browser, from whichever worktree is building it.
- [CHANNELS.md](docs/CHANNELS.md): the dev, beta and release builds, and how a change ships.
- [DECISIONS.md](docs/DECISIONS.md): the choices behind the design, and why.
- [PLATFORM.md](docs/PLATFORM.md): the Connect IQ facts those decisions rest on.
- [CONTRIBUTING.md](CONTRIBUTING.md): branches, commit messages, pull requests and CI.

## Disclaimer

PointTally is an independent project. It is not affiliated with, endorsed by or connected to
the wellness rewards programme, the company that runs it, or Garmin. The points it shows are an
estimate; the programme's own tally is always the one that counts. It comes with no warranty
(see sections 15 and 16 of the licence).

Garmin, Connect IQ and vívoactive are trademarks of Garmin Ltd. or its subsidiaries.

## Licence

Copyright (C) 2026 Reece Valentine

PointTally is free software: you can redistribute it and/or modify it under the terms of the
[GNU General Public License, version 3](LICENSE) (GPL-3.0-only).
