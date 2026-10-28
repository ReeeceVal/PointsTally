# 053 — Name IDs for roadmap items

**Status:** building (28 Oct 2026)
**Roadmap:** #053 · **Area:** tooling · **Branch:** `chore-name-ids`

## In short

- New roadmap items get a short name as their ID, not the next number.

## Where it sits

- Stage: built, waiting for your review
- Needs first: nothing
- Affects: every new roadmap item, spec and commit title
- Next: you review the PR, then merge

## Changes

- New items are named, like va4-widget, never numbered
- Two sessions can add ideas at once without clashing
- The two items both numbered 052 are told apart
- A repo check stops duplicate IDs and new numbers
- Old numbers keep working everywhere, unchanged
- The spec viewer opens a spec by name or number

## Your call

1. What does a new ID look like? **Decided (28 Oct):** two to four lowercase words, like install-cutoff
2. Do old items get renamed? **Decided (28 Oct):** no, 001 to 053 keep their numbers forever
3. How do commit titles name the item? **Decided (28 Oct):** the name in brackets, at the end
4. Which 052 gets a name? **Decided (28 Oct):** the install-week cutoff becomes install-cutoff
5. Can an ID change once given? **Decided (28 Oct):** never; the title can change freely
6. Do decision numbers change too? **Decided (28 Oct):** no, they're written one at a time

## Not doing

- Moving the roadmap to GitHub issues
- Renaming old specs, branches or commits
- Rewriting old references in code comments

## Risks

- A wrong item found from an old reference: low, numbers never change meaning
- Two sessions picking the same name: rare, and the repo check catches it
- Watch, scoring, memory and existing installs: none, this is tooling only

## Done when

- A new idea is added without looking up a number
- A duplicate ID fails the repo check
- The spec viewer opens a spec by its name
- The two 052 items read differently on the roadmap

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Why

