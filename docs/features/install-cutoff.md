# install-cutoff — Start from the install week

**Issue:** #106
**Roadmap:** `install-cutoff` · **Area:** capture · **Branch:** `feat-install-cutoff`

## In short

- A new install only rebuilds workouts from that week's Saturday on.

## Where it sits

- Needs first: nothing
- Affects: the first days after installing, on every watch, the widget too
- Unblocks: the store listing, which lists this as needed first
- Next: a friend's fresh install from the kit shows it on a watch

## Changes

- A new user is never asked about last week's workouts
- Workouts from before the install week are left out
- This week's workouts before the install still count
- This week's steps all count, as now
- Existing installs see no change

## Your call

1. Workouts before the install week: ignore them? **Decided (24 Oct):** yes
2. This week's workouts too old for heart rate? **Decided (24 Oct):** asked about, as now
3. A workout ending just past Friday midnight? **Decided (3 Nov):** counts, by its end
4. Tell the user anything about the cutoff? **Decided (3 Nov):** no, nothing on screen

## Not doing

- Asking new users for their goal or birth date
- Scoring last week, even as a past week
- Changing how far back existing installs look

## Risks

- Sessions and scoring: only workouts before install week are dropped, by design
- Memory: none worth measuring; one comparison in the history walk
- Existing installs: none; their install date is weeks old
- A reinstall wipes the week anyway, as it does today

## Done when

- A fresh install mid-week lists this week's workouts only
- No questions about last week's workouts appear
- An old install keeps rebuilding the last eight days

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**Cutoff** (unit tests in `apps/glance/test/RebuildTest.mc`, run by the glance app's test build; the widget compiles the same `Rebuild.mc`)
- [x] With `installed` an hour ago, a history entry that started and ended the Friday before is not rebuilt, and isn't counted in `Health`'s waiting count (`unrebuilt`).
- [x] An entry from the install week's Saturday, before the install time, is rebuilt.
- [x] An entry that starts Friday 23:40 and ends Saturday 00:20 of the install week is rebuilt (Your call 3).
- [x] With `installed` 30 days ago (every existing test's setup), the cutoff is still 8 days ago: the existing rebuild tests pass unchanged.
- [x] With no `installed` key (before `migrate` has run), the cutoff is 8 days ago.
- [x] With `installed` in the future (a wrong clock at the first wake), the cutoff is 8 days ago.

**Nothing else moves**
- [x] `migrate` still reads `Store.KEEP_SEC` back, so a spike's rows carry over (`rebuild_migratesTheSpikesRows` passes).
- [x] No new Storage key; the screens tour is unchanged (CI's Screens check passes without approval).
- [x] The glance app's tests pass and the widget builds and passes its own (CI: field untouched).

**On the watch** (after merge, when a friend next installs from the kit)
- [ ] A fresh install's first open shows no questions about the previous week; the log's `UAH` lines start at or after the install week's Saturday.

### Approach

All in `apps/glance/source/Rebuild.mc`, which the widget compiles too.

- `readHistory(rows, maxAge, keep)` computes `cutoff = now - maxAge` today. `startNextJob` passes `MAX_AGE_SEC` (8 days). Add a function `installCutoff() as Number` returning the install week's Saturday 00:00 (local), or 0 when `Store.KEY_INSTALLED` is missing, in the future (a wrong clock at the first wake), or more than `MAX_AGE_SEC` old (it could cut nothing more). `wakeWith` works it out once per wake, after `migrate`, and passes it to both `startNextJob` calls as a new `notBefore` argument. A new `wanted()` holds the test both paths of `readHistory` share: an entry passes when `start >= now - maxAge` **and** `start + duration >= notBefore` (Your call 3: judged by its end, the same as the day a session counts on; `wanted` follows `Schema.sessionDayByEnd`, loaded only when there is a cutoff). An entry with an unknown duration (-1) is judged by its start.
- `migrate` passes 0 for `notBefore`: it runs before `installed` is written and must keep reading `Store.KEEP_SEC` back for the spike's rows.
- The install week's start, without a new key: the install day's local midnight (`installed` less its seconds into the day, from `Gregorian.info`), then `Week.weekStart` of that, snapped to the nearest local midnight. Working from the install day rather than stepping back from today means a DST change since the install can't move it, and the snap covers one inside the install week (otherwise a cutoff an hour late could push an install just after Saturday 00:00 into the week before). The `Schema` is `PointsConfig`'s current one, as in `Week.update`. Rejected: storing the install week's start as a key at install (a Storage layout change, and existing installs would lack it); stepping back from today's week start in 7-day steps (the first build: a DST change in between shifted it an hour).
- Existing installs: `installed` is their first v1 wake (spike migration or fresh install), weeks ago, so `notBefore` is older than 8 days and changes nothing. Rows are never deleted by this; only unrebuilt entries are skipped.
- `Week.updatePastWeek` already skips weeks that ended before the install, so last week never appears as a past week; no change there.
- Tests: `historyForTest` entries plus `Storage.setValue("installed", …)` set to a known weekday. Use `Week.weekStart` in the test to place entries, so the test doesn't depend on which weekday CI runs.
- Tooling: `tools/quality_report.py`'s capture check only counts activities that end after the log's first line, so pre-install activities aren't reported as `NOT REBUILT`. No change needed; confirm on the first friend's pull.

Memory: one extra comparison per history entry and a short loop at job start, in the background. Not worth a measurement beyond CI's existing ones.

### Rollback

Revert the PR. Nothing stored changes, so an installed watch running either version reads the same Storage. A session left out under this change would be rebuilt by the reverted build if it is still within 8 days.

### Verification

- (3 Nov) Spec drafted from the issue; the 24 Oct decisions (from the first friend's install, `042`) are Your call 1 and 2.
- (3 Nov) Built: `installCutoff()` and `wanted()` in `Rebuild.mc`; tests `rebuild_newInstallSkipsTheWeekBefore`, `rebuild_oldInstallKeepsEightDays`, `rebuild_installCutoffIsTheInstallWeeksSaturday`. In CI's image: glance 107 passed, widget 37 passed.
- (4 Nov) Review fixes: the cutoff is worked out from the install day (DST-safe), is 0 for an install time in the future, follows `sessionDayByEnd`, and is computed once per wake. The new tests no longer fail when run in Saturday's first hour.
