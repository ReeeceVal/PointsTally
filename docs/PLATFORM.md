# Connect IQ platform facts

What the platform allows, and where each fact came from. Recorded so the product-shape fork
(ROADMAP #027, DECISIONS D-028) is decided on evidence rather than memory. These are facts, not
decisions: the choices that rest on them live in [DECISIONS.md](DECISIONS.md).
How these facts vary across other watches is in [DEVICE_SUPPORT.md](DEVICE_SUPPORT.md).

Checked on 2026-09-15 against Connect IQ SDK 9.2.0 and the SDK's Vivoactive 5 device definition
(Connect IQ 5.2.0). Re-check a fact before building on it if the SDK or the target device changes.
The rows marked `measured` were added on 2026-09-16 while building ROADMAP #027; the ones that
still say `spike` need the watch and are answered by that spike's wear days.

**Source key.** `docs`: Garmin's API reference or the SDK's offline core topics (`<sdk>\doc`).
`device file`: `%APPDATA%\Garmin\ConnectIQ\Devices\vivoactive5\` (`compiler.json`,
`vivoactive5.api.debug.xml`). `forum`: developer forum reports, not verified by us.
`measured`: observed here, with the compiler or on the watch; the note says which item measured it.
`spike`: unknown until #027 measures it on the watch.

## App types and identity

| Fact | Source | What it means for us |
|---|---|---|
| One manifest has one app ID and one app type (`datafield`, `watchApp`, `watchFace`, `audioContentProvider`, …). | docs | The data field and a glance app are two separate apps, with two store listings. |
| From API 4.0.0 there are no separate widgets: a device app shows in the glance list only if it implements `getGlanceView()`, and the same app opens full screen when selected (a "super app"). | docs | The glance and the week view are one device app. |
| A data field cannot have a glance. | docs | Weekly progress in the glance list needs a device app. |
| **Not every activity profile accepts a Connect IQ data field.** On the VA5, the Soccer (football) profile's data screens offer no Connect IQ field, so PointTally can't be added to it. | observed by the user on the watch (1 Oct 2026) | Some activities can **never** be captured by the field, whatever the user does. Only the glance app's rebuild covers them, which backs D-032. Which other profiles are affected is unknown (#010). |
| VA5 memory limits: data field **256 KB**, glance **64 KB**, background **64 KB**, device app **768 KB**, watch face 128 KB. | device file | The glance has to draw from a small precomputed summary. The core topic's "32 KB for most devices" is out of date for the VA5. |
| Only code annotated `(:glance)` loads in glance mode, and only `(:background)` code in the background process. | docs | Shared rule code needs those annotations before a glance or background task can use it. |
| **A background service cannot call un-annotated code.** Without `(:background)` the compiler refuses: `Value 'Classifier' not available in all function scopes`. | measured (#027, SDK 9.2.0) | Confirms the row above, as a hard error rather than a memory hint. |
| **Putting `(:background)` in the data field's own sources breaks the field.** The compiler then treats the field as a background application: `ERROR: The 'Background' permission is required in the manifest file in order to create a background application`. Adding that permission makes it compile but pulls `PointTallyApp`, `SettingsMenu` and everything they touch into background scope. | measured (#027) | A data field and a background app **cannot share one annotated source file**. #027 generates annotated copies instead (D-031); the spec's original "annotations don't change a data field's behaviour" was wrong. |
| Several annotations go in one list: `(:background, :glance)`. A declaration with no annotation is foreground-only. | measured (#027) | How to make one module available to more than one scope. |
| An app class annotated `(:background)` has **every** method type-checked against the foreground, background *and* glance scopes. Methods that only ever run in one scope use `(:typecheck(disableBackgroundCheck))`, `(:typecheck(disableGlanceCheck))` or `(:typecheck([disableBackgroundCheck, disableGlanceCheck]))`. | docs (Monkey Types), measured (#027) | Keeps views out of the 64 KB background and glance scopes without fighting the checker. |
| **`AppBase.onStart` runs in every process**: the app, the glance and the background service, not only when the app opens. Calling foreground-only code from it crashes the glance and every background start with `Illegal Access (Out of Bounds)`, `Failed invoking <symbol>`, and a `typecheck` escape on `onStart` hides that from the compiler. | measured (VA5, `CIQ_LOG.YML`, 29 Oct 2026, PR #81) | `onStart` calls only `(:background, :glance)` code and keeps the checker on; the repo checks refuse an escape there. Foreground-only start work goes in `getInitialView`. |
| A jungle's `sourcePath` includes **subdirectories** of each listed folder. | measured (#027) | `source/shared/` needed no jungle change for the field. It also means a listed folder pulls in its `test/` subfolder, so #028 split `shared/source/` from `shared/test/`. |
| The manifest app type for a device app is `watch-app`, not `watchApp`. | measured (#027) | `Unknown app type: watchApp` otherwise. |
| **A store install gets a generated 8-character file name** (on the VA5 the private beta is `GBQA5923.*` in `GARMIN\Apps\DATA` and `SETTINGS`), not the `.prg` name, and gets no log until `GARMIN\Apps\LOGS\<name>.TXT` exists. Other store apps sit beside it under names of the same shape, so the name is found by reading each `SETTINGS\*.SET` for the app's own property keys. | measured (VA5, 28 Nov 2026, `pre-store-release`) | The watch-check tools must find a store build by its settings keys, then create its log (`store-log-name`). |
| **MTP skips a zero-byte file** copied to the watch: `CopyHere` returns and nothing arrives. A file holding one newline copies. | measured (VA5, 28 Nov 2026) | To turn a log on over USB, copy a one-newline file, not an empty one. |

## Sharing data between apps

| Fact | Source | What it means for us |
|---|---|---|
| `Application.Storage`, Properties and settings are sandboxed per app ID. | docs | A device app can't read the field's sessions or settings, and a goal set in one app never reaches the other. |
| Storage: 8 KB per key and per value, 128 KB in total. | docs | A week of reconstructed sessions fits easily; raw HR samples must be kept short. |
| **A value's size in Storage is not its size in memory.** An array of short strings loaded at about **1.65 bytes per character** (9.9 KB for 6,000 characters in 157 strings), and `Storage.setValue` needs its own contiguous buffer on top. A 4,500-character value rewritten whole in the 64 KB background died of `Out Of Memory` in `setValue`, in about a quarter of wakes. | measured (simulator, 29 Oct 2026; VA5 `CIQ_LOG.BAK`, `journal-memory`) | Keep anything the background rewrites small, or split it across keys and touch one: the journal is four 1,500-character pages. |
| Complications: "Connect IQ device apps and audio content providers can publish complication data, but only watch faces can subscribe." Up to four per publisher, string or numeric values. | docs | **No bridge from the field.** A data field can't publish, and a device app can't subscribe (D-026). |
| A background process can write Storage; the foreground gets `AppBase.onStorageChanged()`. | docs | A background task can prepare the summary the glance reads. |
| Phone settings: a save in Garmin Connect writes Properties on the watch and calls `onSettingsChanged()` if the app is running. The phone checks only a box's `min`, `max` and `errorMessage`; the app can't reject a value or change the page while it's open. Believed but **unconfirmed**: the phone reads the current values back from the watch each time the settings page opens, so a value the watch wrote with `Properties.setValue` shows there. | docs (settings); read-back unconfirmed, to check in the private store beta (`settings-switches`) | Ranges the rules depend on belong in the box (a switch plus a box, `settings-switches`). Until the read-back is confirmed, a value the watch writes (menu, migrate, snap) may not show on the phone. |
| Phone settings can tie a box to a switch: `enableIfTrue="@Properties.<boolean>"` on a `<group>`. Groups only, never a single setting, and it can't be inverted. Whether the phone greys the group out or hides it isn't seen yet | SDK 9.2.0 doc Properties_and_App_Settings and `resources.xsd`; the build's settings JSON has `enableWhenTrue` (2 Dec 2026, `max-hr-box`) | A box that only counts while a switch is on goes in its own group. A switch meaning "use something else" (the birth year's) would have to be turned round first. |
| No other on-device channel between apps (shared files or inter-app messages) appears in the docs. | docs (absence) | Phone relays are ruled out by D-021 and VISION principle 6. |
| A string setting can be `type="password"`, which can't be `readonly` (so the phone doesn't show it back); `maxLength` limits it. | docs (Properties and App Settings, read 28 Nov 2026) | The Personal API key can have a masked phone box in a store build (`api-watch-spike`). |
| Store-signed apps run Trusted, and "the content of their object store will be encrypted", unreadable by the developer tools. Sideloaded apps run at the Developer level. No documented way exists for a developer to read users' setting values. | docs (Security, read 28 Nov 2026); the last point by absence | A key in a sideloaded watch's settings file is readable by anyone with that watch on USB; in a store install it isn't, as far as the docs say. |
| `makeWebRequest`'s callback is typed for a Dictionary, a String or a content iterator, not an Array; the error codes include `-402` (serialized response too large) and `-403` (out of memory processing it). `:responseType` can force plain text. | SDK 9.2.0 `api.mir` | A top-level JSON array (the activity list) may need to come as text (`api-watch-spike` measures both). |
| The Personal API host (`personal.connectapi.garmin.com`) accepts only TLS 1.3, and the Connect IQ simulator's `makeWebRequest` fails against it with `-1001` before sending. | measured, 30 Nov 2026 (curl at TLS 1.2 and 1.3; SDK 9.2.0 simulator) | The Personal API can't be tested in the simulator; on a watch the phone makes the request, so it depends on the phone's TLS (`api-watch-spike`). |

## Background services

| Fact | Source | What it means for us |
|---|---|---|
| Device apps can register background services. The docs mention device apps, widgets and watch faces; we don't rely on them for data fields. | docs | Background work belongs to the device app. |
| `Background.registerForActivityCompletedEvent()` (API 3.0.10) wakes the service "whenever an activity is completed", calling `ServiceDelegate.onActivityCompleted({:sport, :subSport})`. Present on the VA5. | docs, device file | The app can react to every finished activity from any profile, with no field installed. Whether it fires on discard, and how quickly: spike. |
| Temporal events run at most every **5 minutes**. | docs | Periodic catch-up is possible; tight polling isn't. |
| Background services "are allowed to run at any time, including while the user is in an activity", are terminated if they don't exit within **30 s**, and can be killed to free memory. | docs | Work per wake must be small and resumable, with catch-up for a missed wake. |
| `Background.registerForStepsEvent()` wakes the service "each time a multiple of 1000 steps is reached", calling `ServiceDelegate.onSteps()` (API 2.3.0). Present on the VA5. There's also `registerForGoalEvent(goalType)` with `onGoalReached`, for the watch's own goals. | docs, device file | The step tiers (5,000, 10,000) are multiples of 1,000, so #043 alerts at the tier, not at the next hourly wake. Whether it fires on time on the VA5: #043's wear test (`STEPSWAKE` lines). |
| `Background.exit()` data is limited to about 8 KB. | docs | Pass results through Storage, not `exit()`. |
| The watchdog ("Code Executed Too Long") killed a probe after about **700** samples of one HR history source plus part of the second, in the background and in the foreground alike; the crash takes every unflushed line and Storage write with it. | measured (#027, 27 Sep 2026) | Walk at most ~500 samples per call, save state, and resume. |
| `System.println` from a **background** process never reached the log file on the VA5 (20–27 Sep 2026); only foreground and glance lines did. The log file keeps about **5 KB**, plus one `.BAK`. | measured (#027) | Background findings go through Storage and are printed later; pull often, or the log rotates away. |
| `onActivityCompleted` fired 4 s after a soccer activity was saved, with the right sport (7). | measured (#027, one activity) | A good sign for Q1; more activities to confirm. |

## Notifications

Checked on 2026-10-02 for ROADMAP #043, against the SDK 9.2.0 docs and its `Notifications` sample.

| Fact | Source | What it means for us |
|---|---|---|
| `Notifications.showNotification(title, subTitle, options)` is API 5.1.0, needs the `Notifications` permission, and lists the vívoactive 5 as supported. Options: `:body`, `:icon` (the app icon by default), `:data`, `:actions`, and `:dismissPrevious`, which **defaults to true**. | docs | One notification at a time per app: a new one replaces the last. |
| The SDK's own sample calls it from `ServiceDelegate.onTemporalEvent`, so the background may call it. Strings it loads from resources there need `scope="background"`. | docs (sample) | #043 builds its text in code and calls it after `Week.update()`. |
| With no `:actions`, a notification has the default launch and dismiss actions; launching calls `onStart` with `:launchedFromNotification`. | docs | A tap opens the app; a swipe dismisses it. |
| "The presentation will match the personality of the device, and is not guaranteed to display the same across different devices." | docs | We can't choose vibration or layout. |
| On the VA5 a notification shows the icon, the title and the `:body`; **`subTitle` is never shown anywhere**. The body keeps `\n` and wraps at about 20 characters. A custom 56×56 `:icon` (`scope="background"`, passed as a resource id) replaces the app icon. | measured (`recap-wording`, 7 Nov 2026) | Put the message in `:body`. Other models are untested. |
| Vibration and sound differ by device: none on an FR955, both on an Epix 2 Pro. In the simulator a background notification is shown and then dismissed at once. | forum | Only the watch can show whether it works and how it alerts. #043's on-watch check records the VA5. |

## Reading the past

| Fact | Source | What it means for us |
|---|---|---|
| `Activity.getActivityInfo()` is populated only while a recording is live. | docs | The field is still the only exact per-session capture (D-001). |
| `UserProfile.getUserActivityHistory()` (API 3.3.0) iterates recent activities, each with `startTime`, `duration`, `distance` and `type` (sport). **No heart rate.** | docs | We can see *that* an activity happened, and its window (D-025). Whether `duration` is elapsed or timer time: spike. |
| It returns "only a few of the last activities", and can return `null` when there are none. | forum | Read it promptly after each activity; handle `null`. How many it keeps: spike. |
| On the VA5 the iterator returns **oldest first** and holds far more than "a few": 25 were read without reaching the end, from May 2025. Each new activity drops the oldest entry off the front, so the newest ones are at the far end. | measured (#027, 20–27 Sep 2026) | Walk the whole history and keep the newest; reading the first N entries sees only year-old activities. |
| The history lists only the FIT files in `GARMIN\Activity` (recorded on the watch or copied there), not activities shown through TrueUp. Watches keep a limited number of activity files, "like 200", deleting the oldest to make room; 199 and 198 were counted on an FR745 and an FR965. The API docs give no count, age limit or order. | forum | The history is bounded by the watch's file cap, so 400 (`MAX_HISTORY_WALK`) is about twice what is known. The VA5's own count isn't measured; a history spanning 16 months that dropped its oldest entry with each new activity fits a cap of this size (estimate, not counted). From `history-walk-cap` the `HEALTH` line's last counter gives the exact length. |
| Reading the history is slow on some firmware: 1,853 ms for 180 entries on an FR970 (firmware 17.33), acknowledged by Garmin, no fix yet. | forum | A long walk costs real time in a background wake. Not raised past 400 without a measurement. |
| `SensorHistory.getHeartRateHistory()` (API 2.1.0, `SensorHistory` permission) returns HR samples "up to the last power cycle", most recent first. "There are no guarantees on the sample interval or that the requested range will be available." | docs | A possible source for a session's average HR afterwards. The VA5's interval and retention: spike. |
| HR history is sampled about every 2 minutes and covers about the last 4 hours. | forum (older devices) | If the VA5 matches this, a 30-minute session has about 15 samples. Accuracy is the spike's central question. |
| On the VA5 `SensorHistory` holds one HR sample every **60 s, during activities too**: 707 samples over 12 h that included an 81-minute soccer session, every gap 60 s but one. (An earlier guess of one a second, from the crashes, was wrong.) | measured (#027, 27 Sep 2026) | Offline, 60 s sampling puts the rebuilt average more than 1 bpm from the FIT file's in 4 of 11 sessions, and over 3 bpm in one: #027's GO bar is out of reach, and CONDITIONAL GO is borderline. |
| `ActivityMonitor.getHeartRateHistory()` (API 1.2.1) is a second HR history source (`heartRate`, `when`; 255 means invalid). | docs | The spike tests both sources. |
| `ActivityMonitor.getInfo().steps` is today's steps since midnight, with `stepGoal`. `ActivityMonitor.getHistory()` returns up to **7** previous days, most recent first, each with `steps`, `stepGoal` and `startOfDay`; "a seven day history is fairly typical" and varies with how long the device has been on. | docs | Step points need no capture and no storage: today plus six previous days covers a Saturday-to-Friday week. Whether history ever includes today: spike. |
| `ActivityMonitor` history also holds daily intensity minutes (about 30 days). | docs | Rejected as a scoring source (D-018). |
| `ActivityRecording.createSession()` lets a device app record its own activity. Present on the VA5. | device file | Rejected: workouts stay on Garmin's own activity profiles (D-030). |

## Sources

- SDK 9.2.0 offline docs: `Complications.html`, `Backgrounding.html`, `Glances.html`,
  `Persisting_Data.html`, `Quantifying_the_User.html`, `Toybox/Background.html`,
  `Toybox/System/ServiceDelegate.html`, `Toybox/SensorHistory.html`.
- [Toybox.Complications](https://developer.garmin.com/connect-iq/api-docs/Toybox/Complications.html)
- [Toybox.UserProfile](https://developer.garmin.com/connect-iq/api-docs/Toybox/UserProfile.html) ·
  [UserActivity](https://developer.garmin.com/connect-iq/api-docs/Toybox/UserProfile/UserActivity.html)
- [Toybox.ActivityMonitor](https://developer.garmin.com/connect-iq/api-docs/Toybox/ActivityMonitor.html) ·
  [History](https://developer.garmin.com/connect-iq/api-docs/Toybox/ActivityMonitor/History.html)
- [Toybox.SensorHistory](https://developer.garmin.com/connect-iq/api-docs/Toybox/SensorHistory.html)
- [Toybox.Background](https://developer.garmin.com/connect-iq/api-docs/Toybox/Background.html)
- SDK 9.2.0: `Core_Topics/Notifications.html`, `Toybox/Notifications.html`, `samples/Notifications`.
- Forum: [New notifications api](https://forums.garmin.com/developer/connect-iq/f/discussion/406092/new-notifications-api)
- Forum: [Super apps and widgets in CIQ 4.0](https://forums.garmin.com/developer/connect-iq/f/discussion/245387/super-apps-and-widgets-in-ciq-4-0),
  [complications questions (VA5 super app publishing)](https://forums.garmin.com/developer/connect-iq/f/discussion/349460/stupid-complications-questions),
  [SensorHistory](https://forums.garmin.com/developer/connect-iq/f/discussion/5887/sensorhistory),
  [getUserActivityHistory can return null](https://forums.garmin.com/developer/connect-iq/i/bug-reports/userprofile-getuseractivityhistory-can-return-null-contrary-to-documentation-and-sdk-type-information),
  [fetching user activities from all time](https://forums.garmin.com/developer/connect-iq/f/discussion/399961/fetching-user-activities-from-all-time),
  [getUserActivityHistory howto questions (file cap, TrueUp)](https://forums.garmin.com/developer/connect-iq/f/discussion/390727/userprofile-getuseractivityhistory-howto-questions),
  [getUserActivityHistory is too slow on FR970](https://forums.garmin.com/developer/connect-iq/i/bug-reports/getuseractivityhistory-is-too-slow-on-fr970-firmware-17-33-738991284)
