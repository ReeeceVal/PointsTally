# personal-api — Exact heart rate from the Personal API: the PC check

**Status:** agreed 29 Oct
**Issue:** #107
**Roadmap:** `personal-api` · **Area:** capture · **Branch:** `chore-personal-api`

## In short

- A PC script asks Garmin's Personal API about your recent workouts.
- It decides whether the watch should ever fetch exact heart rates.

## Where it sits

- Stage: agreed 29 Oct, ready to build
- Needs first: you make a Personal API key in Garmin Connect
- Affects: the quality report gains an exact heart-rate column
- Next: you make the key; the agent builds the script

## Changes

- You save the key once in a file on your PC, outside the repo.
- Check-Watch also asks the API about the pulled workouts.
- The quality report shows the API's heart rate beside the FIT file's.
- A new command times how long a fresh workout takes to appear.
- Nothing changes on the watch.

## Your call

1. Pass mark? **Decided (29 Oct):** API matches FIT to the bpm, 10 of 10 sessions
2. Arrival pass mark? **Decided (29 Oct):** within 15 minutes of saving, 3 of 3 times
3. Where the key lives? **Decided (29 Oct):** a file in your home folder, beside the developer key
4. Keep the API column after the verdict? **Decided (29 Oct):** yes, even if the watch idea dies
5. Time box? **Decided (29 Oct):** two weeks from agreeing, then the verdict

## Not doing

- Any watch code; the watch test gets its own spec later.
- Pushing anything to the watch or to Garmin.
- Sharing keys or using anyone's account but yours.

## Risks

- Sessions and scoring: none, the watch and its tally are untouched.
- Memory: none on the watch; the script records response sizes for later.
- Existing installs: none.
- Key leaking: kept outside the repo, never logged; the repo checks catch it.
- Garmin changes the API: likely over time; the script fails loudly, nothing else breaks.

## Done when

- The quality report shows API and FIT heart rates side by side.
- A fresh walk's arrival time is measured three times.
- The spec ends with a go or no-go verdict.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### The question this spike answers

Can Garmin's Personal API (free, read-only, opened Oct 2026) give the glance app a session's
exact average heart rate soon enough to settle a tentative session (D-033) without #029's
questions? This spec covers the PC half only. It must produce the numbers the watch half needs,
so that half can be judged on paper first. Pass marks are Your call 1, 2 and 5. Anything that
fails a mark is a no-go, written up in Verification, and the roadmap row moves to `parked`.

### Acceptance criteria

**Access**
- [ ] `py tools/personal_api.py token` exchanges the key for a token and prints its lifetime
  (from the JWT `exp`) and scopes, never the token or key (PC).
- [ ] The key is read from `~/.garmin/personal_api_key` (or `GARMIN_PERSONAL_API_KEY`); a
  missing key prints how to make one and exits 2 (unit test).
- [ ] Tokens are cached under `watch_data/personal_api/` (gitignored) and reused while more
  than an hour is left (unit test).

**Heart rate**
- [ ] `py tools/personal_api.py fetch` lists activities for the pulled FIT files' date range
  and stores each summary's JSON under `watch_data/personal_api/activities/` (PC).
- [ ] `quality_report.py` matches each ledger row to an API activity by start time (±2 s, as
  `check_sessions.py` does) and fills a new `api_avg` column, appended to `LEDGER_FIELDS` so old
  ledgers load; empty when no match (unit test with a stored JSON fixture, no network).
- [ ] The report prints `api_avg − fit_avg` per session and a count of exact matches (unit test).
- [ ] Check-Watch runs `fetch` after the pull when a key exists, and skips it silently when
  none does, so friends' kits and existing users are unaffected (PC).

**Numbers for the watch half**
- [ ] `py tools/personal_api.py watch` polls every 60 s after a save and prints the minutes
  until the newest activity appears, appending each run to `watch_data/personal_api/arrival.csv`
  (PC, three real walks).
- [ ] For the smallest query that returns one activity with its average HR, record: the
  endpoint, the response size in bytes, and whether the server can trim fields (PC).
- [ ] Record the key's length and character set, the token exchange call, the token lifetime,
  and how far back the activity list goes (PC).
- [ ] Repo checks pass; no key, token or watch data is committed (CI).

### Approach

- New `tools/personal_api.py`, stdlib only like the other tools (`urllib`, `json`), with
  `token`, `fetch` and `watch` subcommands. Garmin's own client
  (`garmin/connect-personal-api-python`) is the reference for paths and the token exchange,
  not a dependency: the tools stay stdlib only. Endpoints used:
  `/activitylist-service/activities/search/activities` (with `startDate`/`endDate`/`limit`)
  and `/activity-service/activity/{id}`. Read the Swagger reference first; field names are
  undocumented and can change, so match the HR field by name in one place and fail loudly if
  it's missing.
- `quality_report.py`: load the stored JSON (no network in the report, so its tests stay
  offline), match by start epoch, add `api_avg`. The report never calls the API itself.
- `tools/pull_watch.ps1` / `Check-Watch.cmd`: call `fetch` after the pull, only if the key
  file exists.
- Never print or log the key or token. Add the key file name pattern to the repo checks'
  forbidden list if `repo_checks.py` doesn't already cover it.
- Rejected: building on the watch first (memory and key entry can't be judged without these
  numbers); a separate spike app (the #027 spike's app ID and log name stuck to the product);
  the official Python client as a dependency (the tools are stdlib only).
- Sources (Oct 2026): DC Rainmaker on the developer program revamp, the5krunner on the
  Personal key, Garmin's Python client README. History depth is disputed between sources.
  The terms reportedly limit a personal key to tools you run yourself, which this is.

### Rollback

Delete `tools/personal_api.py`, the `fetch` call in the pull, and the `api_avg` column (the
ledger loads without it). Revoke the key in Garmin Connect.

### Verification
