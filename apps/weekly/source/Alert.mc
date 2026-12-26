import Toybox.Application;
import Toybox.Lang;
import Toybox.Notifications;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! One alert a wake at most (weekly-app, weekly-alerts): what happened, then the week's new total out
//! of the goal. For exercise: the goal reached, else the newest day a
//! workout or Garmin raised, else today's steps at a new tier, else a day Garmin brought down.
//! Nothing while the app is open, or on the first sync. Every wake that scores ends here, so each
//! thing is told once whichever wake saw it first.
(:background)
module Alert {

    //! The two switches, shared with the phone settings.
    const EXERCISE = "stepAlerts";
    const SLEEP = "sleepAlerts";
    //! Last night isn't told before this hour, and a night under SLEEP_WHOLE seconds not before
    //! Nights.REVISED_UNTIL: a sync in the small hours can bring half of it, with the user asleep again.
    const SLEEP_FROM_HOUR = 7;
    const SLEEP_WHOLE = 5 * 3600;

    //! Whether this wake has shown an alert, which another would replace.
    var shown as Boolean = false;

    //! `before` and `after` are this week's days round what the wake did.
    function check(before as Array<Array<Number> >, after as Array<Array<Number> >, silent as Boolean) as Void {
        tellOne(before, after, null, silent);
    }

    //! check() just after a workout was estimated as `row`, which is told even when the day already had
    //! as much: silence would look as if the app had missed it. One worth nothing is not, nor one that
    //! ended before this week began, whose points these totals don't show.
    function finished(before as Array<Array<Number> >, after as Array<Array<Number> >, row as Array) as Void {
        var schema = Tally.schema();
        var counts = (row[Estimate.E_POINTS] as Number) > 0
            && Tally.countsAt(row, schema) >= Tally.weekStart(Time.today().value(), schema);
        tellOne(before, after, counts ? row : null, false);
    }

    function tellOne(before as Array<Array<Number> >, after as Array<Array<Number> >, fresh as Array?, silent as Boolean) as Void {
        try {
            var goal = Data.goal();
            // Estimates don't reach the goal: Garmin could take them back.
            var facts = Tally.facts(after);
            var week = (Data.list(Data.KEY_GLANCE)[Data.G_WEEK]) as Number;
            var told = Tally.sameDay(Data.number(Data.KEY_GOAL_WEEK, 0), week);
            var reached = facts >= goal && !told;
            if (reached) {
                Data.put(Data.KEY_GOAL_WEEK, week);
            } else if (told && facts < goal) {
                // An entry taken back or a higher goal: reaching it later is news again.
                Data.put(Data.KEY_GOAL_WEEK, 0);
            }
            var today = (Time.today().value() - week + Tally.DAY / 2) / Tally.DAY;
            var stepped = today >= 0 && today < after.size() ? steps(week + today * Tally.DAY, after[today][Tally.D_STEPS]) : null;
            var points = Tally.total(after);
            var total = (fresh != null && stepped == null && points == Tally.total(before) ? "Still " : "Week: ") + points + " / " + goal;
            if (reached) {
                tell("goal", points, spaced("Exercise goal met!", total), Rez.Drawables.AlertGoal, silent);
                return;
            }
            if (fresh != null && stepped != null) {
                tell("steps", points, spaced(both(stepped, workout(fresh)), total), Rez.Drawables.AlertSteps, silent);
                return;
            }
            var acts = Tally.activities();
            var body = fresh != null ? workout(fresh) : earned(before, after, acts, today, week);
            if (body != null) {
                tell("points", points, spaced(body, total), body.find("steps") != null ? Rez.Drawables.AlertSteps : Rez.Drawables.AlertWorkout, silent);
                return;
            }
            if (stepped != null) {
                tell("steps", points, spaced(stepped, total), Rez.Drawables.AlertSteps, silent);
                return;
            }
            body = lost(before, after, acts, week);
            if (body != null) {
                tell("less", points, spaced(body, total), Rez.Drawables.AlertWorkout, silent);
            }
        } catch (e) {
            Data.log("ALERTFAIL," + e.getErrorMessage());
        }
    }

