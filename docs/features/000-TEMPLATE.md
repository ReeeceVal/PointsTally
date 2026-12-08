<!--
Copy to docs/features/<id>.md, where <id> is the item's name on the roadmap board: two to four
lowercase words joined by hyphens, never changed once given (install-cutoff). Items 001-053 keep
their numbers. Write it just before implementation, in the branch that builds it, then open it
for the user: py tools/spec.py <id> (Spec.cmd). They agree it in chat, and it ships in the same
PR as the code. Spec 050 is a worked example. A small item may need no spec at all
(CONTRIBUTING.md, Small items).

There is no Status line: the item's state lives only on the board (its card's Status), and the
viewer reads it from there through the Issue line.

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

Progress goes in Verification. Delete a section only when it has nothing to say. Each PR that
builds this ticks the criteria it meets and keeps Where it sits and the board's card in step.
Ask the user whether it's done before the last PR merges, so that PR can carry the final ticks;
marking it done is then only the board (docs/MAINTAINING.md, Git workflow, step 8), never a PR of its own.
-->

# <id> — <Feature name>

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

### Existing paths this mirrors

<!-- Each place the app already does what this adds (the watch menu, for phone settings), and
     everything that path does: what it writes, the Storage copies and views it refreshes, what
     values it accepts. Then how the new path matches each one, or why it doesn't need to.
     "None" if nothing is mirrored. -->

### Rollback

### Verification
