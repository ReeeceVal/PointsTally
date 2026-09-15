# 009 — Fallback commit at timer stop

**Status:** building
**Roadmap:** ROADMAP.md #009 · **Area:** capture
**Branch:** `feat-fallback-commit-at-stop`

## Goal

`onTimerReset` is the only point at which a session is written to storage. One Walk session
(2026-09-11 19:35) vanished with no crash, and the suspected cause is that reset never ran — the
watch appears able to zero the timer, or tear the field down, before the callback fires. A lost
session is invisible to the user: nothing on screen says a workout was dropped, so the tally is
quietly wrong. This writes the session at **stop** as well, and makes reset update that same
entry instead of adding a second one, so a missing reset costs nothing.

This serves VISION principle 3, *silent loss is the enemy*, and it gates 008 — a wear test whose
tally can silently drop a session cannot tell us whether our reading of the rules is right.

## Not in scope

- Changing D-013's rule that a **discarded** activity still counts. Discards remain
  indistinguishable from saves and still appear as orphan `SESSION` lines.
- Multisport legs (#011) — still one session, so still one entry.
- Any on-screen warning about a dropped session; that is #010's territory.
- Reconstructing the already-lost 2026-09-11 session.

## Acceptance criteria

- [x] A stop followed by a reset leaves **exactly one** stored entry and one week-total
      contribution for that session — unit test on `SessionLog`, then confirmed in the
      simulator by watching the weekly total across stop → reset.
- [x] Start → stop → resume → stop → reset also leaves exactly one entry, holding the values
      from the **last** stop — unit test plus a simulator run.
- [ ] A session that is stopped and never reset is still stored, with its points in the weekly
      total — simulator: stop, then close the app without reset, reopen and read the total.
- [ ] The log carries a `SESSION` line for the stop commit and for the reset commit, each
      tagged with which one it is, and the two are distinguishable by eye in
      `/GARMIN/APPS/LOGS/POINTTALLY.TXT`.
- [x] `py tools\check_sessions.py` reports one row, not an `ORPHAN`, for an activity that
      produced both a stop and a reset line — covered by `py tools\test_check_sessions.py`.
- [ ] A real activity on the Vivoactive 5 (start, pause, resume, save) produces one `SESSION`
      matching the FIT session message via `py tools\fit_session.py`, and `Check-Watch.cmd`
      reports it OK.
- [x] `./Check-Repo.cmd -MonkeyC` passes.

## Approach

**Upsert keyed by start epoch.** `SessionLog` grows an `upsert(...)` alongside `append(...)`:
it scans the stored entries for one whose `F_START` equals this session's start and replaces it
in place, otherwise appends. The start epoch comes from `Activity.Info.startTime`, is cached once
and does not move for the life of the session, so it is a stable key — and it is already the key
`check_sessions.py` matches FIT files on. Nothing about scoring changes; `commitSession` still
goes through `Classifier.classify`, satisfying D-015.

`PointTallyField.onTimerStop` calls `commitSession()` after its existing `snapshot()`, and
`onTimerReset` keeps doing so. Both route through `upsert`, so the reset commit overwrites the
stop commit rather than duplicating it, and a second stop after a resume overwrites again with
the longer session. Cached state is still cleared only at reset.

**The log gets a status column.** `CSV_HEADER` and the `SESSION` line gain a trailing `commit`
field (`stop` | `reset`), so a provisional line can be told from the final one, and a lone `stop`
line with no `reset` becomes the visible signature of the bug this fixes. `check_sessions.py`
collapses `SESSION` lines sharing a start epoch, keeping the last, and `test_check_sessions.py`
gets a case for it. The parser must tolerate old log lines without the column — pulled logs in
`watch_data/` predate this change.

Guard the stop commit with the same `_timerMs > 0` test reset uses, so a stop arriving before any
timer data (callbacks are not in step with `compute()`, D-014) writes nothing.

**Rejected:** committing at stop and *deleting* on resume — same effect, more storage writes, and
it reopens a window with no stored session. **Rejected:** telling a stop from a pause so the commit
only happens on a real stop — D-013 established that the platform does not distinguish them, which
is the whole reason the commit moved to reset. **Rejected:** leaving the log alone and printing
only at reset — the log *is* the M1 deliverable, so a session that reaches storage but never the
log is still lost to validation.

## Open questions

- Does `onTimerReset` fire before or after the app's teardown when the watch drops the field?
  Unknowable without reproducing the original loss. Assumption if unanswered: it may not fire at
  all, which is exactly what this change tolerates.
- Whether storage writes at stop are frequent enough to matter on a long interval workout with
  many stops. Assumption: no — stops are user actions, not per-second work. Revisit only if the
  field misses `compute()` ticks around a stop.

## Risks and rollback

- **Double counting** is the failure mode to watch: if the upsert key ever fails to match, one
  session becomes two entries and the week total inflates. Mitigated by the start epoch being
  cached once, and by tests covering stop → reset and stop → resume → stop → reset.
- If the start epoch is unknown at stop, `currentSession()` synthesises one from `now − elapsed`,
  which differs between calls and would defeat the key. The implementation should key on the
  cached `_startEpoch` and skip the stop commit when it is null, rather than write an entry the
  reset cannot match.
- `MAX_ENTRIES` eviction between a stop and its reset would turn the reset into an append. With a
  60-entry cap and a single session in flight, this cannot happen in practice.
- Stored-data compatibility: the entry layout is unchanged, so existing installs keep their
  history. Only the log format changes, which affects the PC tools alone.
- Rollback is a revert; nothing is persisted that a reverted build would misread.

## Verification

Built as specified, with one deliberate addition: the stop commit does **not** call
`refreshTotal()`. Folding the session into `_weekTotal` and `_todayBest` mid-activity would drop
the live preview's gain to zero on the stop screen — the displayed total is identical either way,
so the quieter behaviour wins. Reset still refreshes. Recorded as D-022.

Storage layout is unchanged: the `commit` stage is logged but not stored, so existing installs
keep their history and `F_*` indices still mean what they meant.

**Unit tests** — `Sim.cmd test`, 22 passed:

- `sessionLog_resetCommitReplacesStopCommit` — the reset commit lands on the stop's entry and
  leaves an unrelated earlier session alone.
- `sessionLog_repeatedStopsKeepOneEntry` — stop → stop → reset is one entry with the last values.
- `sessionLog_upsertOnlyMatchesTheSameStart` — a nearby but different start epoch never matches.

**PC tools** — `py tools/test_check_sessions.py`, 19 passed. New cases: a pre-change line with no
`commit` column parses; stop and reset lines collapse to the reset; repeated stops keep the last;
two real sessions are never merged; a session saved only by the stop fallback reports `OK` with an
advisory rather than a `MISMATCH`. The `MISSING` diagnosis for "timer events but no reset" now
points at the stop fallback instead of asking for one to be written.

**Still to do, on the watch:** the two unticked criteria need a real activity — a stop with no
reset, and a normal save checked with `Check-Watch.cmd`.
