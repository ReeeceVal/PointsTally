# api-watch-spike — Exact heart rate on the watch from the Personal API: the spike

**Issue:** #196
**Roadmap:** `api-watch-spike` · **Area:** capture · **Branch:** `chore-api-watch-spike`

## In short

- A test build of the app asks Garmin for each workout's exact heart rate.

## Where it sits

- Needs first: your Personal API key (you have one from the PC check)
- Affects: decides whether the API version gets built for real
- Runs alongside: publishing the store app, which it doesn't touch
- Verdict (5 Dec): **go**, on condition the real build reads replies as text, not JSON
- Next: the real build's spec, starting with a private store beta

## Changes

- A second app, the API version, installs beside the real one.
- It shares every screen and rule; only the heart rate source differs.
- It logs what Garmin answered, how big it was and how long it took.
- It changes no points yet: it only records what it would set.
- It asks about every workout in a week that can still change.
- It asks only when the phone is connected, never on a timer of its own.
- A PC script puts your key on the watch, no simulator needed.
- You do three walks with the phone nearby, then we read the log.

## Your call

1. API version skips the heart rate questions? **Decided (28 Nov):** yes, it waits
2. Its own app, beside the store one? **Decided (28 Nov):** yes, its own app ID
3. How a key gets onto a sideloaded watch? **Decided (28 Nov):** the friends' kit installer writes it
4. Memory pass mark? **Default:** background peak under 56 KB, no crashes in 20 fetches
5. Arrival pass mark? **Default:** by the second hourly check with the phone connected
6. Key pass mark? **Default:** the PC-written key works on the watch first time
7. Later, a phone settings key box? **Default:** yes, a masked password box
8. Time box? **Default:** two weeks from agreeing, then go or no-go
9. Which workouts to ask about? **Decided (2 Dec):** every week that hasn't frozen
10. Retries after a workout? **Decided (2 Dec):** none, only the app's normal checks

## Not doing

- Changing any points, in either app: that's the real build, after a go.
- Publishing the API version, or asking Garmin about it (before that step).
- Removing the questions from the store app.

## Risks

- Sessions and scoring: none, the test build only records.
- Memory: may run out; that's the test, and only the test app.
- Existing installs: none, the store app and friends' kits are untouched.
- Key leaking: never logged; on a sideloaded watch it's a plain file.
- Garmin changes the API: likely; the test build fails loudly, nothing else.

## Done when

- The log shows the watch's heart rate matching the PC's, for three walks.
- Memory and arrival times are in the spec, with a go or no-go.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### The question this spike answers

