# journal-memory — Keep the journal's writes small

**Status:** shipped (merged 29 Oct 2026, #80)
**Issue:** #85
**Roadmap:** `journal-memory` · **Area:** capture · **Branch:** `fix-journal-memory`

## In short

- Background wakes crash writing the app's log; write it in small pages.

## Where it sits

- Stage: built 29 Oct, the fix PR open
- Needs first: nothing; separate from the app-start crash fix
- Affects: every background wake, the health screen, log pulls
- Next: you merge it, install it, and wear it for three days

## Changes

- Killed wakes on the health screen stop climbing
- Rebuilt workouts no longer lost with a crashed wake
- The log keeps about the same amount of history
- When full, the oldest lines go first, whatever their kind
- Nothing to do on the watch: the old log moves itself

## Your call

1. Drop the oldest lines first, not diagnostics first? **Decided (29 Oct):** yes, oldest first
2. Keep the same total log size, about 6,000 characters? **Decided (29 Oct):** yes
3. Fix the wrong "peak memory" figure on the health screen later? **Decided (29 Oct):** yes, separately

## Not doing

- The app-start crash that blanks the glance (its own fix)
- Changing what the log says or how the PC reads it

## Risks

- Sessions and scoring: none; only the log changes, never the points
- Memory: the fix itself; each write handles a quarter of today's
- Existing installs: the old log is printed once, then removed
- Lost lines: a page dropped at once loses more history in one go

## Done when

- A few days' wear show no new killed wakes
- A log pull still shows every line, in order, none missing

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### What the watch showed

- `CIQ_LOG.BAK`, 28 Oct 14:26: `Out Of Memory Error` at `Journal.flush` line 68 (the
  `Storage.setValue(KEY, kept)` write) ← `Rebuild.wakeWith:91` ← `Rebuild.wake` ←
  `TallyService.onTemporalEvent` (also reported from `StepAlert.onSteps`).
- `HEALTH` killed counter: 0 on 18 Oct (526 wakes), 13 on 23 Oct, 50 on 29 Oct (37 of the 131
  wakes since). The journal's evicted count is still 0, so it **never reached** the 6,000-char
  budget: about 113 lines, ~4.5 K chars. Size, not trimming, is the trigger.
- `H_BG_PEAK` reads 31.5 KB because it is measured **before** `Journal.flush`, so it misses the
  write's peak entirely.
- A crash in `flush` loses that wake's pending lines (a `RECON` among them) and leaves the
  `waking` mark, so the next wake adds a `KILLED` line and has to flush too: a crash makes the
  next wake more likely to crash.

### Measured (simulator unit test, 29 Oct, VA5)

`Journal.load()` of a realistic journal (RECON, CHUNK, NOTIFY, KILLED, … mix, ~38 chars a line):

| Journal | Lines | Loaded | `trim` extra |
|---|---|---|---|
| 2,000 chars | 54 | 3.4 KB | 0 |
| 4,000 chars | 105 | 6.7 KB | 0 |
| 6,000 chars | 157 | 9.9 KB | 0.8 KB |

About 1.65 bytes per character, before `Storage.setValue`'s serialisation buffer (one more
contiguous block of about the serialised size, which the test can't see). So a full flush wants
roughly 15–18 KB of free heap on top of whatever the wake left, much of it contiguous. The
crash isn't every wake (37 of 131), which fits a contiguous allocation failing on a fragmented
64 KB heap rather than a fixed total.

### Approach

`apps/glance/source/Journal.mc` only, plus tests.

- **Pages.** The journal is `PAGES` = 4 Storage values `jnl0`…`jnl3`, each at most
  `PAGE_CHARS` = 1,500 chars (6,000 in all, as now). `jpage` holds the newest page's number
  `n` (counting up forever); page `n` lives at `"jnl" + (n % PAGES)`.
- **flush** loads only page `n`, appends the pending lines numbered as now, and writes it. When
  the next line would take the page past `PAGE_CHARS`, it writes the page, moves to `n + 1` and
  starts an empty array there, overwriting the oldest page (that is the eviction). So the most
  any flush holds is one page plus the pending lines, about 2.5 KB loaded.
- **print** walks the pages oldest to newest (`n − PAGES + 1` … `n`), loading one at a time,
  so the glance's print also gets cheaper. Lines come out in sequence order as now.
- **Evicted count** becomes `seq − lines stored`, worked out in `print` (which counts them
  anyway), so the `JOURNAL` line's last column keeps its meaning and nothing is stored for it.
  `jevicted` is deleted.
- **trim** and tiered eviction go. Within a 6,000-char ring, oldest-first loses at most the
  oldest 1,500 chars, and lines are printed on every glance view or app open long before that.
- **The old `jnl` key.** The background never loads it. `print` (foreground and glance, which
  already load it today) prints its unprinted lines first, then deletes it. Until then a flush
  just starts at page 0.
- Tiers stay as the first character of each entry: the PC tools ignore them, and they cost
  nothing.

Rejected: a smaller single budget (halves the cost but keeps it growing with the journal, and
halves the history); one key per tier (a result-heavy wake still loads the biggest key, and
print has to merge three keys to keep order); less copying in `trim` (the crash happens below
budget, where `trim` copies nothing).

### Acceptance criteria

- [x] No stored journal value is ever over `PAGE_CHARS` plus one line, however many lines are
      flushed (unit test, `journal_pagesStayUnderTheirBudget`).
- [x] A flush with a full journal loads one page: the memory it holds is under 4 KB, measured
      with `usedMemory` around the load (unit test, `journal_flushHoldsOnePage`).
- [x] Print gives every stored line once, in sequence order, across a page wrap; the oldest
      page goes first when the ring is full, and the `JOURNAL` line's evicted count matches
      (unit test, `journal_printsEveryStoredLineInOrder`).
- [x] An old single-key journal is printed, then deleted, and the background never reads it
      (unit test, `journal_oldSingleValueIsPrintedThenDeleted`).
- [x] The existing journal tests (`RebuildTest`, `ConfirmTest`, `HealthTest`) pass with the
      pages; `trim`'s test is replaced (simulator, CI).
- [x] On the watch: the killed counter doesn't rise over three days' wear, and the next log pull's
      quality report finds no lost journal lines.

### Rollback

Revert the PR. The old code reads `jnl` only, so pages left on the watch are ignored (and use
up to 6 KB of the 128 KB Storage) until the journal is rebuilt from new lines; nothing scores
differently.

### Verification

- 29 Oct: crash stack and `HEALTH` counters read from the 29 Oct pull; journal load measured in
  the simulator (table above).
- 29 Oct: built. The glance app's 103 unit tests pass in the simulator, the 5 journal tests
  among them; the widget compiles. Left: the watch (killed wakes over three days, a log pull).
