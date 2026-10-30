# github-projects — The roadmap as GitHub issues on a Project board

**Status:** shipped (merged 30 Oct, #115)
**Issue:** #88
**Roadmap:** `github-projects` · **Area:** tooling · **Branch:** `chore-github-projects`

## In short

- Roadmap items become GitHub issues on a free Project board.
- Each issue carries its pre-spec: research, decisions, open questions.

## Where it sits

- Stage: shipped 30 Oct; the board and its items are live
- Needs first: nothing; the GitHub login has Projects access
- Affects: how every item is raised, tracked and closed
- Next: you set up the board's views and auto-add on github.com

## Changes

- Status lives only on a board you drag to reprioritise.
- An idea is one quick issue, not a pull request.
- You can raise one yourself on github.com or the phone.
- The issue holds what's known: findings, decisions, open questions.
- The spec starts from the issue; specs and changes link back.
- Specs and decisions stay as files; the roadmap file is frozen.

## Your call

1. Bring over finished items? **Decided (29 Oct):** no, they stay in the frozen file
2. Close an item when its last change merges? **Decided (29 Oct):** no, you still say when
3. Keep short names as the item's ID? **Decided (29 Oct):** yes, in the issue title
4. Brand names in issues? **Decided (29 Oct):** checked by the issue script and a GitHub check
5. Track area as? **Decided (29 Oct):** a board field, not labels
6. Trim the other long docs too? **Decided (29 Oct):** no, its own item later
7. Where pre-spec notes live? **Decided (29 Oct):** the issue, kept current; comments for detail
8. Where the roadmap's own rules go? **Decided (29 Oct):** the contributing guide and agent notes
9. Archive instead of parked? **Decided (30 Oct):** no; archive only tidies old done cards
10. Labels, milestones, sub-issues? **Decided (30 Oct):** none for roadmap items

## Not doing

- Moving specs or decisions out of the repo.
- Notion, or any paid GitHub feature.

## Risks

- Sessions and scoring: none, nothing on the watch changes.
- Memory: none.
- Existing installs: none.
- Brand names slip into an issue: the GitHub check flags it within a minute.
- Cloud sessions may lack board access: they open issues, you move cards.
- The repo goes public: issues go with it, so nothing personal in them.

## Done when

- The board shows every open item in the right column.
- Raising an idea takes one command, no pull request.
- An idea you raise on the phone lands on the board.
- An idea's research and decisions are readable from its card.
- A building pull request shows up on its item's issue.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**Setup**
- [x] The user has run `gh auth refresh -s project`; `gh auth status` lists the `project` scope (PC).
- [x] A user-owned Project (v2) named `PointTally roadmap` (number 2), linked to
  `ReeeceVal/PointsTally`, with fields Status (single select: idea, planned, next, now, done,
  parked) and Area (single select: capture, ui, rules, tooling, ci/cd, platform, docs) (gh).
- [ ] Three views, made by the user on github.com because the API can't create views: Board
  (by Status, filtered `-status:done,parked`), Table (Title, Status, Area, Updated; sorted by
  Status, then Updated newest first), and Ideas (the Table filtered `status:idea`) (github.com).
- [x] `roadmap.py tidy` leaves archived cards alone: a closed issue missing from the board's item
  list is skipped, never re-added and marked done (unit test).
- [ ] The built-in workflows, set by the user on github.com (no API either): **Auto-add to
  project** on, for `is:issue` from this repo; **Item added**, **Item closed** and **Pull request
  merged** off. Item closed would mark a parked item done, and Item added would race the script
  setting a status; `roadmap.py status` and `tidy` set them instead (Your call 2) (github.com).

**Migration**
- [x] `py tools/roadmap.py migrate --dry-run` lists one issue per non-done, non-parked roadmap row
  with its title, ID, status and area; without `--dry-run` it creates them and adds them to the
  board, and a second run creates nothing (idempotent by `[id]` in the title) (unit test on the
  parser, then PC).
- [x] Each issue's title is `<title> [<id>]` (legacy items `[052]`), its body in the layout under
  **The issue body**: the row's first one or two sentences as Summary, its "Decided <date>:"
  clauses as Decided, its "Open:" clauses as Open questions, its "Left:" as Left, the rest as
  Known so far, and the spec under Links. The parse is checked by hand on the dry run's output
  before anything is created (PC).
- [x] Parked rows become closed issues with Status = parked, so the rejected approaches stay
  findable; the `—` rows get names (`own-recording`, `rejected-sources`) (PC).
- [x] `docs/ROADMAP.md` becomes `docs/ROADMAP-HISTORY.md`: a header saying it is frozen and where
  the board is, then the tables as they stood. The repo checks refuse edits to it after this PR
  (unit test).

**Day to day**
- [x] `py tools/roadmap.py idea "<title>" <id> <area> "<summary>"` runs the brand-word and ID
  checks, then opens the issue on the board as `idea`. It refuses a duplicate or malformed ID,
  checking open and closed issues (unit test with `gh` faked).
- [x] `py tools/roadmap.py status <id> <status> [--left "<text>"]` moves the card and updates the
  `Left:` line; `done` also closes the issue (unit test, faked `gh`).
- [ ] A GitHub Action on issues `opened`/`edited` runs `roadmap.py check-issue` (the repo checks' brand rule) on the title
  and body and, on a hit, comments (without quoting the word) and adds a `needs-fix` label (CI,
  with a test issue that is then deleted).

**Pre-spec notes**
- [x] Every item issue's body follows the layout under **The issue body** below; `roadmap.py idea`
  writes it, with `--decided`, `--known` and `--open` options for bullets known at raise time
  (unit test).
- [x] `py tools/roadmap.py note <id> "<text>" [--source <url>]` adds a dated comment (research
  findings), and `--decided "<text>"` / `--known "<text>"` / `--open "<text>"` append a dated
  bullet to that section of the body in place; `--settle <n> "<answer>"` moves open question n
  to Decided. The body is fetched, edited and written back, never rebuilt from scratch, so the
  user's own edits survive (unit test, faked `gh`).
- [ ] `.github/ISSUE_TEMPLATE/item.yml`, an issue form with the same sections (summary required;
  area a dropdown), so the user can raise an idea on github.com or the GitHub phone app; the
  auto-add workflow puts it on the board as `idea`. A blank-issue link stays for anything else
  (github.com, phone).
- [ ] When a spec is written, the agent carries the issue's Decided bullets into Your call as
  `**Decided (<date>):**`, its Known bullets and research comments into For the builder, and
  then cuts the body to Summary, Left and Links, with the spec linked first. The spec is the
  source from then on (review, first spec written after this ships).

**Where the roadmap's rules go**
- [x] CONTRIBUTING.md gains a **Roadmap** section: the board's link, the bar for an item (worth
  its own worktree, branch and PR), the ID rule (D-038), what each status and area means, and
  the issue body layout (review).
- [x] CLAUDE.md's planning process names the board in the roadmap's place, keeps its standing
  instruction (now: offer to raise an idea issue, with what is already known as pre-spec notes),
  and points to CONTRIBUTING.md for the rest instead of repeating it (review).
- [x] The Status and Area field options on the board are exactly the lists CONTRIBUTING.md gives;
  `roadmap.py` reads them from the board, never from a second copy in code (unit test).

**Specs and checks**
- [x] The template's header gains `**Issue:** #<n>`; its Status line stays (draft, agreed,
  building, shipped) but "Where it sits" drops the stage, which the board now holds (review).
