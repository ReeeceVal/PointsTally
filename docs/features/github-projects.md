# github-projects — The roadmap as GitHub issues on a Project board

**Status:** draft
**Roadmap:** `github-projects` · **Area:** tooling · **Branch:** `chore-github-projects`

## In short

- Roadmap items become GitHub issues on a free Project board.
- Each issue carries its pre-spec: research, decisions, open questions.

## Where it sits

- Stage: draft, waiting for you to agree
- Needs first: you give the GitHub login access to Projects
- Affects: how every item is raised, tracked and closed
- Next: you agree it; the agent builds it

## Changes

- A board by status, plus a filterable table; drag to reprioritise.
- Status lives only on the board, not in four places.
- An idea is one quick issue, not a pull request.
- You can raise one yourself on github.com or the phone.
- The issue holds what's known: findings, decisions, open questions.
- The spec starts from the issue; specs and changes link back.
- Specs, decisions and the vision stay as files in the repo.
- The roadmap file is frozen as history, then never edited.

## Your call

1. Bring over finished items? **Default:** no, they stay in the frozen file
2. Close an item when its last change merges? **Default:** no, you still say when
3. Keep short names as the item's ID? **Default:** yes, in the issue title
4. Brand names in issues? **Default:** checked by the issue script and a GitHub check
5. Track area as? **Default:** a board field, not labels
6. Trim the other long docs too? **Default:** no, its own item later
7. Where pre-spec notes live? **Default:** the issue, kept current; comments for detail
8. Where the roadmap's own rules go? **Default:** the contributing guide and agent notes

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
- [ ] The user has run `gh auth refresh -s project`; `gh auth status` lists the `project` scope (PC).
- [ ] A user-owned Project (v2) named `PointTally roadmap`, linked to `ReeeceVal/PointsTally`, with
  fields Status (single select: idea, planned, next, now, done, parked) and Area (single select:
  capture, ui, rules, tooling, ci/cd, platform, docs), and three views: Board (by Status), Table,
  and Ideas (Status = idea) (checked on github.com).
- [ ] The built-in workflows: item added → Status unchanged; item closed → Status = done. The
  "pull request merged" workflow stays off (Your call 2) (github.com).

**Migration**
- [ ] `py tools/roadmap.py migrate --dry-run` lists one issue per non-done, non-parked roadmap row
  with its title, ID, status and area; without `--dry-run` it creates them and adds them to the
  board, and a second run creates nothing (idempotent by `[id]` in the title) (unit test on the
  parser, then PC).
- [ ] Each issue's title is `<title> [<id>]` (legacy items `[052]`), its body in the layout under
  **The issue body**: the row's first one or two sentences as Summary, its "Decided <date>:"
  clauses as Decided, its "Open:" clauses as Open questions, its "Left:" as Left, the rest as
  Known so far, and the spec under Links. The parse is checked by hand on the dry run's output
  before anything is created (PC).
- [ ] Parked rows become closed issues with Status = parked, so the rejected approaches stay
  findable; the `—` rows get names (`own-recording`, `rejected-sources`) (PC).
- [ ] `docs/ROADMAP.md` becomes `docs/ROADMAP-HISTORY.md`: a header saying it is frozen and where
  the board is, then the tables as they stood. The repo checks refuse edits to it after this PR
  (unit test).

**Day to day**
- [ ] `py tools/roadmap.py idea "<title>" <id> <area> "<summary>"` runs the brand-word and ID
  checks, then opens the issue on the board as `idea`. It refuses a duplicate or malformed ID,
  checking open and closed issues (unit test with `gh` faked).
- [ ] `py tools/roadmap.py status <id> <status> [--left "<text>"]` moves the card and updates the
  `Left:` line; `done` also closes the issue (unit test, faked `gh`).
- [ ] A GitHub Action on issues `opened`/`edited` runs `repo_checks.brand_problems` on the title
  and body and, on a hit, comments (without quoting the word) and adds a `needs-fix` label (CI,
  with a test issue that is then deleted).

**Pre-spec notes**
- [ ] Every item issue's body follows the layout under **The issue body** below; `roadmap.py idea`
  writes it, with `--decided`, `--known` and `--open` options for bullets known at raise time
  (unit test).
- [ ] `py tools/roadmap.py note <id> "<text>" [--source <url>]` adds a dated comment (research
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
- [ ] CONTRIBUTING.md gains a **Roadmap** section: the board's link, the bar for an item (worth
  its own worktree, branch and PR), the ID rule (D-038), what each status and area means, and
  the issue body layout (review).
- [ ] CLAUDE.md's planning process names the board in the roadmap's place, keeps its standing
  instruction (now: offer to raise an idea issue, with what is already known as pre-spec notes),
  and points to CONTRIBUTING.md for the rest instead of repeating it (review).
- [ ] The Status and Area field options on the board are exactly the lists CONTRIBUTING.md gives;
  `roadmap.py` reads them from the board, never from a second copy in code (unit test).

**Specs and checks**
- [ ] The template's header gains `**Issue:** #<n>`; its Status line stays (draft, agreed,
  building, shipped) but "Where it sits" drops the stage, which the board now holds (review).
- [ ] `check_roadmap_ids` is replaced: a spec named for a new ID must carry an `Issue:` line;
  numbers stay forbidden for new IDs; the spec viewer's ID rule is unchanged (unit test).
- [ ] `version.store_released` no longer reads the roadmap: a `STORE_RELEASED = False` constant in
  `tools/version.py`, flipped by #021's own PR (unit test).
- [ ] CLAUDE.md (planning process, standing instruction, git workflow steps 7 and 8),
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
**Summary:** one or two lines: what it is and why it matters.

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

- **Summary** replaces the roadmap row. Keep it to two lines; the board's table shows the title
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
