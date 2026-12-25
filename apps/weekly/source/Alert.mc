import Toybox.Application;
import Toybox.Lang;
import Toybox.Notifications;

//! One alert a sync at most, once Garmin reports what earned the points: the goal reached, else
//! the newest day whose points went up. Nothing while the app is open, or on the first sync.
(:background)
module Alert {

    //! `before` and `after` are this week's days round the sync.
    function check(before as Array<Array<Number> >, after as Array<Array<Number> >, silent as Boolean) as Void {
        try {
            var goal = Data.goal();
            var total = Tally.total(after);
            var week = (Data.list(Data.KEY_GLANCE)[Data.G_WEEK]) as Number;
            var told = Tally.sameDay(Data.number(Data.KEY_GOAL_WEEK, 0), week);
            var reached = total >= goal && !told;
            if (reached) {
                Data.put(Data.KEY_GOAL_WEEK, week);
            } else if (told && total < goal) {
                // An entry taken back or a higher goal: reaching it later is news again.
                Data.put(Data.KEY_GOAL_WEEK, 0);
            }
            if (silent || !on()) {
                return;
            }
            if (reached) {
                Data.log("ALERT,goal," + total);
                show("Goal reached!\n" + total + " / " + goal + " points", Rez.Drawables.AlertGoal);
                return;
            }
            var body = earned(before, after, Data.list(Data.KEY_ACTS));
            if (body != null) {
                Data.log("ALERT,points," + total);
                show(body, body.find("steps") != null ? Rez.Drawables.AlertSteps : Rez.Drawables.AlertWorkout);
            }
        } catch (e) {
            Data.log("ALERTFAIL," + e.getErrorMessage());
        }
    }

    //! "+100 points\nRunning, 45 min" for the newest day that went up, or null.
    function earned(before as Array<Array<Number> >, after as Array<Array<Number> >, acts as Array) as String? {
        for (var i = after.size() - 1; i >= 0; i--) {
            var gain = after[i][Tally.D_POINTS] - before[i][Tally.D_POINTS];
            if (gain <= 0) {
                continue;
            }
            var text = "+" + gain + " points\n";
            var row = after[i][Tally.D_ROW];
            if (row >= 0) {
                var act = acts[row] as Array;
                return text + (act[Data.A_NAME] as String) + ", " + (act[Data.A_ELAPSED] as Number) / 60 + " min";
            }
            return text + after[i][Tally.D_STEPS] + " steps";
        }
        return null;
    }

    //! Whether alerts are wanted, and the watch has them: those on Connect IQ 5.0 don't, and
    //! calling one there would end the wake with an error nothing can catch (#022).
    function on() as Boolean {
        if (!(Toybox has :Notifications)) {
            return false;
        }
        var value = Properties.getValue("stepAlerts");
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
