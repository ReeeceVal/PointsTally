import Toybox.Application;
import Toybox.Lang;
import Toybox.Notifications;
import Toybox.System;
import Toybox.Time;

//! One alert a wake at most (weekly-app, weekly-alerts). For exercise: the goal reached, else the newest day a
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
        try {
            var goal = Data.goal();
            // Estimates don't reach the goal: Garmin could take them back.
            var total = Tally.facts(after);
            var week = (Data.list(Data.KEY_GLANCE)[Data.G_WEEK]) as Number;
            var told = Tally.sameDay(Data.number(Data.KEY_GOAL_WEEK, 0), week);
            var reached = total >= goal && !told;
            if (reached) {
                Data.put(Data.KEY_GOAL_WEEK, week);
            } else if (told && total < goal) {
                // An entry taken back or a higher goal: reaching it later is news again.
                Data.put(Data.KEY_GOAL_WEEK, 0);
            }
            var today = (Time.today().value() - week + Tally.DAY / 2) / Tally.DAY;
            var stepped = today >= 0 && today < after.size() ? steps(week + today * Tally.DAY, after[today][Tally.D_STEPS]) : null;
            if (reached) {
                tell("goal", total, "Exercise goal reached!\n" + total + " / " + goal + " points", Rez.Drawables.AlertGoal, silent);
                return;
            }
            var acts = Tally.activities();
            var points = Tally.total(after);
            var body = earned(before, after, acts, today);
            if (body != null) {
                tell("points", points, body, body.find("steps") != null ? Rez.Drawables.AlertSteps : Rez.Drawables.AlertWorkout, silent);
                return;
            }
            if (stepped != null) {
                tell("steps", points, stepped, Rez.Drawables.AlertSteps, silent);
                return;
            }
            body = lost(before, after);
            if (body != null) {
                tell("less", points, body, Rez.Drawables.AlertWorkout, silent);
            }
        } catch (e) {
            Data.log("ALERTFAIL," + e.getErrorMessage());
        }
    }

    //! "+100 points\nRunning, 45 min" for the newest day that went up, or null. An estimate says
    //! "About". Today's steps are left to steps(), which knows what was told.
    function earned(before as Array<Array<Number> >, after as Array<Array<Number> >, acts as Array, today as Number) as String? {
        for (var i = after.size() - 1; i >= 0; i--) {
            var gain = after[i][Tally.D_POINTS] - before[i][Tally.D_POINTS];
            var row = after[i][Tally.D_ROW];
            if (gain <= 0 || (i == today && row < 0)) {
                continue;
            }
            var text = "+" + gain + " points\n";
            if (row >= 0) {
                var act = acts[row] as Array;
                var minutes = (act[Data.A_ELAPSED] as Number) / 60;
                return after[i][Tally.D_WHAT] == Tally.C_ESTIMATE ? "About " + text + minutes + " min workout"
                    : text + (act[Data.A_NAME] as String) + ", " + minutes + " min";
            }
            return text + after[i][Tally.D_STEPS] + " steps";
        }
        return null;
    }

    //! What an estimate said too much, once Garmin's figure is in, or null.
    function lost(before as Array<Array<Number> >, after as Array<Array<Number> >) as String? {
        for (var i = after.size() - 1; i >= 0; i--) {
            var loss = before[i][Tally.D_POINTS] - after[i][Tally.D_POINTS];
            if (loss > 0 && before[i][Tally.D_WHAT] == Tally.C_ESTIMATE) {
                return "-" + loss + " points\nWorkout updated";
            }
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

    //! "+50 points\n5,000 steps today" when `count` steps pass a tier not yet told and it adds to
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
        return was < 0 || gain <= 0 ? null : "+" + gain + " points\n" + stepsFor(tier, schema) + " steps today";
    }

    //! "5,000", the steps of the tier worth `points`.
    function stepsFor(points as Number, schema as Schema) as String {
        for (var i = 0; i < schema.stepTiers.size(); i++) {
            if (schema.stepTiers[i].points == points) {
                var n = schema.stepTiers[i].minSteps;
                return n < 1000 ? n.format("%d") : n / 1000 + "," + (n % 1000).format("%03d");
            }
        }
        return "";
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

    //! "Sleep: about 75\n289 / 440 this week" for the night ending on `today`, or null without a score.
    function slept(rows as Array, today as Number, goal as Number) as String? {
        var week = Nights.week(today);
        var scores = SleepScore.scores(rows, week, SleepScore.target(rows, week));
        var score = scores[today - week];
        return score < 0 ? null : "Sleep: about " + score + "\n" + SleepScore.total(scores) + " / " + goal + " this week";
    }

    //! Shows `body` unless the app is open or its kind of alert is off, and logs which it was.
    function tell(kind as String, points as Number, body as String, icon as ResourceId, silent as Boolean) as Void {
        var outcome = silent ? "open" : (on(kind.equals("sleep") ? SLEEP : EXERCISE) ? "sent" : "off");
        if (outcome.equals("sent")) {
            try {
                show(body, icon);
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

    function show(body as String, icon as ResourceId) as Void {
        // The vivoactive 5 shows the body and never the subtitle, which carries the headline for
        // a watch that does (the glance app's Notify).
        Notifications.showNotification(Application.loadResource(Rez.Strings.AppName) as String,
            body.substring(0, body.find("\n")) as String,
            {:body => body, :icon => icon, :dismissPrevious => true});
    }
}