- [x] `check_roadmap_ids` is replaced: a spec named for a new ID must carry an `Issue:` line;
  numbers stay forbidden for new IDs; the spec viewer's ID rule is unchanged (unit test).
- [x] `version.store_released` no longer reads the roadmap: a `STORE_RELEASED = False` constant in
  `tools/version.py`, flipped by #021's own PR (unit test).
- [x] CLAUDE.md (planning process, standing instruction, git workflow steps 7 and 8),
  CONTRIBUTING.md, `docs/features/000-TEMPLATE.md`, `Ship-Docs` usage and the README's developers'
  half say the board, not the roadmap file (review).
- [ ] Repo checks pass (CI).

### Approach

- **Why GitHub Projects, not Notion:** free on a private repo, beside the PRs, scriptable with the
  `gh` the agents already use, and linked PRs appear on issues without any sync. Notion would need
  its own connector in every session and a sync for the repo checks. Rejected: a two-way sync
  between markdown and either tool (two masters, conflicts).
- **IDs.** The short name stays the item's ID (D-038) and lives in the title as `[id]`, the same
  form as commit titles, so `gh issue list --search "[install-cutoff] in:title"` finds it. Issue
  numbers share the space with PRs and are only links, never IDs. Record this as a new decision
  superseding the "ROADMAP.md is the only file that changes" line of the planning process.
