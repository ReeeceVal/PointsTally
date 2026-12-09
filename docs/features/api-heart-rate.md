# api-heart-rate — Exact heart rate from the Personal API in the store app

**Issue:** #230
**Roadmap:** `api-heart-rate` · **Area:** capture · **Branch:** `feat-api-heart-rate`

## In short

- Paste your Garmin key; workouts get their exact heart rate.

## Where it sits

- Needs first: nothing, the test build proved it works
- Affects: the store app, the heart-rate questions, the API test app
- Next: a real run measured on your watch, then a private beta

## Changes

- A masked box for your Garmin key in the phone settings.
- With a key, workouts take their exact heart rate from Garmin.
- No heart-rate questions while Garmin can still answer.
- The glance shows workouts waiting for the phone.
- Settings shows the key's state and when Garmin last answered.
- Without a key, everything works as it does now.
- The API test app is retired; uninstall it from your watch.

## Your call

1. When does it ask Garmin? **Decided (5 Dec):** normal checks, and on opening the app
2. Questions while waiting? **Decided (5 Dec):** hidden; back if Garmin can't answer, or after 48 h
3. Garmin's figure or your answer? **Decided (5 Dec):** Garmin's replaces yours
4. Expired key? **Decided (5 Dec):** glance and Settings say so, one alert, questions return
5. One app, with its costs? **Decided (5 Dec):** yes, one app, replacing the two-build plan
6. The API test app? **Decided (5 Dec):** folded in and retired
7. Where the key goes? **Decided (5 Dec):** phone settings; the watch shows its state
8. The run crash? **Decided (5 Dec):** text replies; a real run is the first test
9. How it's tested and released? **Decided (5 Dec):** a private store beta, in this change
10. Ask Garmin first? **Decided (5 Dec):** no
11. The vívoactive 4 widget? **Decided (5 Dec):** unchanged, keeps the questions
12. Workout alert while waiting? **Decided (5 Dec):** the range now, 'Points pending phone sync'
13. Hand answer change on an exact workout? **Decided (5 Dec):** not offered, it's exact
14. How soon after a workout? **Decided (7 Dec):** every 5–10 minutes in its first hour
15. How the watch asks? **Decided (8 Dec):** one read per background wake, unsure workouts only; the app reads the rest

## Not doing

- The help page for getting a key (its own item).
- Any timer, or typing the key on the watch.
- The key in the friends' kit, or on the vívoactive 4.

## Risks

- Sessions and scoring: a wrong match would mis-score; matched to 2 seconds.
- Memory: a run's reply crashed the test build; measured first.
- Existing installs: none without a key; every user sees the new permission.
- Store review or Garmin's terms may stop it; then we rethink.
- Key leaking: never logged or shown; encrypted on store installs.

## Done when

- A run on your watch gets its exact heart rate, no crash.
- In the beta, a pasted key works and an expired one says so.
- A week's tally matches the official one with no questions asked.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**First: the run reply (before anything else is built on it)**
- [ ] A run of 30+ minutes on the VA5, the key written by `tools/api_key.py` into the glance
  app's settings file: its reply read as text in the background, journalled with memory before
  and after, no `CIQ_LOG` crash, average equal to the FIT file's (`fit_session.py`) (watch).
  If it runs out of memory, the background stops fetching and only the app's open asks (Your
  call 8); record which in Verification.
- [ ] The spike's three loose ends explained in Verification before any API score is written:
  the missed retry after the 2 Dec crash (no `API_UNFINISHED`), the late 53 bpm rebuild of the
  29 Nov run, and the two max HRs (196 against 158 or 150) (log reading, watch).

**One app**
- [ ] `ApiFetch.mc` moves into `apps/glance/source/`, annotated `(:background, :glance_only)`
  so the widget compiles none of it; `apps/api/` and its app ID are deleted; the glance app's
  manifest gains `Communications`; the widget's manifest is unchanged (review, CI builds).
- [ ] The `api` project goes from `Sim.cmd`, `Deploy-Watch.cmd`, `compile_check.py`, CI and
  `changes.py`; `quality_report.py --app api` goes, and the glance app's log is read for the new
  lines instead (`test_ci.py`, `test_quality_report.py`).
- [ ] `docs/DECISIONS.md` D-044 supersedes D-041 (this branch).
- [ ] Without a key, no request is made, no line is journalled and the questions behave exactly
  as before: the existing Confirm tests pass unchanged (unit tests, CI).

**Fetching**
- [ ] Every reply read as text, searched for `beginTimestamp` and `averageHR`; the JSON mode and
  its Dictionary code are deleted (review, unit test `api_readsTextOnly`).
- [ ] Asks on the background's wakes (as the spike: phone connected, at most 6 replies and 15 s
  a wake) and once from `Lifecycle.opened` in the foreground, after `Confirm.reapply`, when a
  key is set, a row is due and the phone is connected (unit test with a fake request, watch).
