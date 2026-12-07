# 021 — Store publication

**Issue:** #93
**Roadmap:** `021` · **Area:** platform · **Branch:** `feat-store-publication`

## In short

- PointTally, the glance app, listed free on the Connect IQ store.

## Where it sits

- Needs first: the install-week cutoff and a backed-up signing key
- Affects: the release steps, the README and the friends' kit
- Next: a store beta, then the upload; review takes up to two weeks

## Changes

- Anyone with a supported watch installs it from the Connect IQ phone app
- The first time it opens, it asks once for goal and birth date
- A store page: icon, banner, screenshots and an honest description
- A short privacy note: your data stays on the watch
- One command builds the upload file from a release
- Every watch on the list is checked automatically before each release
- Friends can move to the store, starting with an empty history

## Your call

1. Which apps go on the store? **Decided (2 Nov):** the glance app only
2. Which watches at launch? **Decided (8 Nov):** the kit's four plus the vívoactive 6
3. Store name? **Decided (8 Nov):** PointTally
4. Price? **Decided (8 Nov):** free, with no donation link
5. App identity? **Decided (8 Nov):** new for store builds; the kit keeps the old one
6. Try a private store beta before the real upload? **Decided (8 Nov):** yes
7. Whose rules does the page name? **Decided (8 Nov):** South Africa's 2026 table, ages 18 to 64
8. Where does the privacy note live? **Decided (8 Nov):** a small public page; the repo stays private
9. Support contact? **Decided (8 Nov):** an address you already have; changed 26 Nov to the public project address reecev.dev@gmail.com, which may appear in the repo (user)
10. A first-open prompt for goal and birth date? **Decided (8 Nov):** yes, once
11. What must a watch pass to be listed? **Decided (8 Nov):** builds, launches, screens checked
12. How does the page describe the watches? **Decided (8 Nov):** tested on, also designed for

## Not doing

- The workout data field, and PointTally Widget for the vívoactive 4
- Watches beyond the launch list (wider support is its own item)
- Other countries' or age groups' points tables

## Risks

- Sessions and scoring: none; the app's scoring is unchanged
- Memory: phone settings add a little; checked on each watch
- Existing installs: past weeks stay behind; remove the old copy or alerts double
- Lost signing key: no more updates ever; back it up before uploading
- Other ages or countries score wrongly; the store page says so

## Done when

- PointTally shows in the Connect IQ store and installs from your phone
- Changing the goal on the phone changes it on the watch
- A new user is asked for goal and birth date once
- A friend installs it from the store with no PC

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

