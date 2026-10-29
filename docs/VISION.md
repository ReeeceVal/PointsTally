# Vision

> Read this before designing anything on the [roadmap](https://github.com/users/ReeeceVal/projects/2). It holds only things that
> should still be true in a year. Status, dates and progress live in the roadmap, never here.

## The product

A Connect IQ app, **published on the Garmin store**, that shows a member of a wellness rewards
programme exactly where their points stand — on their wrist, without opening a phone or trusting
a guess.

## Who it's for

Any member of the programme who trains against a weekly points goal, not the author. They are
optimising effort against a published rule set, so the app must work from that rule set alone,
with no assumptions about a particular person, watch, training style or history.

## The goal

**Reproduce the programme's own tally.** Not approximate it, not improve on it, not offer a
better metric — copy it. Where the programme's behaviour and our reading of its rules disagree,
the programme is right and we are wrong.

This is the measure every feature is judged against, and it outranks every other consideration in
this document. A number that is close but wrong is worse than no number, because it gets trusted
and then quietly misleads.

One thing follows from it: **the user should know a session's worth while there is still time to
act on it**. Fidelity is what makes that worth showing.

## Principles

1. **Rules live as data, in one place.** The programme changes its tables; the code should not
   care. A rule change is a config edit, never a logic edit — and the same config layer is what
   lets a second scheme be added later without touching scoring.
2. **Scoring is pure and tested.** One implementation of the rules, with no device, UI or storage
   access, so it can be validated against real sessions off the watch.
3. **Silent loss is the enemy.** Points that go uncaptured are invisible by nature, and a store
   user has no logs and no PC to check. The app owes them an honest signal when it is not
   watching, or is not sure.
4. **Show the actionable number.** On a watch, a glanceable "what do I get, and what would get me
   more" beats a complete data dump.
5. **Don't pretend to know.** Where a rule is assumed rather than confirmed, say so in config, and
   surface unknown inputs as unknown rather than as zero.
6. **Ship what the watch can actually do.** No backend, no phone dependency, no network. The app
   is correct offline or it isn't correct.
7. **Generic naming, always.** The programme's brand names appear nowhere. This is a legal and
   store-review constraint, not a stylistic one.
8. **Nothing that only works for one wrist.** Anything that depends on the author's device,
   settings or habits is a prototype, not a feature.

## Non-goals

- Being a training app. It scores sessions; it does not coach, plan or analyse them.
- Replacing the official app as the record of truth.
- Server-side anything: accounts, sync, a backend, or a web dashboard.
- Becoming a general-purpose fitness-points engine. Extensibility exists to survive rule changes
  and serve adjacent schemes, not to court every scheme.

## Standing constraints

These are platform facts, not decisions, and they shape every design:

- Connect IQ cannot read a completed activity's recorded data. The watch will say *that* an
  activity happened (start, duration, sport) and keeps a coarse heart-rate history, but exact
  session data exists only while a recording is live, inside that activity.
- `Application.Storage` is sandboxed per app ID, and a data field has no way to hand its data to
  another app: it can't publish complications, and it can't have a glance. Anything outside the
  capturing app works from its own data.
- The watch has no independent internet connection.
- Data-field memory budgets are tight, and vary by device. Config belongs in compiled code, not
  parsed resources.
- Store review is a gate the product must pass, not a formality: branding, permissions and screen
  support are all judged.
