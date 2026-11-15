# history-walk-cap — History walk cap

**Issue:** #181
**Roadmap:** `history-walk-cap` · **Area:** capture · **Branch:** `fix-history-walk-cap`

## In short

- A watch with over 400 past workouts can't score new ones; now it says so.

## Where it sits

- Needs first: nothing.
- Affects: the store upload, which waits on this.
- Next: the owner reads this with the change; one look at a watch's Health screen.

## Changes

- Settings, Health, Problems says "history too long" if it ever happens.
- The watch's log now records how many past workouts the watch lists.
- The PC report prints that count, or a warning when it's too long.
- Nothing else changes on the watch.

## Your call

1. Report only, rather than reading further back? **Default:** report only. Watches keep
   about 200 workouts, half the limit.
2. Keep the limit at 400? **Default:** yes, until a watch is measured near it.

## Not doing

- Reading more than 400 workouts in one go.
- Remembering where the reading stopped between updates: it can't skip ahead.

## Risks

- Sessions and scoring: unchanged; the same workouts are read as before.
- Memory: one more number kept; well under 1 KB.
- Existing installs: load as before; the new count starts at zero.

## Done when

- The tests pass for a long, a just-fitting and an empty history.
- A watch's Health screen still says Problems: None.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

- [x] The test history honours `MAX_HISTORY_WALK` exactly as the watch's walk does (unit test).
- [x] 401 entries, newest last: the newest isn't kept, `Health.H_HISTORY` reads 401, one
  `HISTCAP` problem line across two walks, Health's Problems reads "history too long"
  (`rebuild_historyPastTheCapIsReported`).
- [x] Exactly 400 entries, newest last: the newest is kept, `H_HISTORY` 400, no `HISTCAP`, Problems
  "None" (`rebuild_historyAtTheCapReachesTheNewest`).
- [x] Empty history: nothing kept, `H_HISTORY` back to 0, no `HISTCAP`
  (`rebuild_emptyHistoryIsNotAProblem`).
- [x] Old counter arrays still load and the HEALTH line still ends with the version
  (`health_oldCountersStillLoad`, `health_lineEndsWithTheVersion`).
- [x] `quality_report.py` reads the new column, prints the length or HISTORY CUT SHORT, and doesn't
  read an older line's version as a length (`test_quality_report.py`).
- [x] CI: glance and widget tests pass, screens unchanged, memory within 1 KB.
- [ ] On the VA5: the `HEALTH` line's last counter gives the real history length, and Problems
  says None.

### What is known (15 Nov 2026)

- **Measured** (#027, VA5): the iterator is oldest first; 25+ entries going back to May 2025 on
  20 Sep 2026; each new activity dropped the oldest. The VA5's exact length was never counted.
  Its longest background wake is about 2.2 s (`HEALTH` `bg_ms`, the author's pulls), with the
  walk run up to twice a wake (`wakeWith` calls `startNextJob` before and after the chunk).
- **Documented**: nothing. The API page gives no count, age limit or order.
- **Forum**: the history is the FIT files in `GARMIN\Activity` (not TrueUp); watches cap those at
  "like 200" (199 / 198 counted on an FR745 and FR965), oldest deleted first. An FR970 took
  1,853 ms to read 180 entries (firmware bug, acknowledged). Sources in `docs/PLATFORM.md`.
- **Assumed**: every listed watch caps files at about 200, so 400 is never reached. Not known for
  the fenix 7X, whose storage is far larger.
- **Cost**: a walk is one `next()` per entry plus a few compares (`wanted` short-circuits on age
  before the row search). The watchdog is the limit, so the cap isn't raised without a measurement.

### Approach

- `Rebuild.readHistory`: the test path walks at most `MAX_HISTORY_WALK` entries, like the real one.
  Both end in `noteWalk(walked, cutShort)`. On the watch, `cutShort` is whether `activity` is
  non-null after the loop: at the cap it already holds the next entry, so no extra `next()`.
- `noteWalk` sets `Health.H_HISTORY` (appended after `H_APP_PEAK`, so old arrays load with 0) to the
  entries seen: walked, plus one when cut short. Over the cap means cut short. It journals
  `HISTCAP,<now>,<walked>` (a problem line) only when the previous value wasn't over the cap, so a
  stuck watch logs once, not every wake; a shorter walk later clears it.
- `HealthText.items`: Problems adds "history too long" when `H_HISTORY` > the cap. The demo states
  never set it, so the screens don't change.
- `quality_report.py`: `history` appended to `HEALTH_FIELDS`, `HISTCAP` a timed kind, the health
  section prints the length or HISTORY CUT SHORT.
- Rejected: resuming the walk across wakes (the iterator can't skip, so every wake pays for every
  entry again); a time budget instead of a count (the watchdog counts work, not ms); raising the
  cap (no measurement says it's safe, and the forum's cap says it isn't needed).

### Existing paths this mirrors

- `H_WAITING` and `KILLED`: a counter appended to the Health array, a problem line in the journal,
  a line on the Health screen. `H_HISTORY` follows the same three steps. Nothing else is written.

### Rollback

- Revert the PR. The extra Health counter is ignored by older builds (they read
  counters by index and only print the extra one), and `HISTCAP` lines are harmless to older reports.

### Verification

- 15 Nov 2026: `py tools/test_quality_report.py` passes (61 tests). `Check-Repo.cmd` compiles every
  glance model, the screens builds and the widget.
- 15 Nov 2026: CI run 43758140530: field 49, glance 142, widget 45 passed; 14 screens, 0 changed;
  glance peak 43.4 KB of 48, app 92.7 KB, against 43.2 / 92.4 KB on a same-day branch without this
  change (run 43758062344). The background peak is only measured on the watch.