- [ ] Due rows: every unfrozen row with no API average, as the spike's `due` (unit tests
  `api_asksAboutUnansweredUnfrozenRows`, `api_lastWeekCountsUntilItFreezes` kept).

**Scoring from Garmin's average**
- [ ] An API average is stored by the background in `KEY_API_SEEN` (`F_AVG`) and the row is
  scored at once over the window `[avg, avg]` through `Classifier.hrRangeIn`, with a new source
  `Store.HR_API` (appended to the enum), `FLAG_TENTATIVE` cleared, then `Week.update()` (unit
  test `api_averageScoresTheRow`).
- [ ] It wins over a hand answer: `Confirm.reapply`, `Rescore.run` and the rebuild's row write
  all apply an API average last, so no path writes a row that loses it (unit tests
  `api_beatsHandAnswer`, `api_survivesRebuild`, `api_survivesRescore`, `api_reappliedOnOpen`).
- [ ] An API row's rebuilt `S_AVG_X10` is kept, so the quality report still compares it.
- [ ] Each API score journals `APIHR,<now>,<start>,<avg>,<old_low>,<old_high>,<low>,<high>,<max_hr>`
  (unit test, `quality_report.py` reads it).
- [ ] An API row offers no question and no "Answer again" (unit test).

**Questions and waiting**
- [ ] With a working key, `Checks.questionWith` returns null for a row still waiting on Garmin;
  it returns the usual question once Garmin has replied without an average (not listed after its
  tries, or no heart rate), the key is expired, or 48 h have passed since the row's end (unit
  tests `api_questionsHiddenWhileWaiting`, `api_questionsBackAfter48h`, `api_questionsBackWhenNotListed`).
- [ ] The glance shows how many workouts wait for the phone (`1 waiting for phone`), from a
  count `Week.update` adds to the summary; none shown without a key (screens, CI).
- [ ] A waiting row's workout alert goes out at once with its range and no question:
  `+100 or +200
Points pending phone sync` (the nudge's `Check your workout` only once the
  questions are back); a firm row's alert is unchanged (unit test) (Your call 12).

**The key**
- [ ] The phone settings' masked `apiKey` box moves to the glance app (store beta).
- [ ] A 401 or 403 on the token marks the key expired (`KEY_API_STATE`, with a fingerprint of
  the key: length plus a checksum, never the key); a different key clears it, on the next wake
  or at once through `Lifecycle.settingsChanged` (mirrors the phone settings path, below) (unit test).
- [ ] Expired: the glance and Settings say `API key expired`, one notification per expired key
  through `Alerts.offer` (so its switch and foreground rules apply), journalled `NOTIFY,...,apikey`
  (unit test, store beta with a revoked key).
- [ ] Settings → a row showing `Not set`, `Working, updated 14:05` or `Key expired`, no entry
  (screens).
- [ ] The key is never journalled, printed or shown: only its length (review).

**Release**
- [ ] `tools/release.ps1 -Beta -Here` on this branch; the private beta is checked visible only
  to the developer's account; in it, the phone's key box saves and works, and a revoked key
  shows the expired message and alert (store beta).
- [ ] `tools/store/listing.md` mentions the optional key and the Communications permission;
  README says how to add a key (review).
- [ ] Memory: background peak with a key under 56 KB over 20 replies including two runs; glance
  memory line holds (watch `HEALTH`, CI screens).

### Approach

- **Fold, don't fork.** The spike's `apps/api/` compiled the glance source with its own
  `AppTraits`. Now the glance app carries it: `ApiFetch.mc` joins `apps/glance/source/` as
  `(:background, :glance_only)` (the widget already drops `Notify` this way). The glance app's
  `AppTraits.afterWake` calls `ApiFetch.start()`, which ends at once (`Background.exit`) with no
  key; the widget's keeps `Background.exit`. `HR_QUESTIONS` stays a constant (widget and glance
  `true`); the per-row hiding is the runtime check above.
- **Text only.** The spike's run crash came from a 4 KB reply parsed into a Dictionary. Request
  `HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN` always; `numberAfter` already reads both fields. Drop
  `read`'s Dictionary branch, `whole`, and the JSON-then-text retry, which saves code and memory.
- **Storage (Your call: own background key).** `KEY_API_SEEN` already holds `[start, tried, avg,
  tries]`, written only by the background in the spike. Keep it as the record of Garmin's
  answers; the foreground's open fetch writes it too, but the two can't overlap since the
  background never runs while the app is open (fetch in the foreground only after
  `Rebuild.wake`, as `Confirm.reapply` does). `KEY_ANSWERS` stays foreground-only and untouched:
  an API average is applied over the answer, never merged into it, so clearing the key later
  falls back to the hand answer.
