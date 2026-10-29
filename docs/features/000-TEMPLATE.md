<!--
Copy to docs/features/<id>.md, where <id> is the item's name on the roadmap board: two to four
lowercase words joined by hyphens, never changed once given (install-cutoff). Items 001-053 keep
their numbers. Write it just before implementation, then open it for the user:
py tools/spec.py <id> (Spec.cmd). Spec 050 is a worked example.

Two halves, for two readers.

THE SUMMARY (everything above "For the builder") is the user's. They agree the spec from it
and never need to read further.
- Bullets only, no paragraphs. One line per bullet, about ten words at most.
- The whole summary fits on one screen: about 30 lines.
- Plain words. No backticks, file paths, D-NNN, #NNN or "principle N": name the thing
  ("the friends' kit", "the glance"). The viewer warns when a line breaks these rules.
- In short: one bullet.
- Where it sits: what it needs first, what it affects or unblocks, the next step and whose
  it is. Its stage is the Status line and the board's card, so it isn't repeated here.
- Changes: what the user will see or do differently. Not files.
- Your call: every assumption the user could disagree with, numbered, as
  "Question? **Default:** answer". When answered, replace it in place:
  "Question? **Decided (23 Oct):** answer". Reasons and alternatives go in Approach.
- Risks: one line each, with how likely or how it's contained. Always cover lost or mis-scored
  sessions, memory, and existing installs; say "none" when that's true.
- Done when: what the user can try to see it works.

FOR THE BUILDER is the agent's: everything an implementer needs.
- Acceptance criteria: observable and checkable, each saying where it is checked (unit test,
  simulator, on the watch, CI). Group with bold labels when there are many.
- Approach: files, the shape of the change, and the decisions an implementer would otherwise
  make blind. Name rejected alternatives and why. Aim for under 60 lines.
- Extra material (layouts, log findings, device tables) gets its own ### section here.
- Rollback: how to undo it, and the technical side of the risks above.
- Verification: a dated log, one bullet per check, newest last. The PR description quotes it.

Start from the item's issue (py tools/roadmap.py show <id>): its Decided bullets become
"Decided" Your call items, its Known so far and research comments go under For the builder,
and its open questions become Your call items with a default. Then cut the issue to Summary,
Left and Links, with this spec linked.

Status is one word plus a date: draft, agreed, building or shipped. Progress goes in
Verification, not on the Status line. Delete a section only when it has nothing to say.
Each PR that builds this ticks the criteria it meets and keeps Status, Where it sits and the
board's card in step. After the last merge, ask the user whether it's done before marking it
shipped (CLAUDE.md, Git workflow, step 8).
-->

# <id> — <Feature name>

**Status:** draft
**Issue:** #<n>
**Roadmap:** `<id>` · **Area:** capture | ui | rules | tooling | ci/cd | platform | docs · **Branch:** `<type>-<slug>`

## In short

- …

## Where it sits

- Needs first: …
- Affects: …
- Next: …

## Changes

- …

## Your call

1. …? **Default:** …

## Not doing

- …

## Risks

- Sessions and scoring: …
- Memory: …
- Existing installs: …

## Done when

- …

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

- [ ] …

### Approach

### Rollback

### Verification
