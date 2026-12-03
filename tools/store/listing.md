# Store listing

The words for PointTally's Connect IQ store page, ready to paste into the upload form at
apps-developer.garmin.com. Use only the text inside each box. The form refuses the characters < and >, so the text
must never use them (found 26 Nov).

The support address and privacy link are filled in below: the support address is the public
project address, which may live in the repo (decision 9 of the spec). Paste it into the form's
contact field too, which is where Garmin sends any rejection reasons.

Fill in `{{PROGRAMME}}` when pasting, with the programme's full name as members know it, and
never commit it. The store description is the only place it appears (D-042), so members searching
for it find PointTally; the repo never holds it. `Fill-Store.cmd` fills it for you: it writes each
box below, and the privacy note, to its own .txt in `dist\store\text\`, with the values from
`%USERPROFILE%\.garmin\store-vars.env` (one `KEY=value` per line, such as `PROGRAMME=...` and
`PUBLISHER=...`). Run it again after changing the words here.

The publisher name is the developer account's name, so set the alias there. The published privacy
note ([privacy.md](privacy.md)) shows the same alias in place of `{{PUBLISHER}}`, which is the one
placeholder left to fill when publishing it. The version is typed into the form too: use the one
`Version.mc` holds.

## Name

```text
PointTally
```

## Description

```text
Track your weekly {{PROGRAMME}} points on your wrist.

Built for {{PROGRAMME}} members in South Africa! It uses the 2026 points table for ages 18-64. Other countries' and age groups' tables are not supported, so if that's you, the scores will be wrong.

WHAT IT DOES
- Counts the week. Steps, workouts and anything you log by hand earn points, and only the best of them counts each day.
- Shows the week's total against your goal in your glances. Open it to see each day and what earned its points.
- Scores your workouts for you. Record them with the watch's own activities, as usual. When one ends, PointTally works out its points from the time, heart rate and speed.
- Asks when it isn't sure. Unfortunately, the app can only see limited data, so borderline workouts sometimes need confirming. A workout close to a points line is marked to check, and a yes/no question settles it once you've checked your average heart rate in Garmin Connect.
- Lets you add a manual entry for a fitness centre visit, or anything else that earns points but the watch can't measure.
- Alerts you when you earn points or reach your goal. You can turn them off in Settings (Alerts).

GETTING STARTED
1. Add PointTally to your glances.
2. Open it once. It asks for your weekly goal and birth date. Your maximum heart rate comes from your age.
3. Train as usual. A few minutes after a workout ends, it appears in the week.

WATCHES
Tested on the vívoactive 5. Also designed for the vívoactive 6, Forerunner 165, Forerunner 165 Music, fēnix 7X, tactix 7 and Enduro 2.

LIMITS
- Scores are estimates. The watch keeps only a summary of each workout and occasional heart-rate samples. The programme's own tally is always the one that counts.
- A workout close to a points line shows a range, such as 100-200?, until you answer its check. The week counts the lower number until then.
- PointTally doesn't connect to the programme. It works from the published table and can't see your official tally or your official goal, so you set the weekly goal yourself.
- The week runs Saturday to Friday.
- It starts with the week you install it in. Workouts from earlier that week are listed, but older ones aren't. If a listed workout ended longer ago than your watch remembers your heart rate, it shows as a range and PointTally may ask you about it. A fast enough run, swim or ride still counts at least its speed points.
- Only workouts recorded on this watch count.
- If the watch restarts before a workout is scored, its heart rate may be lost. The workout then shows as unknown, not zero, and PointTally asks about it.
- It scores finished workouts. It doesn't show points during a workout.
- When the programme changes its table, the app needs an update.

UPCOMING FEATURES (POSSIBLY)
- An option to fetch each workout's exact heart rate through your phone, so you won't need to answer heart-rate questions.
- A reminder to log a manual entry when you're at a place you've saved, such as your gym.

BATTERY
PointTally wakes briefly after each workout and about once an hour, every five minutes only while a workout is waiting to be scored, and for a moment every 1,000 steps.

PRIVACY AND PERMISSIONS
Once installed it needs no phone, account or internet. Your data stays on your watch. Privacy note: https://reeeceval.github.io/pointtally-privacy/
- Background: to score a workout after it ends and to update the week.
- Heart-rate history: to work out a workout's average heart rate.
- Your Garmin profile and activity history: to find finished workouts, and your birth year if you don't enter a birth date.
- Notifications: for the alerts above.

IMPORTANT
PointTally is not a medical device and is for information only. Don't use it to diagnose, treat or monitor any health condition.

SUPPORT AND FEEDBACK
This is a free app from one developer. Email reecev.dev@gmail.com with questions or problems. Support is best effort, with no promised reply time and no guarantee that a problem will be fixed. Feedback would be much appreciated!

ALREADY HAVE A COPY FROM A FRIEND?
This is a separate install. Past weeks don't carry over. Remove the old copy once this one is working, or both will run and your alerts will arrive twice.

PointTally is an independent app. It is not affiliated with, endorsed by or connected to {{PROGRAMME}} or Garmin.
```

## What's new

```text
First store release.
```