- **`tools/roadmap.py`**, stdlib only, shells out to `gh` (`gh issue create`, `gh project item-add`,
  `gh project item-edit` with field and option IDs looked up once per run via
  `gh project field-list --format json`). The project number lives in one constant. All `gh` calls
  go through one function so tests fake it.
- **Ship-Docs** still ships specs and decisions; it simply has no roadmap rows to ship any more.
- **Cloud sessions:** the GitHub API token there may lack the `project` scope. The script then
  opens the issue, says the card wasn't placed, and exits 0; the auto-add workflow places it on
  the board as a fallback.
- **The code comments citing `ROADMAP #045`** stay valid: the history file keeps those rows.
- **Order:** one PR for the script, checks, version flag, template and docs; the migration runs
  after it merges (it writes to GitHub, not the repo), followed by a Ship-Docs PR for the frozen
  file. Ask before running the migration for real.

### The issue body

The body is the item's current state, edited in place, and reads on its own without the
comments. Comments are the dated research log underneath, append-only.

```markdown
### Summary

One or two lines: what it is and why it matters.

### Known so far
- (29 Oct) Finding, with its source. Each bullet a fact, not a thought.

### Decided
- (28 Oct) A separate app, sharing the glance app's source.

### Open questions
1. Who wears it for testing?

### Left
- (once building) What's still to do or check.

### Links
- Spec: docs/features/<id>.md · Decisions: D-0NN · Related: [other-id]
```

- **Summary** replaces the roadmap row. It's a heading, not a bold label, because that's what
  the issue form writes. Keep it to two lines; the board's table shows the title
  only, and the body opens in the side panel.
- **Known so far** is the pre-spec: research results, measurements, platform facts. Anything
  over a screen goes in a comment, summarised here in one bullet that links to it.
- **Decided** is item-specific choices with their date. A choice that binds more than this item
  (a rule semantic, a platform constraint, a rejected approach) still becomes a D-entry in
  `DECISIONS.md`, and the bullet here just names it.
- **Open questions** become Your call items in the spec, with a default proposed.
- Rejected: a pre-spec file per item in the repo (`docs/notes/<id>.md`), which is the markdown
  bookkeeping this item removes and needs a PR per note; Project custom text fields for these
  sections, which are single-line and don't render markdown; GitHub Discussions, which sit apart
  from the board and from PR links.

### Rollback

Revert the PR and rename `ROADMAP-HISTORY.md` back; the issues and board can stay or be closed.
Nothing on the watch or in the kit depends on this.

### Verification

- 29 Oct: Project 2 created and linked; Status options replaced with the six statuses through
  the GraphQL `updateProjectV2Field` mutation (the CLI can't edit options); Area added.
- 29 Oct: `py tools/test_roadmap.py`, 23 tests with `gh` faked, pass; `test_ci.py`,
  `test_version.py`, `test_spec.py` and ruff pass.
- 29 Oct: the migration dry run was read through, then run: 30 issues (#85–#114), 26 open and 4
  parked and closed as not planned. That includes `wake-peak-memory`, whose row was only on
  PR #82, folded in so it isn't lost. `roadmap.py tidy --dry-run` then found nothing to change,
  so the board's Status and Area read back as set. `needs-fix` label created.
- Still to check after merge: the Issue check workflow and the issue form, which GitHub runs
  only from the default branch.
- 30 Oct: confirmed through the GraphQL API that `Part of #88` in #115 shows only as a
  cross-reference on #88 (`willCloseTarget: false`), not in Linked pull requests; documented in
  CONTRIBUTING.md rather than worked around. `tidy` skips archived cards (unit test).
- 30 Oct: merged in #115 and closed on the board as done. Left on the issue: the board's views
  and workflows (github.com), the form and Issue check on a first real issue, and making the
  board public with the repo.
