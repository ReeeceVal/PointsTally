# recap-wording — Alerts that say what they mean

**Issue:** #154
**Roadmap:** `recap-wording` · **Area:** ui · **Branch:** `feat-recap-wording`

## In short

- Every alert shows its full message, with its own icon.

## Where it sits

- Needs first: nothing; the watch test on 7 Nov settled how alerts show
- Affects: all six alerts (steps, workout, nudges, goal, recap)
- Next: you agree this, then it's built and worn for a week

## Changes

- Every alert's title is "PointTally"
- The message sits under it, on up to two lines
- Today's hidden second line (the figures) is now shown
- Each kind of alert has its own small icon
- The recap says it's about last week

## Your call

1. Title? **Decided (7 Nov):** "PointTally", as the watch shows it
2. Steps alert? **Decided (8 Nov):** "+50 points" / "5,000 steps today", footprints icon
3. Workout alert? **Decided (8 Nov):** "+100 points" / "45 min workout", heart icon
4. Unsure workout? **Decided (8 Nov):** "+50 or +100?" / "Check your workout", question icon
5. Goal reached? **Decided (8 Nov):** "Goal reached!" / "612 / 600 points", gold trophy
6. Goal in reach? **Decided (8 Nov):** "Goal in reach" / "Check your workouts", question icon
7. Recap, met? **Decided (8 Nov):** "Last week: goal met" / "612 / 600 points", ticked calendar
8. Recap, missed? **Decided (8 Nov):** "Last week: missed" / "540 / 600 points", plain calendar
9. Recap after a "Goal reached" that week? **Decided (8 Nov):** still sent; it's the final total
10. Icon colours? **Decided (8 Nov):** trophy gold, heart red, footprints green, question amber
11. When alerts fire, how often? **Decided (7 Nov):** unchanged, one per wake

## Not doing

- New alerts, or changing when alerts fire
- Anything on the vívoactive 4 widget (its alerts stay off)
- Pictures inside the message text (the watch shows text only)

## Risks

- Sessions and scoring: none; only the alert's text and icon change
- Memory: icons are small; the health screen's peak is checked after a week
- Existing installs: nothing stored changes; the next alert just looks new
- Other watches: only the vívoactive 5 tested; friends' watches check it

## Done when

- Each alert shows its message and icon on the watch
- The Saturday recap clearly says it's last week's result
- Alerts off still means no alerts at all

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

**Text and icon**

- [x] Every alert is sent as `showNotification("PointTally", <first line>, {:body => <message>, :icon => <icon>, :dismissPrevious => true})`.
      Unit test via `StepAlert.sentForTest`, which records the body and an icon number instead of title and subtitle.
- [x] Bodies, line 1 then `\n` then line 2, exactly as Your call 2–8 (the figures from the same values
      as today: `thousands()` for steps and totals, gain, minutes, low/high, total/goal). Unit test per kind.
- [x] Each line of every body at its longest realistic value (5-digit steps, 4-digit totals) is at most 20
      characters, so nothing wraps mid-figure (the VA5 wraps at about 20). Unit test on the longest values.
- [x] Icons per kind as Your call 2–8 and 10: steps, workout, nudge (workout and goal), goal, recap met,
      recap missed. Unit test on the tag per kind.
- [x] `subTitle` carries the message's first line, for a watch that shows it in place of the body; a watch
      that shows both repeats one line, not the whole message. The VA5 relies only on the body.

**Unchanged**

- [x] When each alert fires, its once-only marks, the one-per-wake rule, the foreground and Alerts-off rules,
      and the `NOTIFY` journal lines are as before. The existing `alerts_*` and step-alert tests pass with
      only their expected text changed. One addition: the points alerts now write their marks just before
      showing, as the step alert does, so a wake killed by the new icon can't repeat it. Unit test.
- [x] The widget (`AppTraits.STEP_ALERTS` false) still sends nothing; its build and tests pass.

**On the watch and other models**

- [ ] Each of the six kinds seen on the VA5 during a week's wear, icon included. On the watch.
- [ ] The longest line, a four-figure total against a four-figure goal, fits on one line on the VA5
      (the unit test only counts characters; the font is proportional). On the watch.
- [ ] One alert seen on the fr165 and the fēnix 7X, to see which of the subtitle and body they show.
- [ ] Background peak (`H_BG_PEAK`, Settings → Health) after a week stays near today's 54% of 64 KB;
      recorded in Verification.
- [ ] Icons look right on the fr165 and the fēnix 7X (MIP) in the simulator; a MIP copy if the colours
      dither badly. Simulator.
- [x] Both apps build for every model in `tools/kit/models.json`; CI unit tests pass.

### Approach

- **One call site.** `AppTraits.notify(title, subtitle)` becomes `notify(body, icon)`, sending the fixed
  title, the message's first line as `subTitle` (unproven watches may show that instead) and the options above. `StepAlert.show` and `Alerts.offer` pass a body and an icon instead
  of a title and subtitle. The strings stay built in code (background), as now.
- **Title** as a constant (`AppTraits.TITLE = "PointTally"`), not `Rez.Strings.AppName`: that string has
  no background scope, and giving it one puts it in every process for one word.
- **Icons** are background-scoped bitmaps in `apps/glance/resources/drawables/`, passed as
  `Rez.Drawables.*` ids (no `loadResource` in the background; the watch loads them). 56×56 PNG with
  transparency, the size tested on 7 Nov, drawn by `tools/alert_icons.py`. The alerts name an icon by a `StepAlert.ICON_*` number (cheaper in the background than a string, and a wrong name won't compile) and only the glance app's `AppTraits.iconFor` maps it
  to a resource: the widget compiles `Alerts` and `StepAlert` too but has its own resources.
- **Test hook.** `sentForTest` records `[body, icon number]` pairs; a separate test holds each number to its
  picture in `iconFor`.
- **A refused icon.** `notify` journals a `NOTIFY_FAIL,<epoch>,icon,<error>` line and retries without `:icon`,
  because an alert is marked before it's shown and icons are proven only on the VA5.
- **Recap wording** says "last week" in the body, so it can't be read as this week's goal alert.
- **README:** the alerts line, if it quotes any alert text.

### Findings (7 Nov, from the issue)

- The VA5 never shows `subTitle`: the recap went out with `800 / 800` there (log) and only "Goal met"
  showed. Test build: A (subTitle only) showed no figures; B showed the body, not the subTitle.
- Layout (photo of C): icon on top, then the title, then the body. Newlines are kept; a long line wraps at
  about 20 characters ("612 / 600 points last" / "week"). A "⋯" button sits below.
- A custom 56×56 `:icon` replaces the launcher icon (D's gold trophy; the user liked it).
- Several alerts at once is unpleasant: keep one per wake, `:dismissPrevious => true`.
- Background wakes can't be under 5 minutes apart; a foreground `showNotification` shows at once (C was sent
  that way), which is handy for checking icons on the watch.
- Health on 7 Nov: glance peak 56%, background peak 54%, both of 64 KB.

### Existing paths this mirrors

None: it changes the one path every alert already goes through (`AppTraits.notify`), not a second one.

### Rollback

Revert the PR. Nothing is stored, so the old text returns with the next alert.

### Verification

- 7 Nov: throwaway test build on the VA5 (A–D, then C alone) settled where text and icons show; findings above.
- 8 Nov: spec agreed in chat (wording and icons, after seeing a mock-up). `compile_check.py local`: 10 builds. CI run 42482449561: field 41, glance 125, widget 37 passed; 13 screens, 0 changed; glance peak 41.5 KB of the 48 KB budget.