    //! What raised the newest day that went up: its workout(), or "Thu: 6,200 steps\n50 points" for an
    //! earlier day's steps. Null when none did. Today's steps are left to steps(), which knows what was told.
    function earned(before as Array<Array<Number> >, after as Array<Array<Number> >, acts as Array, today as Number, week as Number) as String? {
        for (var i = after.size() - 1; i >= 0; i--) {
            var row = after[i][Tally.D_ROW];
            if (after[i][Tally.D_POINTS] <= before[i][Tally.D_POINTS] || (i == today && row < 0)) {
                continue;
            }
            if (row >= 0) {
                return workout(acts[row] as Array);
            }
            var day = Gregorian.info(new Time.Moment(week + i * Tally.DAY + Tally.DAY / 2), Time.FORMAT_MEDIUM).day_of_week as String;
            return day + ": " + thousands(after[i][Tally.D_STEPS]) + " steps\n" + after[i][Tally.D_POINTS] + " points";
        }
        return null;
    }

    //! "45 min: est. 200 pts\n142 bpm (75%)": the workout's own points, which can be more than it adds
    //! to its day. Garmin's figure has no "est.", and says "Corrected higher" or "Corrected lower"
    //! first where an estimate said otherwise. Without a heart rate there is no second line.
    function workout(row as Array) as String {
        var result = Tally.result(row, Tally.schema());
        var guess = Tally.isEstimate(row);
        var was = guess ? 0 : Estimate.wasWorth(row[Data.A_START] as Number);
        var text = was <= 0 || was == result.points ? "" : (result.points > was ? "Corrected higher\n" : "Corrected lower\n");
        text += (row[Data.A_ELAPSED] as Number) / 60 + " min: " + (guess ? "est. " : "") + result.points + " pts";
        var bpm = row[Data.A_AVG] as Number;
        if (bpm > 0) {
            // The percentage the points went by, or none while the age isn't known.
            var percent = result.tierPct.toNumber();
            text += "\n" + bpm + " bpm" + (percent > 0 ? " (" + percent + "%)" : "");
        }
        return text;
    }

    //! The workout an estimate said too much for, once Garmin's figure is in, or null.
    function lost(before as Array<Array<Number> >, after as Array<Array<Number> >, acts as Array, week as Number) as String? {
        for (var i = after.size() - 1; i >= 0; i--) {
            if (before[i][Tally.D_POINTS] <= after[i][Tally.D_POINTS] || before[i][Tally.D_WHAT] != Tally.C_ESTIMATE) {
                continue;
            }
            // The estimate that made that day's points, not another that Garmin answered in this wake.
            var answered = Estimate.answered;
            for (var j = 0; j < answered.size(); j++) {
                var into = answered[j][2] - (week + i * Tally.DAY);
                if (answered[j][1] != before[i][Tally.D_POINTS] || into < 0 || into >= Tally.DAY) {
                    continue;
                }
                var at = answered[j][0] > 0 ? Estimate.match(acts, answered[j][0]) : -1;
                return at < 0 ? "Workout removed" : workout(acts[at] as Array);
            }
            return "Points corrected";
        }
        return null;
    }

    //! The step points told today, or -1 before the first check ever, so an update of the app
    //! doesn't alert about steps from before it.
    function told(today as Number) as Number {
        var stored = Data.list(Data.KEY_TOLD);
        if (stored.size() < 2) {
            return -1;
        }
        return Tally.sameDay(stored[0] as Number, today) ? stored[1] as Number : 0;
    }

    //! Whether `count` steps today pass a tier that hasn't been told.
    function newTier(count as Number) as Boolean {
        return Classifier.stepPoints(count, Tally.schema()) > told(Time.today().value());
    }

    //! "Steps: 50 points" when `count` steps pass a tier not yet told and it adds to
    //! what the day's workouts and entries earn, else null. Marks the tier either way.
    function steps(today as Number, count as Number) as String? {
        var schema = Tally.schema();
        var tier = Classifier.stepPoints(count, schema);
        var was = told(today);
        if (tier <= was) {
            return null;
        }
        // Marked before it's shown: a wake that ends in between loses one alert, not repeats it.
        Data.put(Data.KEY_TOLD, [today, tier] as Array<Storage.ValueType>);
        if (tier == 0) {
            return null;
        }
        Data.alert("steps," + count + "," + tier);
        var others = Tally.scored(today, Tally.activities(), 0, Data.list(Data.KEY_MANUAL), schema)[Tally.D_POINTS];
        var gain = tier - (others > was ? others : was);
        return was < 0 || gain <= 0 ? null : "Steps: " + tier + " points";
    }

