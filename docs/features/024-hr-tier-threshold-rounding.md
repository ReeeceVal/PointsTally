# 024 — HR tier threshold rounding

**Status:** draft
**Roadmap:** ROADMAP.md #024 · **Area:** rules
**Branch:** `fix-hr-tier-rounding`

## Goal

The wear test found a session we scored 0 that the programme paid. On Sat 12 Sep a 90+ minute
session averaged 116 bpm against a max HR of 196: 59.18%. We compare that float directly with the
60% threshold, so it scored `below_tiers`. Officially it earned the 60–69% tier. The explanation
we are adopting is that **the programme rounds the HR percentage up to a whole number before
comparing it with the tiers**, so anything above 59% counts as 60%.

This is VISION's one goal, *reproduce the programme's own tally*: the programme is right and we
are wrong. It is also principle 5, *don't pretend to know*. The rule is **assumed**, not confirmed,
so it lives in config as a named, commented choice that one edit can undo.

## Not in scope

- **Re-scoring stored sessions.** Entries already on the watch keep the points they were stored
  with. The 12 Sep session stays at 0 in this week's on-watch total until the week rolls over on
  Sat 19 Sep. Agreed with the user.
- **Rounding duration.** Whether 29 min 40 s counts as 30 min is a separate, unevidenced question,
  tracked as roadmap #026 and flagged as highly questionable.
- Speed-based workouts (#025), even though the same wear test surfaced them.
- Changing the log format. `SESSION` keeps `avg_hr`, `max_hr` and the raw `hr_pct_x10`, which are
  enough to see the rounding happen.
- Age bands, the max HR formula, or anything else in `PointsConfig`.

## Acceptance criteria

- [ ] The 12 Sep session (avg 116, max 196, 90+ min elapsed) scores **300** with reason `ok`. Unit
      test, with the real numbers.
- [ ] An HR percentage that is already a whole number is not pushed up to the next one. At max 190,
      114 bpm (exactly 60%) compares as 60, and 133 bpm (exactly 70%) as 70, never 71. Unit test.
- [ ] `classifier_2026TableBoundaries` checks each threshold from just below. At max 190:
      112 bpm (58.95%) → 0, 113 bpm (59.47%) → 60%, 131 → 69%, 132 → 70%, 150 → 79%, 151 → 80%.
      Unit test.
- [ ] The rule is one named field on `Schema`, set in `PointsConfig.adults2026()` with an
      `// assumed:` comment. Switching it back to exact comparison restores today's behaviour.
      Unit test on a schema built with the exact setting.
- [ ] The live preview agrees with the committed score: `nextTimeTier` and `preview` use the same
      rounded percentage as `classify`. At 113 bpm / max 190 for 20 min, the next tier is 100
      points in 10:00. Unit test.
- [ ] The watch face never contradicts the score. At 59.2% the readout says **60%**, the scale's
      60 tick is green and the marker sits on it. Checked in the simulator with
      `Sim.cmd open -Demo -DemoHr 116`, with the max HR override set to 196.
- [ ] `DECISIONS.md` has D-023 (assumed) recording the rule and the evidence. `CLAUDE.md` no longer
      says "float comparison, with no rounding".
- [ ] `./Check-Repo.cmd -MonkeyC` passes.

## Approach

**Integer ceiling, computed once, in `Classifier`.** `classify` works out
`tierPct = (avgHr * 100 + maxHr - 1) / maxHr`, which is whole-number ceiling division. Tiers are
compared against `tierPct`. `avgHr` and `maxHr` are both `Number`, so this is exact. Exactly 60%
stays 60, and there is no floating-point edge to think about and no `Toybox.Math` import.

**Config, not logic.** `Schema` gains `hrPctRounding` (`PointsConfig.HR_PCT_EXACT` |
`HR_PCT_CEIL`, same enum style as `DurationSource`). `adults2026()` passes `HR_PCT_CEIL` with
`// assumed: HR % rounded up before comparing with tiers`. With `HR_PCT_EXACT`, `classify`
compares the float as it does today. That keeps D-015 (one scoring path, no literal thresholds)
and principle 1 (a rule change is a config edit).

**`ClassifyResult` carries both numbers.** `hrPct` (Float) stays raw, because the log and the PC
tools want the real reading. A new `tierPct` (Number) holds what was compared with the tiers.
Everything that compares a percentage with a threshold uses `tierPct`:

- `classify`'s tier loop;
- `preview` → `nextTimeTier`;
- `FieldDisplay.hrSegs` (the `NN%` text);
- `FieldDisplay.drawScale` (`inBand`, each tick's `reached`, and the marker position).

With `HR_PCT_EXACT`, `tierPct` is the floor, which matches today's `hrPct.toNumber()` readout.
The display's comparisons then have to keep using the float, so the cleanest way to write it is
for `ClassifyResult` to expose one "percentage for tiers" that is exact in one mode and ceiling in
the other. Leave the exact shape to implementation.

**Tests.** Update the existing boundary table (the 59.5% and 79.5% rows change result). Add
`classifier_hrPctRoundsUp` (the 12 Sep case, the exact-integer cases, and the exact-mode schema)
and a preview case. `repo_checks.py` needs no change: it parses the `Tier(...)` constructors, not
the `Schema` constructor.

**Rejected alternatives:**

- *Round to nearest.* 59.18% rounds to 59, so it doesn't explain the finding.
- *Round the threshold in bpm instead.* 60% of 196 is 117.6. Floor or ceiling, that is still above
  116, so it doesn't explain the finding either.
- *Lower the thresholds to 59/69/79 in `PointsConfig`.* That breaks the match with `reference/`
  and the repo check. It is also wrong at exactly 59.0%, which the ceiling rule does not pay.
- *`Math.ceil` on the float.* It works, but the integer form is exact by construction and cheaper
  in a per-second `compute()`.
- *Re-scoring stored sessions.* Not in scope, as above.

## Open questions

- **Is it really rounding?** A max HR of 193 would give 60.1% with no rounding, and so would the
  programme computing its own average from the synced HR stream (118 bpm or more). If the official
  record shows the percentage or average HR it used for 12 Sep, that would settle it. If no answer
  comes, keep the ceiling rule as assumed and let the wear test (#008) contradict it.
- **Does the 70% and 80% boundary round the same way?** Assumed yes, because one rule is simpler
  than three. The 12 Sep session is only evidence for 60%.

## Risks and rollback

- **Over-scoring is the new failure mode.** If the assumption is wrong, sessions between 59% and
  60% (and the same just below 70% and 80%) show points the programme won't pay. That is the
  "close but wrong" number VISION warns about. Mitigations: D-023 marks it assumed, the wear test
  watches for it, and the log's `hr_pct_x10` makes any such session easy to spot.
- **Memory and compute:** one extra `Number` on `ClassifyResult` and one field on `Schema`.
  Integer division per `compute()`. Negligible.
- **Stored data:** entry layout, log format and settings are unchanged. Existing installs keep
  their history, stored at the points it was scored with.
- **Rollback:** set `HR_PCT_EXACT` in `adults2026()`. No revert needed.

## Verification

<!-- Filled in during implementation. -->
