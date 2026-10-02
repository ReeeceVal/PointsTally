import Toybox.Application;
import Toybox.Lang;
import Toybox.Notifications;
import Toybox.Time;

//! One quiet notification when today's steps raise the day's points (ROADMAP #038, the first
//! slice of #020): "+50 points", "5,000 steps today".
//!
//! It runs at the end of every wake, after Week.update(), so it adds no wakes of its own: an
//! alert can be up to an hour late, which saves battery. It reads only the glance's summary.
//! Steps compete with sessions and manual entries for the day (D-027, D-034), so a tier that
//! adds nothing to the day is never announced, and the title is the day's gain, not the tier's
//! value. Sessions count at their low end, as the week does (D-033).
(:background)
module StepAlert {

    //! The alert state in Store.KEY_STEP_ALERT.
    enum {
        A_DAY,         // the local midnight of the day it belongs to
        A_ANNOUNCED    // the step points already announced (or marked) that day
    }

    //! Tests only: when not null, notifications are added here as [title, subtitle] instead of
    //! being shown, because the simulator dismisses real ones at once.
    var sentForTest as Array<String>? = null;

    //! The points to announce, or 0. A tier counts only above the day's best session or manual
    //! entry and above what was already announced today.
    function gain(steps as Number, bestLow as Number, announced as Number, schema as Schema) as Number {
        var floor = bestLow > announced ? bestLow : announced;
        var gained = Classifier.stepPoints(steps, schema) - floor;
        return gained > 0 ? gained : 0;
    }

    //! Shows the notification for a new gain, or only marks it when the app is open (the user is
    //! already looking at the number) or the setting is off. Never throws: it must not cost a
    //! wake its health counters and journal flush.
    function check(foreground as Boolean) as Void {
        try {
            var summary = Store.week();
            var today = Time.today().value();
            if (summary == null || summary[Store.W_TODAY_START] != today) {
                return;
            }
            var announced = 0;
            var state = Store.get(Store.KEY_STEP_ALERT);
            if (state instanceof Array && state.size() > A_ANNOUNCED && (state[A_DAY] as Number) == today) {
                announced = state[A_ANNOUNCED] as Number;
            }
            var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
            var steps = summary[Store.W_TODAY_STEPS];
            var gained = gain(steps, summary[Store.W_TODAY_LOW], announced, schema);
            if (gained == 0) {
                return;
            }
            var points = Classifier.stepPoints(steps, schema);
            // Marked before it is shown: a wake killed in between loses one alert rather than
            // repeating it every hour.
            Store.put(Store.KEY_STEP_ALERT, [today, points] as Array<Storage.ValueType>);

            var outcome = "silent";
            if (!foreground) {
                outcome = enabled() ? show("+" + gained + " points", thousands(tierSteps(points, schema)) + " steps today") : "off";
            }
            var line = "NOTIFY," + Time.now().value() + "," + today + "," + steps + "," + points + "," + gained + "," + outcome;
            if (outcome.equals("fail")) {
                Journal.problem(line);
            } else if (outcome.equals("sent")) {
                Journal.result(line);
            } else {
                Journal.diag(line);
            }
        } catch (e) {
            Journal.problem("NOTIFY_FAIL," + Time.now().value() + "," + e.getErrorMessage());
        }
    }

    //! "sent", or "fail" when the watch refuses or lacks the API (below Connect IQ 5.1).
    function show(title as String, subtitle as String) as String {
        var sent = sentForTest;
        if (sent != null) {
            sent.add(title);
            sent.add(subtitle);
            return "sent";
        }
        if (!(Toybox has :Notifications)) {
            return "fail";
        }
        try {
            // No icon (the app's is used) and no actions (tap opens the app, swipe dismisses).
            // The 10,000 alert replaces the 5,000 one.
            Notifications.showNotification(title, subtitle, {:dismissPrevious => true});
            return "sent";
        } catch (e) {
            return "fail";
        }
    }

    //! The background reads the foreground's copy of the setting (as it does the max HR), since
    //! it may not read Properties. Missing means on.
    function enabled() as Boolean {
        var value = Store.get(Store.KEY_STEP_ALERTS_ON);
        return !(value instanceof Boolean) || value;
    }

    //! Copies the Step alerts setting where the background can read it. Foreground only.
    function storeSetting() as Void {
        try {
            var value = Properties.getValue("stepAlerts");
            Store.put(Store.KEY_STEP_ALERTS_ON, !(value instanceof Boolean) || value);
        } catch (e) {
            // An unreadable setting leaves the last copy, or the default (on).
        }
    }

    //! The step count of the tier worth `points`.
    function tierSteps(points as Number, schema as Schema) as Number {
        for (var i = 0; i < schema.stepTiers.size(); i++) {
            if (schema.stepTiers[i].points == points) {
                return schema.stepTiers[i].minSteps;
            }
        }
        return 0;
    }

    //! 5000 -> "5,000". Step tiers stay well below a million.
    function thousands(n as Number) as String {
        if (n < 1000) {
            return n.format("%d");
        }
        return (n / 1000).format("%d") + "," + (n % 1000).format("%03d");
    }
}