Roadmap numbers come from "the highest number in my checkout, plus one". Agents add rows in
parallel sessions and ship each as its own docs PR, so nothing allocates numbers centrally, and
two rows became `052` on 24 and 28 Oct (the VA4 widget, #61/#62; the install-week cutoff, #59).
Separately, `#052` (roadmap) and `#56` (PR) share the `#` prefix, as in
`feat(glance): run on the Forerunner 165 and fenix 7X (#042) (#56)`, and GitHub may autolink
the roadmap one to the wrong PR.

This spec is numbered 053 because the tools it changes only find numbered specs today. It is
the last number issued.

### Acceptance criteria

**The convention**

- [x] ID rule: `[a-z][a-z0-9]*(-[a-z0-9]+){1,3}`, at most 24 characters, unique across the
      roadmap, never reused or changed. Numeric IDs `001`–`053` remain valid as legacy IDs; no
      new numeric ID may be added.
- [x] `docs/ROADMAP.md`: the `#` column becomes `ID`. Header text says how to choose a name and
      that numbers are legacy. The closing note ("Everything from 008 onward…") says specs are
      `docs/features/<id>.md` for named items.
- [x] The install-week cutoff row becomes `install-cutoff`, with "(was listed as 052 by mistake;
      its idea PR is #59)" so the old commit still resolves. The VA4 widget keeps `052`.
- [x] In prose, a named item is written in backticks (`` `install-cutoff` ``), never with `#`.
      Legacy items keep `#052`. Spec summaries still name things in words (the template rule).
- [x] Commit and PR titles tag a named item as ` [install-cutoff]` at the end; legacy items
      keep `(#052)`.

**Tools**

- [x] `tools/spec.py`: `load_specs` reads `NNN-*.md` and `<id>.md` (skipping `000-TEMPLATE.md`,
      `README.md`); `Spec.number` becomes `Spec.id` (the number for legacy files, the name
      otherwise); `pick_copy` matches either (`spec.py 048`, `spec.py 48`, `spec.py
      install-cutoff`); the title regex accepts `# <id> — Title`; the picker accepts a name; the
      page file is `<id>.html`; the summary warning also flags `` `<id>` `` and `[<id>]` (already
      caught as code) — no new rule needed beyond tests.
- [x] `tools/ci/repo_checks.py`, new check `roadmap_ids`: parses every ROADMAP table row;
      fails on a duplicate ID (the `—` placeholder for parked rows is exempt), on a numeric ID
      above 053, on a name breaking the ID rule, and on a `docs/features/*.md` (other than
      `000-TEMPLATE.md`, `README.md`) whose ID has no roadmap row. Message names the line.
- [x] `tools/approve_screens.ps1`: picks up `[<id>]` as well as `(#NNN)` from this branch's
      subjects and appends the same form.
- [x] `tools/ci/conventions.py`: unchanged behaviour, but a test proves a 72-character header
      ending ` [install-cutoff]` passes and one at 73 fails (the tag counts, as `(#038)` does).
- [x] Tests: `tools/test_spec.py` (named file found, opened by name, by number, legacy title),
      `tools/ci/test_ci.py` (the roadmap check: duplicate, new number, bad name, orphan spec,
      the current roadmap passes after the rename). `ruff check tools` passes.

**Docs**

- [x] `docs/features/000-TEMPLATE.md`: copy to `docs/features/<id>.md`; header
      `# <id> — <Feature name>`, `**Roadmap:** <id>`; the comment says how to choose an ID.
- [x] `CLAUDE.md` (Planning process, Standing instruction), `CONTRIBUTING.md` (subject rule,
      line 80), `COMMANDS.md` (Spec row) and the README's developers' half if it mentions
      numbers: `py tools/spec.py <id>`, `[<id>]` in titles, `docs/features/<id>.md`.
- [x] A short decision entry in `docs/DECISIONS.md`: names, not numbers, and why (the clash).

### Approach

- One PR, `chore: name roadmap items instead of numbering them (#053)` (no scope: none of
  `tools/ci/conventions.py`'s fits). Not the Ship-Docs path: it changes Python and PowerShell.
- `spec.py` file pattern: `re.fullmatch(r"(\d{3})-.+\.md|([a-z][a-z0-9-]*)\.md", name)`; the id
  is group 1 or 2. Sort the picker by status then id.
- The roadmap parser in `repo_checks.py`: rows are `| <id> | <status> | <area> | … |`; take the
  first cell of lines starting with `|` under a `## ` heading, skipping header and `---` rows.
  Keep it in `repo_checks.py` beside the other checks rather than a new module.
- Choosing a name: the item's noun, not its verb (`pace-line`, not `add-pace-line`); reuse the
  planned branch's slug where there is one, so `feat-pace-line` builds `pace-line`.
- **Rejected:** GitHub issues as IDs (agents add rows offline in parallel worktrees; issues
  would add a network call per idea and a second place to keep current; worth revisiting when
  the repo is public and strangers file bugs). Random IDs like `r-7k3f` (no clash, but
  meaningless in conversation). Numbers plus a duplicate check and a "next number" helper
  (two open PRs still pick the same number; CI only catches the second, which is the
  frustration this removes). Renaming old items (hundreds of `#0NN` references in code
  comments, docs and squash commits on `main`, which can't be rewritten).

### Rollback

- Revert the PR. Named rows added since stay readable; the check would then need their names
  turned back into numbers by hand.
- A clash slipping past the check (two PRs open at once with the same name): the second PR's
  CI fails after the first merges, once it is rebased; rename it then.

### Verification

- 28 Oct: the new `roadmap ids` repo check, run before the rename, failed on exactly the clash:
  `docs/ROADMAP.md:57: 052 is already used on line 26`. After renaming the cutoff to
  `install-cutoff`, `py tools/ci/repo_checks.py` passes all 12 checks.
- 28 Oct: `py tools/test_spec.py` (38 tests) and `py tools/ci/test_ci.py` (55 tests) pass,
  including the new ones: named spec files, the ID rule, opening by name in any case, the
  picker's wider ID column, the roadmap check's five failure kinds, the real roadmap passing,
  and a 72-character header ending `[install-cutoff]` passing where 73 fails. `ruff check
  tools` passes.
- 28 Oct: `Approve-Screens.cmd`'s tag logic tried on its own: `-Roadmap 45` and `045` give
  `(#045)`, `pace-line` gives `[pace-line]`, and the branch's subjects yield either tag.
  Not run end to end: no screens change to approve.
- 28 Oct: the decision entry is D-038.