Research done 2 Nov 2026; sources are listed under [Sources](#sources). The issue's comment of
the same date summarises it. Decision 1 is the user's comment on #93 (2 Nov): "focus on the
glance to publish", which narrows D-032's two listings to one for now.

### Acceptance criteria

**Before the upload**

- [x] `install-cutoff` merged (a stranger's first open asks nothing about earlier weeks). PR #138.
- [x] The developer key is backed up off the PC (two places), and the README's developer half
      says why. Checked by the user (26 Nov). `key-backup` (issue #178).
- [x] `apps/glance/resources/settings/settings.xml` offers weekly goal, the birth date group,
      max HR override and step alerts, with the same ranges as the on-watch menu; a change made
      from the phone reaches the glance and the next wake (`onSettingsChanged`). Unit test for
      the ranges against `NumberRange`; simulator (Trigger App Settings). `phone-settings` (issue #133, PR #145);
      the phone checks themselves run in the private beta.
- [x] Every product in the glance manifest builds in CI and launches headless in the simulator
      with its glance and background peaks within budget (decision 11). A failure on any
      product fails the release's PR (a PR that changes the version); other PRs skip this.
      `ci-watch-checks` (PR #172).
- [x] One representative of each screen group on the launch list passes the screens tour in
      CI against its own approved images, and the user has looked through each new set.
      `store-screens` (PR #185, sets approved by the user 15 Nov); FR165 re-approved in
      `fr165-layout` (PR #189).
- [ ] Glance and background peaks unchanged within 1 KB on every listed product (CI `HEALTH`).
- [x] Launcher icons at each product's own size (VA5 56, FR165 54, fenix 7X 40), so the export
      prints no scaling warning. `store-watch-list` (PR #174); the export fails on one (PR #176).
- [x] `Build-Store.cmd` (`tools/store/build_store.py`) builds `Tally.iq` from a release tag
      with the real key, `-e -r -w -l 3`, with the store's app ID, refuses a beta version or a
      dirty tree, and prints the version to type into the upload form. CI runs the same export
      with its throwaway key when `apps/glance` or `shared/` changes, so a packaging error fails
      the PR. `ci-store-export` (PR #176), `build-store` (issue #168, PR #186).
- [x] Store assets under `tools/store/assets/`, made by `tools/store/assets.py` from the
      screens in the simulator's watch pictures (store-day-shots, 3 Dec): icon 500×500,
      hero 1440×720, five square screenshots, each within the
      size limits below. Repo checks: no brand words in them or in the listing text.
      `store-images` (issue #169, PR #180).
- [x] `tools/store/listing.md`: the description, what's new and the permission notes, ready to
      paste; reviewed by the user. Says "Tested on the vívoactive 5. Also designed for" the
      other listed watches (decision 12), and tells existing kit users past weeks don't move.
      Pasted into the beta upload 26 Nov; the form refused "<" and ">", so "Settings > Alerts"
      was reworded.
- [x] `tools/store/privacy.md` written and published by the user's OK as a small public page
      (decision 8); the listing links it. This repo stays private (`repo-public-milestone`).
      Published 15 Nov at https://reeeceval.github.io/pointtally-privacy/;
      the listing now carries that address (filled in 26 Nov).
- [x] First open of the app asks once for weekly goal and birth date, then never again; backing
      out counts as answered and leaves the defaults (decision 10). Mirrors the Settings and
      phone paths; a test covers asked once and each value reaching the summary.
      `first-open-prompt` (PR #173).

**Beta (private)**

- [ ] A beta `.iq` with a beta app ID of its own (`Build-Store.cmd -Beta`) uploaded with "Beta App"
      ticked; installed on the VA5 from a phone signed in to the uploading Garmin account (its store page, signed in on
      the phone); phone settings change the goal; a workout
      rebuilds; the log's file name noted.
      26 Nov: 1.0.5 (from v1.0.0-b5) uploaded, verified and installed while still pending;
      permissions shown, first open asked once, phone settings reached the watch. A workout,
      a store alert and the log's file name are still to see (`pre-store-release`).

**Release**

- [ ] `Release.cmd -Final` gives `1.0.0`; tagged; `.iq` built from the tag and uploaded.
- [ ] While pending, the developer download installs beside the kit build on the VA5 without
      touching it. The README's install notes say past weeks don't carry over and to remove the
      kit copy, since both copies wake and send alerts.
- [ ] Approved and listed; a friend installs from the store without a PC.
- [ ] README: a store link at the top of the users' half; the kit kept for the widget only.

### Approach

**Upload file.** `monkeyc -e -r -w -l 3 -f apps/glance/monkey.jungle -y <key> -o <dir>/Tally.iq`.
Tried 2 Nov in CI's image (SDK 9.2.0): builds all seven part numbers of the four products in
45 s, 530 KB, a 7-zip archive holding `manifest.xml`, `manifest.sig2`, `dev_key.pub` and one
signed `Tally.prg` plus `debug.xml` per part number. Warnings only: launcher icon scaling
(fr165, fr165m, fenix7x) and two unreachable statements. The manifest has no `version`
attribute and needs none: the version is typed into the upload form. Use `Version.mc`'s value.
`-o` needs a folder part (forum: a bare name fails on some SDKs). The store's minimum SDK for
uploads is 8.1 (Jul 2025); we are on 9.2.

Built (`build-store`, 15 Nov): `Build-Store.cmd` runs `tools/store/build_store.py`. It takes
only a real release's tag: after fetching, the local tag's commit must equal GitHub's (the
peeled commit of the annotated tag `Release.cmd -Tag` pushes) and be merged into
`origin/main`, with no bypass. It checks that commit out into a temporary worktree, swaps the
ID into that copy's manifest, makes the generated rules there and calls
`tools/ci/store_export.py --local`. `--local` calls the SDK's `monkeybrains.jar` with
`-Xmx768m` instead of `monkeyc.bat` (its fixed 1 GB heap crashed this PC's JVM on 9 Nov), sends
crash files to the temp folder (deleted after a good run, named in the error after a failed
one) and prints no GitHub annotations; CI's call is unchanged. The file lands in
`dist\store\release\Tally.iq` (`beta\` for `-Beta`; one name, so the `.prg` inside stays
`Tally.prg`), and the tool reads its `manifest.xml` back with Windows' `tar` (the `.iq` is
7-Zip) to check the ID. The version it prints is `Version.mc`'s for a release. A beta is typed
numbers only (user, 15 Nov): `X.Y.(Z*100+N)`, so `1.0.0-b5` is `1.0.5`. The beta listing keeps
that style for good, and a beta's number stays under 100 (the tool refuses b100).

**Watch checks (decision 11, moved here from `022` on 8 Nov).** The store offers the app to
every product in the manifest, whatever the description says, so the manifest is the promise
and a compile alone doesn't earn a place on it (the Instinct 3 Solar compiled but ran out of
memory at launch, DEVICE_SUPPORT §2). A screen group is one size, shape and display type; one
representative passes the tour, as `022` decided, and every product still gets its own build
and launch. Today only the VA5 meets this: `tools/ci/monkeyc.sh` defaults `DEVICE` to
`vivoactive5` and CI's matrix is per app, the other kit models are compiled only by pre-push,
`tools/screens/approved/` holds one VA5 set, and `compare.py`'s `BUDGETS` covers only the
glance. So: a per-product CI matrix for the launch list, approved images per screen group, and
a background budget. The background reading is the `HEALTH` peak, which misses the Storage
write (`wake-peak-memory`, #110); use it as the bar here and leave the whole-wake measure to
that item. Worn accuracy is separate: the rebuilt average is only measured on the VA5, so the
listing says "tested on" for worn watches and "also designed for" the rest (wording still to
be agreed in the listing text).

**Signing key and app ID.** The `.iq` carries `dev_key.pub`, and the store ties the app to it:
every later upload must be signed with the same key. Losing `~/.garmin/developer_key.der` ends
updates for good, so back it up before the first upload. The store build gets a **new app ID**
(decision 5, user's call 8 Nov), generated once and kept in `tools/store/`: both IDs live in
`tools/store/app_ids.json`, made on 15 Nov (release `d1a1e4637f134aa6941abda1ccb3486d`, beta
`f7f5f803156d43bb9224228e6b4cf025`). They are not secret and must never change: the store knows
the app by its ID, so a new one would be a new app that no install could update to. The tool
only reads them and stops on a missing or malformed one, and a test pins both. The manifest keeps
`e6b284d17cc5419c80eb12c6145b42e8` for kit and development builds; `build_store.py` swaps the
ID in a temporary copy of the manifest, never in the repo. Storage and Properties are per app
ID, so the two never share data: a store install can't damage a sideload, and no past week,
manual entry or answer moves across. On a watch running both, each copy wakes and scores, and
step alerts arrive twice, hence the removal note. A store install takes a store-generated
`.prg` name, so the log becomes `LOGS/<that name>.TXT`: make `pull_watch.ps1` and
`quality_report.py` find it by the journal's first line rather than the name, and only then
retire the kit copy on the author's watch.

**Beta.** Garmin's beta needs an app ID different from the release's, so this is a third ID; it
is visible only to the uploading account and tests the phone install and phone settings.
`Build-Store.cmd -Beta` swaps the ID in a temporary copy of the manifest (as the screens build
does with `entry`), never in the repo. It takes only a beta version (`1.0.0-bN`), so the beta listing's versions keep rising.
Installing it (15 Nov, forum): outside China the dashboard's download button reportedly doesn't
work, so copy the app's link from the dashboard and open it on a phone whose Connect IQ app is
signed in to the uploading Garmin account. Testers can't be invited, so the beta is the user
alone; friends test after approval or keep the kit. A beta may stay pending forever and still
install. Found on the first beta (26 Nov): its store page is
`https://apps.garmin.com/en-US/apps/<dashboard app id>` (without `en-US` it isn't found).
Open it in the phone's browser, sign in there (menu, Sign In) with the uploading account,
reload, and Install; signed out, the page says not found. It installed while still pending.
The form takes a numbers-only beta version (1.0.5) and refuses `<` and `>` in the
description.

**First-open prompt (decision 10).** In the app only, never the glance, so it costs the glance
no memory. Reuse the Settings pickers and `NumberRange` ranges. CLAUDE.md's rule on a second
path applies: read what the Settings and phone handlers do after the write and do the same.
The first rebuild can run before the answer, scoring against the Garmin profile's birth year,
and `036` (re-scoring when max HR changes) doesn't exist yet: check what a session already
stored does once the answer lands. A "prompted" flag in Storage marks it done, and a user
already on the app (a sideload update) isn't asked if a goal or birth date is already set.

**Phone settings.** Sideloads never had them; store installs get them in the Connect IQ app and
Garmin Express. Mirror the field's `settings.xml` and add `weeklyGoal` and `stepAlerts`.
Settings reach the app as Properties; add `TallyApp.onSettingsChanged` to rebuild the glance
summary (`Week.update`) and refresh open views. The background already reads Properties each
wake. Strings need titles and descriptions; keep the on-watch menu as the main path.

**Store assets** (brand guidelines, forum-reported limits; check the form on upload):

| Asset | Size | Limit | Source |
|---|---|---|---|
| Store icon | 500×500 sRGB, 10 px padding, solid non-black background, no Garmin marks | 300 KB | the launcher icon's tally-mark ring, redrawn large |
| Hero image | 1440×720 | ~2 MB | three of the simulator's watches and the owner's wrist, with the name and an English tagline (`store-hero-banner`, #225); the copy to upload names the programme and is built locally (`assets.py --upload`) |
| Screenshots | square (non-square is stretched) | 150 KB each, PNG | in the simulator's watch pictures, VA5 and fenix 7X taking turns (user, 3 Dec): week, a day, the day list, the check question, the glance |
| On-watch store icon | 128×128 | optional | skip |

**Listing text** must, by the App Review Guidelines (4a, 4b, 1c, 3c, 2b): list every feature and
limit (supported watches; one country's 2026 table; ages 18–64; a rebuilt score is an
estimate and may ask a question; heart-rate history depth); state no phone, account or
internet is needed; say it is not affiliated with Garmin or the programme ("the wellness
rewards programme", never its name, D-017); say it is not a medical device and is for
information only; give the support route and its limits; link the privacy note; explain each
permission (background wakes after workouts, heart-rate history, birth year, notifications).
The programme's name stays out even though members search for it: people find the app by
word of mouth and the README, not store search.

**Privacy note** (`PRIVACY.md`, linked from the listing): data processed (activity summaries,
heart-rate history, steps, birth date, settings), all on the watch; nothing collected, sent or
shared; deleting the app deletes it; contact address. It lives in `tools/store/privacy.md` and
is published as a small public page with no link to this repo: since 15 Nov a GitHub Pages
site, https://reeeceval.github.io/pointtally-privacy/. It also says Garmin receives crash
reports from store apps (found by `store-words`), so the note doesn't claim nothing ever leaves
the watch. The contact is one of the user's existing addresses
(decision 9): it goes in the upload form and the published page, never in this repo. The
guidelines (3c) require a notice of
the developer's own; GDPR obligations are light because nothing is collected off the device.

**Accounts and policy.** Upload at apps-developer.garmin.com (the developer dashboard moved there,
Nov 2025). Accept the Connect IQ Developer Agreement; the account name must be a real name or
an alias that impersonates no one. Trader verification (EU Digital Services Act) is required
only for apps that ask for money, tips included (announcement, 23 Dec 2024): a free app with no
donation link needs none. Rejection reasons are emailed to the **app's** contact address, not
the account's. Reviews are "within 72 hours" officially, but since early Oct 2026 a submission
backlog has held new apps up to two weeks, with paid merchant accounts ($100 a year) promised
priority. Plan the upload a fortnight before it's wanted; don't pay for priority.

**Licence.** The repo stays private at launch, so the listing links no source. The user is the
only copyright holder, so distributing their own binaries isn't bound by the GPL and the
Developer Agreement's licence to Garmin doesn't conflict (a reading, not legal advice; holds
only while the app contains no third-party GPL code). Source follows if the repo goes public.

**Rejected alternatives.** Publishing the field as well (user's call, 2 Nov). Opening up all
69 tier A watches at launch: each product is a promise of a simulator look (DEVICE_SUPPORT §10);
that is the device-breadth item. Keeping the sideload's app ID for the store: past weeks could
carry over, but whether the switch wipes Storage is undocumented, so the user chose separate
IDs (8 Nov). A new ID in the manifest for every build: the user kept kit builds separate. A gated or unlisted store page: the store has none; a listing must pass review anyway.

### After launch

- New devices appear only after an SDK device update and a re-upload: a periodic release adds
  them (DEVICE_SUPPORT §10).
- Store reviews can't be answered privately; point users to the support address in the
  description.
- The kit keeps building for the widget, and for anyone without the phone app.

### Rollback

Before approval: delete the upload in the dashboard; nothing reaches users. After: hide the
app or upload a fixed version (a new upload can reset popularity stats, forum). Phone settings
are additive: removing `settings.xml` leaves the on-watch menu working. The `.iq` tooling and
CI export step are separate files and revert cleanly.

### Sources

- [App Review Guidelines](https://developer.garmin.com/connect-iq/app-review-guidelines/) (last updated 13 Oct 2021, read 2 Nov 2026)
- [Publishing to the Store](https://developer.garmin.com/connect-iq/core-topics/publishing-to-the-store/) and [Beta Apps](https://developer.garmin.com/connect-iq/core-topics/beta-apps/)
- [Connect IQ brand guidelines](https://developer.garmin.com/brand-guidelines/connect-iq/): icon and hero sizes
- [Trader verification](https://forums.garmin.com/developer/connect-iq/b/news-announcements/posts/trader-verification) (23 Dec 2024)
- [Changes to the Connect IQ Store](https://forums.garmin.com/developer/connect-iq/b/news-announcements/posts/changes-to-the-connect-iq-store) (20 Nov 2025): phone app only, dashboard moved
- [Minimum SDK 8.1 for uploads](https://forums.garmin.com/developer/connect-iq/f/discussion/414912/in-july-we-will-be-setting-the-minimum-sdk-version-to-8-1-for-uploading-apps-to-the-store) (forum, 2025)
- [Review delays](https://the5krunner.com/2026/10/16/connect-iq-store-delays/) (16 Oct 2026) and [Notebookcheck](https://www.notebookcheck.net/Garmin-Connect-IQ-Flood-of-AI-apps-causes-delays-Garmin-promises-improvements.1428354.0.html) (19 Oct 2026)
- [Image size limits](https://forums.garmin.com/developer/connect-iq/f/connect-iq-web-store/427625/i-want-nice-things-reasonable-image-size-limitations) (forum, users not staff)
- [App approval exceptions](https://forums.garmin.com/developer/connect-iq/w/wiki/10/app-approval-exceptions) (wiki, May 2024): medical wording
- [Rejection reasons by email](https://forums.garmin.com/developer/connect-iq/f/connect-iq-web-store/426127/reasons-for-an-iq-store-app-to-be-rejected-after-review) (forum)
- [Sideload and store file names](https://forums.garmin.com/developer/connect-iq/f/discussion/360007/prg-app-names/1751383) (forum)

### Verification

- 2 Nov 2026: `monkeyc -e -r -w -l 3` export of the glance app in CI's image, SDK 9.2.0, with a
  throwaway key: 7 of 7 builds, `Tally.iq` 530 KB; contents and warnings as in Approach.
- 15 Nov 2026 (`build-store`): `build_store.py` on this PC with the real key, SDK 9.2.0, both
  forms, from throwaway local tags at the branch's HEAD (deleted after). That was before the
  tag check existed, which now refuses such tags: 8 of 8 builds (5 watches, 8 part numbers)
  each, 731 KB, no scaling warning. The release file's manifest carries `d1a1e463…`, the
  beta's `f7f5f803…`, neither the kit's ID; the repo's manifest unchanged, no worktree, temp
  folder or `hs_err` left. Not yet seen: a full real-key build that passes the tag check,
  which needs the next beta tag on main (`v1.0.0-b4` predates the launcher icons).
