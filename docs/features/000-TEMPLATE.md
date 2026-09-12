<!--
Copy to docs/features/NNN-short-slug.md, where NNN is the roadmap number.
Write it just before implementation, not when the idea is first had.

Aim for one page. Sections that have nothing to say should be deleted, not filled with
"N/A" — an empty heading is noise. If a section is genuinely hard to write, that is the
signal to talk to the user rather than to guess in prose.
-->

# NNN — <Feature name>

**Status:** draft | agreed | building | shipped
**Roadmap:** ROADMAP.md #NNN · **Area:** capture | ui | rules | tooling | ci/cd | platform | docs
**Branch:** `<type>-<slug>`

## Goal

<!-- Two or three sentences. What changes for the user, and why now. If the "why" is not
obvious from VISION.md, say which principle or measure this serves. -->

## Not in scope

<!-- The nearest adjacent things this deliberately does not do. Short list. This is the
section that stops scope creep mid-implementation; it is worth writing even when it feels
obvious. -->

## Acceptance criteria

<!-- Observable, checkable, in the order a reviewer would verify them. Each one should be
something you could hand to someone else and have them confirm without reading the diff.
Say where it is checked: unit test, simulator, on the watch, in CI. -->

- [ ] …
- [ ] …
- [ ] …

## Approach

<!-- A sketch, not a design document: the files or modules involved, the shape of the change,
and any decision an implementer would otherwise have to make blind. Name the alternatives you
rejected and why, so nobody re-derives them. Leave the rest to implementation judgement. -->

## Open questions

<!-- Anything that needs the user, a device, or an external source to settle. State what you
would assume if no answer comes, so the work is not blocked on it. Delete when empty. -->

## Risks and rollback

<!-- Only what is specific to this change. The recurring ones worth a thought:
     - could this silently lose or mis-score sessions?
     - does it cost data-field memory or per-second compute?
     - does it change stored data or settings in a way that breaks existing installs? -->

## Verification

<!-- How this was actually checked, filled in as the work happens: test names, simulator or
FIT-replay steps, what was seen on the watch. This is what the PR description quotes. -->
