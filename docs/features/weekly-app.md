# weekly-app — Weekly Points, an app fed by Garmin's API alone

**Issue:** #256
**Roadmap:** `weekly-app` · **Area:** platform · **Branch:** `feat/weekly-app`

## In short

- A new, simple app that shows the week's points straight from Garmin.

## Where it sits

- Needs first: a personal Garmin key, pasted into the app's phone settings.
- Affects: nothing in the current app, which stays as it is.
- Next: the user wears the private beta.

## Changes

- The glance shows points out of the goal, and a dot for how fresh they are.
- It says so when there is no key, the key fails, or the phone is away.
- The first open asks for the exercise goal, whether to track sleep and its goal, and the alerts.
- Without a key, the app opens on three short steps, then a QR code to the key guide (#261).
- No max heart rate override: it comes from the age alone.
- With a sleep goal, a morning alert shows last night's estimate.
- Both lists end with Settings: the two goals, the alert switches, the key guide and the version.
- Tapping opens this week's bar graph; swiping shows last week.
- Tapping again lists the days, with Update now at the top.
- A day opens manual points: 50, 100, 200 or 300.
- One alert when Garmin reports points earned, or the goal is reached.
- With a sleep goal set, swiping up shows the week's sleep estimate.
- The glance then shows activity and sleep as two equal rows.
- Tapping that lists two weeks of nights, each with its ratings.

## Your call

1. A new app or a rework? **Decided (23 Dec):** a new app.
2. Heart-rate ranges and confirming? **Decided (23 Dec):** none, ever.
3. No key or no phone? **Decided (23 Dec):** keep the last points and say so.
4. Older weeks? **Decided (23 Dec):** only last week.
5. How often to ask Garmin? **Default:** every 30 minutes, and on opening.
6. Sleep in this app or its own? **Decided (24 Dec):** this one, kept apart from the points.
7. Where is the sleep goal set? **Decided (24 Dec):** watch or phone; last week keeps its own.
8. A morning sleep alert? **Decided (26 Dec):** yes, last night's estimate, with its own switch.
9. The dot? **Decided (24 Dec):** green under 2 hours, orange to 24, then red hours.
10. What does the first open ask? **Default:** both goals, then alerts; the key code comes last.
11. A max heart rate override? **Decided (26 Dec):** no, removed.
12. Ask the birth date too? **Default:** no, Garmin's birth year; the phone settings have the rest.

## Not doing

- Workout detection, the live data field, week history.
- Watches without glances (#258). The rest came with `022-many-watches`, which also has the buttons.

## Risks

- Sessions and scoring: a workout shows only once it has synced to Garmin.
- Memory: low; the background code is about a third of the current app's.
- Sleep scores: estimates, worked out from one person's nights.
- Existing installs: none affected; it has its own private listing.

## Done when

- A synced workout and the day's steps show the right points by themselves.
- Last night's sleep shows by itself, close to the programme's score.

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

- [x] Reads the activity fields as Garmin sends them (unit tests; same method checked against 40 saved replies).
- [x] Steps arrive from the live API (on the watch, 23 Dec: last week's total matched).
- [ ] A background wake alerts once when points rise (on the watch; wakes that update are proven).
- [ ] An expired or wrong key says so, and a new one recovers (on the watch).

- [x] The first seven weeks of nights arrive when a sleep goal is set (on the watch, 24 Dec).
- [ ] A background wake brings in last night (on the watch).
- [ ] New nights score within about 5 of the programme's (on the watch, over a week).

### Approach

- `apps/weekly/`, sharing `gen/shared`, `Marks`, `Palette` and the resources of the glance app.
- Stores Garmin's facts, never points (`Data.mc`); `Tally.mc` scores them on every read.
- `Sync.mc`: token, steps for 14 days in one request, then one activity a request, newest first.
  The app reads the whole list, which drops deleted activities. A background wake stops at the
  first activity it has, or after 4 or 14 s, and goes on from there next time. An activity that can't be read
  is stepped over, three a sync at most.
- `Reply.mc` reads fields from the text: a parsed 4 KB reply ran the background out of memory.
- Steps reply: assumed a list of objects with `calendarDate` and `totalSteps`. Another shape logs
  `STEPS,…` with its first 80 characters, shows "No steps received" and leaves workouts working.
- The store name can't be in the repo (D-042): `build_api_beta.py` reads it from
  `~/.garmin/weekly_app_name.txt`.
- Its own private listing and ID (`weekly` in `app_ids.json`), so the glance app's API beta can be
  worn beside it to compare (agreed 23 Dec). The key has to be pasted into each.
- A day is 24 hours after the last: right where clocks don't change, to fix before a public release.

- **Sleep.** `Nights.mc` (background) keeps seven weeks of nights as five numbers each, from
  `dailySleepSummariesByDate`: about 2.7 KB a night, up to 20 KB a week. The open app asks a week
  at a time, first for all seven, then for the last seven days, which Garmin can still change. A
  background wake asks for one missing night at a time, 3 at most, after the points are saved. Until
  noon it asks for last night again, since an early sync can bring half of it.
- `SleepScore.mc` holds the ratings and the estimate, every value a constant. Bedtime
  target: the median of the five weeks before the week, to the quarter hour. No REM scores 45, or
  54 with 6 to 9 h of sleep. The programme's published examples are a floor.
- The glance's dot sits right, half way down: the furthest spot the round screen shows wherever the
  glance is in the list. The bars run past it, and the round screen may cut their ends. Each row's sign
  comes before its numbers: a running man for exercise, not a lightning bolt, and a moon for sleep (the user's calls). Past 24 h it's the hours (`26h`), past 99 h the days. What the user must fix
  stays in words. No sleep score says "about" anywhere (the user's call, 26 Dec). This week's page is titled "Exercise" (the user's call, 25 Dec).
- The glance draws a stored total (`Data.KEY_SLEEP`), which the background brings up to date after
  each wake, so the glance loads no sleep rules.
- A day without a night waits until a later night comes or two days pass, then has "No sleep recorded".
- The sleep graph runs to 100, marked with a thin line, with a dashed one at 75 (the user's ask).
- The estimate never says the goal is reached, and is never added to the points.

- **No key** (#261, `KeyScreen.mc`): three steps come before the code (the user's ask, 26 Dec); a tap,
  Start or a swipe goes on to it. the app opens on a code for the key guide, only with no key at all:
  a refused one keeps its words (the user's call, 25 Dec). Settings opens it at any time (the
  user's ask, 25 Dec). Back or a swipe goes to the week, and so
  does a key arriving. Tapping, or Start, also sends the guide to the phone. The address is fixed in
  the code, so the page must stay where it is. On the Instinct Crossover AMOLED the watch's own
  hands cover the code, so it says Press Start, which sends the guide.

- **First open** (`FirstOpen.mc`): asked once, over whichever screen the app opens on, so that without a
  key the code is what's left at the end. It keeps the user's choices for the glance app's
  (`first-open-prompt`, 9 Nov): nothing before the questions, Back keeps what was picked and ends them,
  updates are asked once too, and a goal left where it opened keeps a goal typed on the phone.
  Without a sleep goal it asks "Track sleep?" first. The goals
  have a screen each with the goal's name above, not the settings' lists, which open in the middle with
  their title scrolled away, nor the watches' own pickers, unreadable on some (the user wanted no name
  under each number, 26 Dec). Unlike
  it: no birth date and no "You're all set", as the code or the week follows. A key that arrives
  meanwhile skips the code. The alerts' step is left out on a watch that can't show any.
- **Max heart rate**: `MaxHr.byAge`, so an override stored by an older build counts no more. The phone
  settings are this app's own file, since a list of resources can add to the glance app's but not take
  from it. The unused properties stay, as the shared rules' tests write them.

- **Sleep alert** (`Alert.night`): once a day, from 07:00 (noon for a night under 5 h, which may be half of one), in the wake that finds the nights up to date:
  "Sleep: 75", with the week so far. Another alert in the same wake puts it off to the next.

### Existing paths this mirrors

- Alerts: the glance app's `Notify` (body holds the headline, since the VA5 hides the subtitle).
- Best of the day and ties: `Week.mc` (D-027, D-034). Goals, switches and
  the first open: the settings' own code (`Goals.save`, `SettingsMenu.flip`).

### Rollback

- Uninstall it. No other app is touched.

### Verification

- 23 Dec: strict compile passes; code and data are 17.6 KB in the background (about 50 KB in the
  glance app) and 18.6 KB in the glance. A simulator background wake had 35 KB free.
- 23 Dec: week, last week, days and glance looked at in the simulator with seeded data. The
  simulator can't reach Garmin's API, so no real request has run yet.
- 23 Dec, on the watch (0.2.181): a key pasted in the phone settings works; opening the app read the
  whole list and the steps in about 4 s; last week's total matched the store app's. Not shown yet:
  a background wake that updates, and an alert. The log lost its early lines, so it now keeps them,
  and logs each day's steps and points.
- 24 Dec, on the watch (0.2.182): overnight, 23 of 23 logged wakes updated with the app closed,
  about 30 minutes apart (two were skipped), with 32 KB free. A replaced key gets 404 from the token
  request, not 401, so any 4xx but 408 and 429 now blames the key. The log says what earned each
  day's points and when an alert goes out. Steps are as fresh as the phone's last sync.
- 24 Dec, sleep: compared with the tested formula on 100 real nights kept outside the repo, 98 the
  same; one is capped at 100 and one raised to a published minimum, both meant. Ratings and targets
  matched on all 100. Screens looked at in the simulator with made-up nights. On the watch
  (0.2.184) this week and last loaded, and the four scores with a known value were within 2.
