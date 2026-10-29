# github-projects — The roadmap as GitHub issues on a Project board

**Status:** draft
**Roadmap:** `github-projects` · **Area:** tooling · **Branch:** `chore-github-projects`

## In short

- Roadmap items become GitHub issues on a free Project board.

## Where it sits

- Stage: draft, waiting for you to agree
- Needs first: you give the GitHub login access to Projects
- Affects: how every item is raised, tracked and closed
- Next: you agree it; the agent builds it

## Changes

- One issue per open item, with a short summary and what's left.
- A board grouped by status; drag cards to reprioritise.
- A table view, filterable by area and status.
- Status lives only on the board, not in four places.
- An idea is one quick issue, not a pull request.
- Specs, decisions and the vision stay as files in the repo.
- Each spec links its issue; pull requests link it too.
- The roadmap file is frozen as history, then never edited.

## Your call

1. Bring over finished items? **Default:** no, they stay in the frozen file
2. Close an item when its last change merges? **Default:** no, you still say when
3. Keep short names as the item's ID? **Default:** yes, in the issue title
4. Brand names in issues? **Default:** checked by the issue script and a GitHub check
5. Track area as? **Default:** a board field, not labels
6. Trim the other long docs too? **Default:** no, its own item later

## Not doing

- Moving specs or decisions out of the repo.
- Notion, or any paid GitHub feature.
- Rewriting old specs' status lines.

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
- [ ] Each issue's title is `<title> [<id>]` (legacy items `[052]`), its body the row's first one
  or two sentences, a `Left:` checklist where the row had one, and a link to the spec if any (PC).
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

### Rollback

Revert the PR and rename `ROADMAP-HISTORY.md` back; the issues and board can stay or be closed.
Nothing on the watch or in the kit depends on this.

### Verification