- **One scoring function.** `Confirm.apiApplied(row, avg, maxHr, schema)` = `applied` with a
  window `[avg, avg]` and `HR_API`. Called from: the background right after a match, the
  rebuild's `writeRow` (look up `KEY_API_SEEN` for the start), `Confirm.reapply` (after the
  answer), and `Rescore.run` (after the answer). Mirrors how answers are applied, one level up.
- **Max HR.** `Checks.maxHrFor` (the row's own day). The spike's 196 was most likely the test
  app's own empty settings falling back to the profile year (its Properties were its own app
  ID's); confirm in the first watch run and record it.
- **Waiting.** A row waits when: a key is set and not expired, it has no `KEY_API_SEEN` average,
  its entry has fewer than `QUICK_TRIES` unanswered replies, and its end is under 48 h ago.
  `Week.update` counts waiting rows into the summary (appended field, old summaries read as 0).
- **The open fetch.** Foreground `makeWebRequest` reuses `ApiRequest`; its callbacks refresh open
  views (`Refresh.all`) instead of `Background.exit`. Guard with `phoneConnected`.
- **Known limit kept.** A session with more than 5 other-device activities above it isn't
  reached; the 48 h fallback gives its questions back, so nothing is lost.
- **Not asked of Garmin** (Your call 10). Their FAQ says the Personal API isn't meant for
  commercial apps serving many users. Each user pastes their own key and the request goes phone
  to Garmin with no server of ours, which is the strongest reading in our favour; no privacy
  policy is needed for data we never collect, but say so in the listing.
- Rejected: two builds (D-041, superseded: two listings and a second history); API averages
  inside `KEY_ANSWERS` (the glance would wait for an app open); a timer after a workout (user,
  2 Dec); the key typed on the watch (133 characters).

### Spike numbers and conditions (`api-watch-spike`, #196)

- Averages equal to the FIT file to the bpm: 3 of 3 (64, 128, 103); the PC check 40 of 40.
- Arrival: first ask with the phone connected, 12, 141 and 183 min after the end.
- Token: `POST .../personal-api-key/token`, `Authorization: ApiKey <key>`, 1,141–1,182 chars,
  kept 23 h of its 24; key 133 chars; the PC-written key loaded first time.
- Memory: background 43.7 → 49–51.7 KB a reply for walks and strength; peak 51.7 KB, 52.7 KB
  before the 2 Dec out-of-memory on a run's ~4.0 KB reply (80 fields, against 2.0–2.8 KB).
  5 replies of the 20 measured. One app with the option off: +5 KB (42.7 against 37.6 KB).
- `-104` (no phone) journalled every time with no crash; never seen: 401, 429.
- The simulator can't reach the host (TLS 1.3 only, `-1001`): every API test is on the watch.
- Keys expire after 30, 90, 180 days or a year; tokens 24 h, no refresh; no published rate limit.
- Conditions carried: text replies only; a run measured first; the three loose ends explained;
  a 401 and the phone key box tested in a private store beta.

### Existing paths this mirrors

- **Settling a session (hand answers).** `Confirm.answer`: checks the row is editable and has a
  max HR, writes `KEY_ANSWERS` first, then the row (`upsertSession`), `Week.update()`, journals
  `CONFIRM`, then `finish()` (journal flush and print). `reapply` heals on every open; `Rescore`
  re-scores with answers kept; `clear` restores the rebuilt row. The API path: editable rows
  only, max HR from `maxHrFor` (skip with none), seen-key first then row, `Week.update()`,
  `APIHR` journal, flush (printed by the foreground). Healed in `reapply`, kept in `Rescore`
  and the rebuild's write. No `clear`: an API row has no Answer again (Your call 13).
- **Phone settings change.** `Lifecycle.settingsChanged`: `snapSettings`, `StepAlert.storeSetting`,
  `storeMaxHr`, `Rescore.apply`, then reloads the view on show. A key change adds: clear the
  token and the expired state if the fingerprint differs, then the open fetch, then the same
  view reload. With the app closed, the next wake compares fingerprints (no event fires).
- **Opening the app.** `Lifecycle.opened`: migrate, snap, `Rescore.apply`, `Rebuild.wake`,
  `Confirm.reapply`, `storeMaxHr`, `printNew`. The open fetch goes after `reapply`, never throws.
- **Alerts.** `Alerts.offer` decides silent / off / skipped / sent and journals `NOTIFY`; the
  expired-key alert and the held workout alert go through it, one alert a wake, as all others.
- **The waiting count on the glance.** Mirrors the glance's other summary fields: written by
  `Week.update` in both processes, drawn by `TallyGlance` from the summary, no rule code there.
- **Watch Settings rows.** As `HealthView` and the Settings menu's read-only rows: refresh on
  `RefreshMenu` after a change.

### Rollback

Revert the PR: `ApiFetch` back out of the glance app, the `Communications` permission off.
A build without the code doesn't know `HR_API`; its `Rescore.run` scores every unfrozen row
again from the rebuilt average (and any hand answer) on the first open, so API rows fall back
to their range. Check that a row with an unknown source draws without a crash before release.
`KEY_API_*` keys are ignored by a build without the code. Users revoke their key in Garmin Connect if
needed. The API test app is gone either way; its history was its own.

### Verification

- 8 Dec, the probe build (`tools/apiprobe`, sideloaded, never shipped) on the VA5:
  - T1, the app: 30 list reads back to back, all 200, 39 s; a read 0.56–3.9 s (most under
    1 s), the token 3.5 s. No 429. Replies 2.0–4.1 KB, about that much memory held, none
    building up.
  - T3, by day (`startDate` = `endDate`): one read found each workout (5 Dec run 121, 8 Dec
    walk 123, 3 Dec 103); a day with nothing more at that offset is `[]`, 2 bytes.
  - T2, a background wake: 61,368 bytes in all, **49.8 KB used before any work** (the code),
    51.2 KB after the wake's rebuild. One read (2.7 KB, 5.5 s) left 6.1 KB free, so one read a
    wake is all that fits; the 7 Dec out-of-memory was the fifth read and the scoring.
  - On 7 Dec the background answered the 5 Dec run as 121, equal to the FIT file.
- 7 Dec, the first ask came about an hour after the workout: the wake as it ends skips a
  workout under 5 minutes old, and the next one was hourly. Your call 14: while a workout in its
  first hour waits (`ApiState.fastPending`), the background wakes every 5 minutes
  (`Rebuild.JOB_MINUTES`), asks again 10 minutes after "not listed" (`ApiFetch.FAST_RETRY_SEC`),
  and those tries don't count (`withEntry`'s `counts`). The `API` line's minutes since the end
  measure how long upload, sync and the ask take; the user wants that figure from the watch.
