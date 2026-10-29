# Feature specs

One file per roadmap item that gets built, named `<id>.md` after its ID on the
[roadmap board](https://github.com/users/ReeeceVal/projects/2), such as `install-cutoff.md`, and starting from what its issue
already holds. A named item's spec carries an `**Issue:** #<n>` line. Items 001–053 have numbers instead,
so their specs are `NNN-short-slug.md`. Start from [000-TEMPLATE.md](000-TEMPLATE.md).

Each spec has two halves. The **summary** on top is short plain bullets for agreeing the spec:
what changes, the choices with their defaults, the risks and where it sits. **For the builder**
below holds the acceptance criteria, approach, rollback and the verification log. Specs from
before #050 have the older single-part shape.

To read one, double-click `Spec.cmd` in the repo root (or `Spec.cmd 048`, `Spec.cmd install-cutoff`): it opens the spec as
a read-only page in the browser, from whichever worktree is building it.

Check [../DECISIONS.md](../DECISIONS.md) while drafting: if a spec contradicts an entry there,
that is the conversation to have first.

Written **just before implementation**, agreed with the user, then kept open during the work —
the Verification section is filled in as it goes and becomes the PR description. Items 001–004
predate this and have no spec; their notes are in the frozen `../NEXT_FEATURES.md`.
