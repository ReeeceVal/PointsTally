<!--
The first spec in the new shape it describes: the part above "For the builder" is the user's,
in short plain bullets; the part below is the agent's.
-->

# 050 — Readable specs

**Status:** building (23 Oct 2026)
**Roadmap:** #050 · **Area:** tooling · **Branch:** `feat-readable-specs`

## In short

- Every spec starts with a short bullet summary, opened with one click.

## Where it sits

- Stage: built, waiting for your review
- Needs first: nothing
- Affects: every spec from now on
- Next: you try Spec, then merge

## Changes

- Specs open with a bullet summary like this one
- Technical detail moves below, folded away
- New Spec shortcut opens a spec in your browser
- In a worktree: opens that worktree's spec
- Elsewhere: pick from a list of open specs
- Agents open the page after every spec edit

## Your call

1. Which old specs to convert? **Decided (23 Oct):** field, friends' kit, pace line
2. Where does the page open? **Decided (23 Oct):** your normal browser
3. Enforce a plain summary? **Decided (23 Oct):** a warning on the page, no build check

## Not doing

- Editing in the page (you ask the agent)
- Rewriting finished specs
- Anything on the watch

## Risks

- A spec renders badly: low, the file is still the source
- Reading an old copy: the page shows which copy and when
- Watch and scoring: none

## Done when

- In a worktree, Spec opens its spec straight away
- In the main folder, Spec lists open specs to pick
- Spec 048 opens the pace line spec directly

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**Template**

- [ ] `docs/features/000-TEMPLATE.md` rewritten in this spec's shape: the seven summary sections
      (In short, Where it sits, Changes, Your call, Not doing, Risks, Done when), then
      `## For the builder` with Acceptance criteria, Approach, Rollback and Verification. Its
      comment states the rules:
      - Summary: bullets only, no paragraphs. A bullet is one line, about ten words at most. The
        whole summary fits on one screen (about 30 lines). No backticks, file paths, `D-NNN`,
        `#NNN` or "principle N"; name the thing instead ("the friends' kit").
      - In short: one bullet. Changes: what the user will see or do differently, not files.
      - Where it sits: stage (draft, agreed, building, shipped), what it needs first, what it
        affects or unblocks, and the next step and whose it is.
      - Your call: every assumption the user could disagree with, as `question? **Default:** x`.
        An answer replaces the default in place: `**Decided (23 Oct):** y`. Reasons and
        alternatives go under For the builder, not here.
      - Risks: one line each, with how likely or how it's contained. Say "none" for the watch and
        scoring when that's true, so the reader knows it was considered.
      - Status is one word plus a date. Progress goes in Verification.
      - Extra material (layouts, log findings, device tables) goes under For the builder, as a
        `###` section of its own.
      - Approach: aim for under 60 lines; name rejected alternatives. Verification: a dated log,
        one bullet per check, newest last.
- [ ] `docs/features/README.md` describes the two halves and points at `Spec.cmd`.

**The viewer: `tools/spec.py` and `Spec.cmd`** (stdlib only, like the other tools)

- [ ] Finds every checkout with `git worktree list --porcelain` and reads `docs/features/0*.md`
      in each (skipping `000-TEMPLATE.md`).
- [ ] No argument, in a checkout whose branch matches a spec's **Branch** field: opens that
      checkout's copy. Matching accepts `worktree-<slug>`, `<type>/<slug>` and `<type>-<slug>`.
- [ ] No argument and no match: a console picker of specs with status `draft`, `agreed` or
      `building`, one row per number (the most recently modified copy), showing number, title,
      status, open choices and where it lives. Enter a number to open; Enter alone quits.
      Works when `Spec.cmd` is double-clicked.
- [ ] `Spec.cmd NNN` opens that spec directly: the current checkout's copy if it has one, else the
      newest. `--no-open` writes the page and prints its path (tests, agents).
- [ ] The page is written to `<tempdir>/pointtally-specs/NNN.html` and opened with `webbrowser`.
      It loads nothing from the network. Light and dark follow the system.
- [ ] Layout: title and a stage track (draft, agreed, building, shipped, the current one
      highlighted); a "N choices for you" count (Your call items without **Decided**); In short;
      Changes; Your call as one row each (question, then the default or decision); Not doing,
      Risks and Done when side by side on a wide window, stacked on a narrow one; then For the
      builder in a closed `<details>`. The footer names the checkout, last modified time and file.