- 7 Dec, on the watch with the key: the app's ask on opening read the key (133 characters) and
  asked about 5 sessions, but Garmin's token request answered **504** with a 6.5 KB error page,
  and that counted as a try for all five. A server error now counts as no try
  (`ApiFetch.replied`, `api_serverErrorIsNotATry`), so it can't bring the questions back.
- 7 Dec, CI screens: the glance peaked at 53.0 KB (main 44.0), over its 48 KB budget, since the
  glance loads the background's code and the fetch code is about 9 KB. The user raised the
  budget to 56 KB (`tools/screens/compare.py`; the watch's limit is 64). Trimming the code is
  left for later.
- 5 Dec, the spike's three loose ends, from `TallyApi.TXT`/`.BAK` and `GBQA5923.TXT`:
  - **The missed retry after the 2 Dec crash.** The journal's sequence numbers run on with no
    gap (62, 63, 64), so no line was lost after the crash. The `HEALTH` line printed 17 minutes
    later already has the background peak 52,704 bytes, which only `ApiFetch.close()` saves,
    after `finish()` has removed `KEY_API_ASKING`. So the callback got through: `check()` wrote
    the run into `KEY_API_SEEN`, `finish()` cleared the mark, `close()` saved the peak, and the
    process ran out of memory in `Journal.flush()`, losing the run's `API` line and leaving
    `KEY_WAKING` (hence `KILLED` at the next open, and no `API_UNFINISHED`: the mark was gone).
    The run counted as asked (most likely with its average), so it was never due again. Fix:
    text replies (far less memory), and `close()` flushes the journal before anything else.
  - **The late 53 bpm rebuild.** The test app was installed after the run (29 Nov 07:21) and
    rebuilt it 28 h later (30 Nov 11:41): 36 samples inside the run's window, average 53.2, where
    the store beta, rebuilding minutes after the run, had 147.8 and Garmin 151. The read is by
    timestamp (`SensorSource.stream` skips by `lastAt`, no index to drift), so the samples
    themselves were different a day later. Cause not found in our code; most likely the watch
    keeps different values for older history. Only rows rebuilt long after the workout are
    exposed (a fresh install, a watch off for a day), and with a key Garmin's average replaces
    the rebuilt one. Worth an idea of its own (offered to the user).
  - **The two max HRs.** The test app had its own app ID, so its own empty settings: no birth
    date, so the Garmin profile's year, 220 − age = 196 throughout. The store beta's own value went
    150 (29 Nov) → 158 (30 Nov, 1 Dec) → 196 (1 Dec 20:30 on), on one version (b5), during the
    phone settings tests: the override box, then the profile. Separate settings per app, not a
    bug; one app removes the split. Confirmed by the user (5 Dec): the beta's override was changed
    during those tests.