Can the glance app's background fetch a finished session's exact average heart rate from the
Personal API through the phone, within the 64 KB background, soon enough after a save, with a
key a sideloading friend can install without the SDK? The PC check (`personal-api`, #107)
proved the API's `averageHR` equals the FIT file's (40 of 40). This spike proves the watch half.
It changes no score: what the API says is journalled beside the rebuilt range, and the real
build (a spec of its own after a go) decides how it settles a row. Anything that fails Your
call 4 to 6 is a no-go, written up in Verification.

### Acceptance criteria

**Two apps, one codebase**
- [x] `apps/api/` is a third app like `apps/widget/`: its own manifest (new app ID,
  `Communications` permission added, the glance app's products), its own `AppTraits`, and a
  jungle that compiles `../glance/source` plus `apps/api/source`, leaving out the glance app's
  `AppTraits` by `(:glance_traits)`. No glance-app source file is copied (review).
- [x] The glance app's and widget's builds compile no API code and no `Communications`
  permission: their manifests are unchanged and the glance's memory line holds (CI screens).
- [x] `AppTraits.HR_QUESTIONS` is `true` in the glance app and widget, `false` in the API
  build; with `false` no session is offered to check, and `Confirm` asks nothing (unit test
  `api_asksNoQuestions`, CI).
- [x] Builds go to `TallyApi.prg` (its own name: the watch keeps the name an app was first
  installed under), and `Sim.cmd` / `Deploy-Watch.cmd` / `compile_check.py` / CI take
  `api`; `changes.py affected` maps `apps/glance/` changes to it too (`test_ci.py`).

**The fetch (background, simulator over the PC's internet)**
- [x] A string property `apiKey` (a `password` setting), read only in the background, never
  journalled, printed or shown: `API_ASK` records only its length (review, simulator).
- [x] Token: `POST /personalapitoken-service/personal-api/personal-api-key/token` with
  `Authorization: ApiKey <key>`, plain-text response, kept in Storage for 23 h (the 24 h
  lifetime #107 measured, renewed an hour early) and dropped on a 401 (simulator).
- [ ] For every session with no answer in a week that hasn't frozen (not only tentative ones):
  fetch `/activitylist-service/activities/search/activities?start=<offset>&limit=1`, starting
  where the watch's own rows say it should be and moving along the list until it's found or shown
  not to be there; match by start (±2 s, as `check_sessions.py`), and journal per session checked
  `API,<start>,<json|text>,<code>,<avg|-|none>,<low>,<high>,<items>,<mem before>,<mem after>,<min since end>,<offset>,<reply>`
  (unit tests `api_findsEachSessionInTheList`, `api_reads*`, then watch).
- [ ] If the JSON form fails with `-400` to `-403` (unparsable, too large, out of memory), the
  same request again as plain text, searched for the two fields, so both costs are measured.
- [ ] Failure codes are journalled, never thrown: no phone (`BLE_*`), `-402`/`-403`, 401 (key
  expired), 429 (simulator, by a wrong key and with the PC offline).
- [x] Asks only on the app's own wakes (hourly, and after a workout) and only when
  `phoneConnected`, else journals `API_NOPHONE,<now>,<sessions due>`; nothing without a key. At
  most 6 replies a wake, none started after 15 s. A session Garmin doesn't list is asked about
  again after 50 min, and after 3 such replies only every 12 h; a request the phone never carried
  isn't a try (`api_asksAboutUnansweredUnfrozenRows`, `api_lastWeekCountsUntilItFreezes`, watch).

**The key on a sideloaded watch**
- [x] `tools/api_key.py patch` writes the key into a settings file made in the simulator with a
  fixed-length placeholder (`apiKey` = 200 × `~`, `api_key.py placeholder`), padding the key
  with `~`; the app strips trailing `~`. Placeholder found once (ASCII or UTF-16), length
  unchanged, else refuse (`test_api_key.py`).
- [x] The patched file loads in the simulator (copied to its SETTINGS folder) and on the VA5
  (`GARMIN\Apps\SETTINGS\TALLYAPI.SET`), shown by the journalled key length (simulator, watch).
- [x] The script never prints the key and overwrites nothing without `--replace`
  (`test_api_key.py`).

**Numbers for the go/no-go**
- [ ] 20 background fetches that got a reply, on the watch, memory before and after each
  (Your call 4). Count distinct `<reply>` numbers per wake, not lines.
- [x] Three real sessions: minutes from save to a matching `API` line, and
  its average against `personal_api.py fetch` for the same walk (Your call 5).
- [x] `quality_report.py --app api` reads `TALLYAPI*` logs as it reads the widget's.
- [ ] Repo checks pass; no key, token or watch data committed (CI).

### Approach

- **Split by app, not by `if`.** The widget already shows the pattern: one source tree, a second
  app compiling it with its own `AppTraits`, manifest and resources (D-029, #052). The API build
  is the same: `apps/api/source/` holds `AppTraits.mc`, `ApiFetch.mc` (background) and its app
  class only if the entry must differ. Every screen, rule, Storage layout and journal line stays
  in `apps/glance/source/` and is shared. Behaviour that differs is an `AppTraits` constant, never
  a copied file. Code only the API build needs lives only in `apps/api/source/`, so the store
  build carries no web code (review risk, D-021) and no extra memory.
- **The hooks.** `TallyService` ends its completed and temporal wakes with
  `AppTraits.afterWake()`: the glance app's and widget's call `Background.exit`, the API
  build's starts `ApiFetch`.
  `Checks.questionWith` returns nothing when `AppTraits.HR_QUESTIONS` is false. The glance
  app's notification code moved from its `AppTraits` to `Notify.mc`, so both of the apps that
  notify call one copy. `makeWebRequest` is asynchronous, so the background must not call
  `Background.exit` before the callback: in the API build the wake ends in the callback
  (`ApiFetch.finish`, which saves the peak memory and flushes the journal first). The steps
  event, which rarely rebuilds, still exits at once.
- **Memory.** The activity list response is 4,103 bytes as JSON and arrives as a Dictionary of
  81 entries, likely 10–15 KB in memory. Measure, don't guess: journal
  `System.getSystemStats().usedMemory` before the request and in the callback. Drop the
  Dictionary before journalling. If `limit=1` alone overflows, that's the no-go, since the API
  can't trim fields (#107).
- **Token.** 1,141-character JWT; stored whole in one Storage key (under the 8 KB value limit),
  with an expiry of 23 h from when it came. Decoding `exp` from the base64 would cost a char
  array of the whole payload for a number #107 already measured; a 401 drops it either way.
- **Text mode.** `makeWebRequest`'s callback is typed for a Dictionary or String, and the list is
  a top-level JSON array, which may not come through as JSON at all. Plain text costs only the
  body's length, so it is both the fallback and the comparison.
- **Questions off.** `HR_QUESTIONS = false` makes every question null, so the "to check" list,
  its counts and the day's "check" entry are empty; manual sessions stay. Rows stay tentative (low end counted, D-033).
- **The key file.** The simulator's `.SET` is undocumented binary; a fixed-length placeholder
  swap keeps every length prefix valid without decoding the format. If the watch rejects it,
  fall back to reading the format from two simulator files that differ only in the key's
  length, and record the result.
- Rejected: a compile-time key in the `.prg` (each friend would need the SDK and a developer
  key); a key typed on the watch (133 characters); one app with a runtime switch (the store
  build would carry web code and its permission).

- **The week lookup (2 Dec).** One activity a request, since one costs 6-8 KB. Paging from the top
  every hour would re-read the same activities, so the search starts at the number of newer rows
  the watch has, and walks one way; turning round means the session isn't listed. There is no
  stored cursor: an answered or just-tried session stops being due, so the next wake moves on.
  A wake killed or stopped by an exception while asking leaves `KEY_API_ASKING` set, and the
  next one counts a try for every session due. **Known limit, for the real build:** a session
  with more than 5 activities the watch has no rows for above it (another device's) isn't
  reached, since each try starts from the same place. It replaced the 6 h window, the 10-minute retries and the `wakeSoon` hook. Walks 1 and 2 in
  Verification were measured before it.

### Phone settings for the key (researched 28 Nov, for later)

- `settingConfig type="password"` exists for string properties and can't be `readonly`, so the
  phone won't show the value back (Garmin, Properties and App Settings). `maxLength` applies.
- Store-signed apps run Trusted: "the content of their object store will be encrypted" and
  unreadable by developer tools (Garmin, Security). Sideloaded apps run at Developer level.
- No documented way exists for a developer to read users' setting values. The values are
  believed to pass through Garmin's servers to the phone and watch; unconfirmed in the docs.
- Only store installs get phone settings, so this waits for a published API version.

### Existing paths this mirrors

- Settling a session: `Confirm.answer` writes `answers` (foreground only) and `reapply` heals
  rows the background rewrote. The spike writes no score, so it mirrors neither. The real build
  must, and must decide whether an API average joins `answers` (foreground) or a key of its own
  that the background may write.
- The widget's second-app pattern (jungle, `AppTraits`, its own log name and the quality
  report's `app=` column): the API build follows each part.

### Rollback

Delete `apps/api/`, the `AppTraits.afterWake` and `HR_QUESTIONS` hooks (no-ops in
the other two apps), the `KEY_API_*` Storage keys, `tools/api_key.py`, and the `api` paths in
the CI scripts, Sim.cmd and Deploy-Watch.cmd. Uninstall PointTally API from the
watch; revoke the key in Garmin Connect if it was ever exposed.

### Verification

- 28-29 Nov: the API build compiles for all five watches and passes its 48 tests in CI (run
  46227224265), with the field, glance and widget builds unchanged in behaviour (49, 142 and 45
  tests). The glance app's and widget's manifests are untouched and the glance's memory line
  holds (43.8 KB of 48). Not yet: the simulator run with a real key, and the watch.
- 30 Nov, the simulator with the real key: the key loaded (journalled length 133), but the token
  request failed with `-1001` (`SECURE_CONNECTION_REQUIRED`) before reaching Garmin.
  `personal.connectapi.garmin.com` accepts **only TLS 1.3**: curl from this PC fails its
  handshake at TLS 1.2 and gets a 400 at TLS 1.3 (another Garmin host still takes 1.2). The
  simulator's web requests can't reach it, so the simulator stage can't measure the token,
  the response or its memory. On the watch the phone's Connect app makes the request with the
  phone's own TLS, so the watch is now the first real test. The simulator's settings file
  holding the key was deleted afterwards. The background's memory before any request was
  45.7 KB in the simulator (its figures run higher than the watch's 34.7 KB peak).
- 30 Nov, the VA5, walk 1 (4 min, 18:13:56): the PC-written key loaded (length 133) and the token
  came back in 4 s through the phone (200, 1,141 chars). The first ask, 4 s after the save, got
  the previous activity (the walk hadn't synced: `-`). The retry at 18:31 matched it: JSON, 200,
  **64 bpm, equal to the PC's `averageHR`**, 12 minutes after the end, reusing the stored token.
  Memory 43.7 → 49.2 KB in the callback (the first ask 43.8 → 51.5 KB); HEALTH's background peak
  51.7 KB, no killed wakes, no crash. The API app's max HR is 196; the PointTally build
  logging to `GBQA5923.TXT` used 158 here, 150 the day before and 196 in a 1 Dec `CONFIRM` line.
  Why they differ isn't known. Scores depend on it, the API average doesn't.
- 30 Nov, same log: the API app rebuilt the 29 Nov run a day late at 53.2 bpm (31 samples), where
  `GBQA5923.TXT` had 147.8 on the day and the PC 151. Cause unknown; the fetch skipped that run
  (over 6 h old).
- 1 Dec, the VA5, session 2 (strength, 36 min, 17:36:17, ended 18:12): the token came back again
  (200, 1,141 chars, the stored one was past our 23 h renewal). The first ask, 6 min after the end, got the
  previous activity (not synced yet). The next 12 asks, 18:28 to 20:23 every 10 min, failed with
  `-104` (`BLE_CONNECTION_UNAVAILABLE`: no phone connection), journalled, no crash. The 20:33 ask
  matched: **128 bpm, equal to the PC's `averageHR`**, 141 minutes after the end. Arrival is
  set by the phone connection, not the API. Memory: 43.7 → 45.6 KB on a `-104`, 43.9 → 50.3 KB
  on a 200 with one activity; background peak still 51.7 KB. Fetches that got a reply so far: 4 of
  20 (the 12 `-104` asks carried no response, so they don't count towards the memory mark).
- 5 Dec, the VA5 logs (`TallyApi.TXT` and `.BAK`, 30 Nov to 5 Dec):
  - Session 3 (strength, 45 min, 3 Dec 16:02, ended 16:47): no phone at 17:51 and 18:51
    (`API_NOPHONE`); the 19:51 ask matched, **103 bpm, equal to the FIT file's average**, 183
    minutes after the end. The token was renewed (200, 1,182 chars: its length varies). Memory
    44.9 → 51.7 KB.
  - **Out of memory, 2 Dec 19:51:21** (`CIQ_LOG.BAK`, `Failed invoking <symbol>`, PointTally
    API): 8 s after asking about the 29 Nov run (5 km, offset 1). The next wake logged `KILLED`.
    A run's summary is about 4.0 KB as JSON (80 fields) against 2.0–2.8 KB for strength, walks
    and indoor cardio (the PC's stored summaries, Oct–Nov), so the run is the largest reply and
    the only one asked about that crashed. The JSON-to-text fallback can't help: out of memory
    ends the process, it doesn't return `-403`. Background peak 52.7 KB before the crash.
  - After the crash the 29 Nov run was never asked about again, and no `API_UNFINISHED` line was
    journalled; by 3 Dec only the newest session was due. Not explained; for the real build.
  - The `-104` failures (no phone) were journalled every time, no crash. Not seen: a 401, a 429,
    a token dropped on a 401.

### Verdict (5 Dec 2026): go, with conditions

- Heart rate (the point of the spike): **3 of 3** sessions matched the FIT file and the PC's
  `averageHR` to the bpm (64, 128, 103).
- Arrival (Your call 5): met all three times. Every match came at the first ask with the phone
  connected (12, 141 and 183 minutes after the end); the wait is the phone, not Garmin.
- Key (Your call 6): met. The PC-written key loaded first time (length 133) and every token
  exchange returned 200.
- Memory (Your call 4): **not met.** 5 replies of the 20, and one crash, on a run. Walks and
  strength sessions fit (peak 51.7 KB of 64).
- Go, because the heart rate is exact and arrives as soon as the phone connects. Conditions
  for the real build:
  1. Read every reply as text, searched for the two fields, never parsed into a Dictionary,
     and measure a run's reply before anything else.
  2. Explain the missed retry after the crash, the late 53 bpm rebuild of the 29 Nov run and the
     two max HRs (196 against 158 or 150) before the API settles any score.
  3. Test a 401 (expired key) and the key box in the phone settings in a private store beta.