- [ ] Markdown subset rendered: headings, paragraphs, bullets (nested), numbered lists,
      checkboxes (read-only ticks), bold, italic, inline code, links, tables, fenced code,
      HTML comments dropped. Anything it doesn't recognise shows as plain text; it never fails on
      a spec. Relative links point at the same checkout's files.
- [ ] A spec in the old shape (no For the builder heading) renders whole, open, with a note that
      it predates the new template.
- [ ] A warning lists summary lines that break the rules: paragraphs, bullets over about 14
      words, backticks, `D-\d{3}`, `#\d{3}` or path-like tokens.
- [ ] `tools/test_spec.py`: renderer cases, branch matching, the picker's list from a fake
      worktree set, the old-shape fallback, choice counting and the warning. Added to CI
      (`ci.yml`) and `check_repo.ps1` beside the other Python tests. `ruff check tools` passes.

**Process and docs**

- [ ] CLAUDE.md (Planning process) and CONTRIBUTING.md: after writing or changing a spec, open it
      for the user with `py tools/spec.py NNN`; in a cloud session, say the spec is ready instead.
- [ ] COMMANDS.md gets a `Spec.cmd` row; README's developers' half gets one line on reviewing
      specs.
- [ ] The specs chosen in Your call 1 (033, 042, 048) are converted. Meaning unchanged; existing
      answers become **Decided** lines; nothing technical is lost, only moved below For the
      builder. **Found while building:** 033 and 042 are already being built in their own
      worktrees, which have edited those specs, so converting them here would conflict. 048 is
      converted here; 033 and 042 are left to their own branches (see Verification).

### Approach

- `tools/spec.py`: `find_checkouts()`, `load_specs()`, `match_branch()`, `render(spec)` and a
  `main()` with argparse. One small line-based Markdown renderer (block pass, then inline pass
  with `html.escape` first) rather than a dependency: CI installs only ruff, and the specs use a
  small, known subset.
- The summary/builder split is the first `## For the builder` heading. The choice count reads the
  numbered items under `## Your call`. Sections are found by heading name, so a missing one is
  just left out of the page.
- `Spec.cmd` follows the other wrappers: `py tools\spec.py %*`, then `pause` only on failure.
- Your call 2's alternative was the browser pane in Claude's desktop app: it only works while an
  agent opens it. Your call 3's alternative was a repo check failing the build on summary jargon.
- **Rejected:** a local server with editing in the page (the user reviews read-only and has the
  agent edit, 23 Oct); a Markdown library (no installs beyond ruff); publishing the spec as a
  claude.ai page (leaves the machine, and needs an agent each time); two files per spec (the
  user chose one, 23 Oct); VS Code's preview (the hunting this removes); prose summaries (the
  user wants bullets only, 23 Oct).

### Rollback

- Delete `tools/spec.py` and `Spec.cmd`. The template change is docs only.
- A renderer gap: the fallback is plain text per block, and the `.md` stays the source of truth.
- Copies drift between worktrees: the page names the checkout and time. The picker takes the
  copy in the worktree building the spec, then the main folder's, and only then the newest file
  (a new worktree's files are all newer than main's, so file times alone picked wrongly).

### Verification

- 23 Oct: `py tools/test_spec.py` passes (34 tests): parsing, worktree list, branch and folder
  matching, best copy, picker, Your call, warnings, the Markdown subset, both page shapes, and
  every spec in the repo rendering. `ruff check tools` passes.
- 23 Oct: `Spec.cmd --list` from this worktree listed the open specs, taking 033 from
  `feat-field-current-workout` and 042 from `feat-friends-kit` (branch `feat-friends-kit-installer`,
  matched by folder; status `in progress`, now read as building).
- 23 Oct: pages for 016 (old shape), 048 and 050 checked in the browser at phone and desktop
  width, dark theme. Fixed: tables squashed letter by letter at phone width; the Your call card
  stayed amber when everything was decided; a lone card in a third column.
- 23 Oct: the list showed shipped specs as in progress. 009, 025, 032 and 041 had stale Status
  lines and are now `shipped`, matching the roadmap.
- 23 Oct: 048 converted. 033 and 042 not converted (see the criterion above).