    //! "Steps: 100 points\n45 min: est. 50 pts": the steps that make the day, then the workout that
    //! ended as they passed the tier, without its heart rate.
    function both(stepped as String, done as String) as String {
        var cut = done.find("\n");
        return stepped + "\n" + (cut == null ? done : done.substring(0, cut));
    }

    //! "6,200".
    function thousands(n as Number) as String {
        return n < 1000 ? n.format("%d") : n / 1000 + "," + (n % 1000).format("%03d");
    }

    //! Last night's estimate, once a morning, after the nights are up to date (Sync). A wake that
    //! has shown another alert leaves it to the next one.
    function night(silent as Boolean) as Void {
        try {
            if (Data.sleepGoal() == 0 || shown) {
                return;
            }
            var today = Nights.today();
            var told = Data.number(Data.KEY_SLEPT, 0);
            if (told >= today) {
                return;
            }
            var rows = Data.list(Nights.KEY_ROWS);
            var row = Nights.on(rows, today);
            var body = row != null && whole(row, System.getClockTime().hour) ? slept(rows, today, Data.sleepGoal()) : null;
            if (body == null) {
                return;
            }
            // Marked before it's shown, as steps(). The first ever is only marked: it can be hours old.
            Data.put(Data.KEY_SLEPT, today);
            if (told > 0) {
                tell("sleep", Data.sleepGoal(), body, Rez.Drawables.AlertSleep, silent);
            }
        } catch (e) {
            Data.log("ALERTFAIL," + e.getErrorMessage());
        }
    }

    //! Whether a night Garmin has at `hour` is likely all of it.
    function whole(row as Array<Number>, hour as Number) as Boolean {
        return hour >= (row[Nights.N_SLEEP] < SLEEP_WHOLE ? Nights.REVISED_UNTIL : SLEEP_FROM_HOUR);
    }

    //! The news, then the week's total set apart by an empty line. Three lines of news get none: a
    //! fifth line could push the total off the screen, and the watch lays the text out, not the app.
    function spaced(news as String, total as String) as String {
        var cut = news.find("\n");
        var full = cut != null && (news.substring(cut + 1, news.length()) as String).find("\n") != null;
        return news + (full ? "\n" : "\n\n") + total;
    }

    //! "Sleep score: 75\n\nWeek: 289 / 440" for the night ending on `today`, or null without a score.
    function slept(rows as Array, today as Number, goal as Number) as String? {
        var week = Nights.week(today);
        var scores = SleepScore.scores(rows, week, SleepScore.target(rows, week));
        var score = scores[today - week];
        return score < 0 ? null : spaced("Sleep score: " + score, "Week: " + SleepScore.total(scores) + " / " + goal);
    }

    //! Shows `body` unless the app is open or its kind of alert is off, and logs which it was.
    function tell(kind as String, points as Number, body as String, icon as ResourceId, silent as Boolean) as Void {
        var sleep = kind.equals("sleep");
        var outcome = silent ? "open" : (on(sleep ? SLEEP : EXERCISE) ? "sent" : "off");
        if (outcome.equals("sent")) {
            try {
                show(sleep ? Rez.Strings.SleepHeading : Rez.Strings.ExerciseHeading, body, icon);
                shown = true;
            } catch (e) {
                outcome = "fail";
            }
        }
        Data.alert(outcome + "," + kind + "," + points + "," + System.getSystemStats().freeMemory);
    }

    //! Whether the watch has alerts: those on Connect IQ 5.0 don't, and calling one there would
    //! end the wake with an error nothing can catch (#022).
    function can() as Boolean {
        return Toybox has :Notifications;
    }

    //! Whether the alerts of `which` switch are wanted, and the watch has them.
    function on(which as String) as Boolean {
        if (!can()) {
            return false;
        }
        var value = Properties.getValue(which);
        return !(value instanceof Boolean) || value;
    }

    //! Under a heading that says which goal it is about, in place of the app's name.
    function show(heading as ResourceId, body as String, icon as ResourceId) as Void {
        // The vivoactive 5 shows the body and never the subtitle, which carries the headline for
        // a watch that does (the glance app's Notify).
        Notifications.showNotification(Application.loadResource(heading) as String,
            body.substring(0, body.find("\n")) as String,
            {:body => body, :icon => icon, :dismissPrevious => true});
    }
}
