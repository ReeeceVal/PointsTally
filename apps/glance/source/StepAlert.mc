import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;

//! One quiet notification when today's steps raise the day's points (ROADMAP #043, the first
//! slice of #020): "+50 points" / "5,000 steps today", with a footprints icon.
//!
//! It runs at the end of every wake, after Week.update(), and reads only the glance's summary.
//! The watch's steps event wakes the background at every 1,000 steps, so an alert comes as the
//! tier is reached rather than at the next hourly wake. Most of those wakes find no new tier and
//! stop at once (onSteps), so only a tier's own wake costs a full rebuild wake. Steps compete with sessions and manual entries for the day (D-027, D-034), so a tier that
//! adds nothing to the day is never announced, and the message's first line is the day's gain, not the tier's
//! value. Sessions count at their low end, as the week does (D-033).
(:background)
module StepAlert {

    //! The alert state in Store.KEY_STEP_ALERT.
    enum {
        A_DAY,         // the local midnight of the day it belongs to
        A_ANNOUNCED    // the step points already announced (or marked) that day
    }

    //! Which picture an alert carries. AppTraits.iconFor lists them in this order; a number
    //! because the widget, which has no pictures, compiles these alerts too.
    enum {
        ICON_STEPS,
        ICON_WORKOUT,
        ICON_NUDGE,
        ICON_GOAL,
        ICON_RECAP_MET,
        ICON_RECAP_MISSED
    }

    //! Tests only: when not null, notifications are added here as body, icon instead of being
    //! shown, because the simulator dismisses real ones at once.
    var sentForTest as Array<String or Number>? = null;

    //! The points to announce, or 0. A tier counts only above the day's best session or manual
    //! entry and above what was already announced today.
    function gain(steps as Number, bestLow as Number, announced as Number, schema as Schema) as Number {
        var floor = bestLow > announced ? bestLow : announced;
        var gained = Classifier.stepPoints(steps, schema) - floor;
        return gained > 0 ? gained : 0;
    }

    //! The steps event (every 1,000 steps). Runs a full wake only when today's steps have passed
    //! a tier not yet announced or marked, and the alerts are on; otherwise it stops at once, so
    //! the other events cost almost nothing. A tier passed while the alerts are off is marked by
    //! the next ordinary wake.
    function onSteps() as Void {
        var today = Clock.today().value();
        var steps = Week.liveSteps(today);
        if (!due(steps, announcedOn(today), PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID))) {
            return;
        }
        Journal.diag("STEPSWAKE," + Clock.now().value() + "," + steps);
        Rebuild.wake(Rebuild.TRIGGER_STEPS);
    }

    //! Whether a steps event is worth a full wake.
    function due(steps as Number, announced as Number, schema as Schema) as Boolean {
        return enabled() && Classifier.stepPoints(steps, schema) > announced;
    }

    //! The step points announced or marked today, or 0.
    function announcedOn(today as Number) as Number {
        var state = Store.get(Store.KEY_STEP_ALERT);
        if (state instanceof Array && state.size() > A_ANNOUNCED && (state[A_DAY] as Number) == today) {
            return state[A_ANNOUNCED] as Number;
        }
        return 0;
    }

    //! Shows the notification for a new gain, or only marks it when the app is open (the user is
    //! already looking at the number) or the setting is off. A tier that adds nothing is marked
    //! too, so the steps events after it stay cheap. Never throws: it must not cost a wake its
    //! health counters and journal flush.
    function check(foreground as Boolean) as Void {
        checkAfter(foreground, false);
    }

    //! As check, after the points alerts (ROADMAP #020): `taken` means one was already shown this
    //! wake, so a new tier is only marked, journalled "skipped".
    function checkAfter(foreground as Boolean, taken as Boolean) as Void {
        try {
            var summary = Store.week();
            var today = Clock.today().value();
            if (summary == null || summary[Store.W_TODAY_START] != today) {
                return;
            }
            var announced = announcedOn(today);
            var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
            var steps = summary[Store.W_TODAY_STEPS];
            var points = Classifier.stepPoints(steps, schema);
            if (points <= announced) {
                return;
            }
            var gained = gain(steps, summary[Store.W_TODAY_LOW], announced, schema);
            // Marked before it is shown: a wake killed in between loses one alert rather than
            // repeating it on every wake.
            Store.put(Store.KEY_STEP_ALERT, [today, points] as Array<Storage.ValueType>);

            var outcome = "none";
            if (gained == 0) {
                // A session or manual entry already scored as much: nothing to tell.
            } else if (foreground) {
                outcome = "silent";
            } else if (taken && enabled()) {
                outcome = "skipped";
            } else {
                outcome = enabled() ? show("+" + gained + " points\n" + thousands(tierSteps(points, schema)) + " steps today", ICON_STEPS) : "off";
            }
            var line = "NOTIFY," + Clock.now().value() + "," + today + "," + steps + "," + points + "," + gained + "," + outcome;
            if (outcome.equals("fail")) {
                Journal.problem(line);
            } else if (outcome.equals("sent")) {
                Journal.result(line);
            } else {
                Journal.diag(line);
            }
        } catch (e) {
            Journal.problem("NOTIFY_FAIL," + Clock.now().value() + "," + e.getErrorMessage());
        }
    }

    //! "sent", or "fail" when the watch refuses or lacks the API (below Connect IQ 5.1).
    //! `body` is the message, two lines joined by "\n"; `icon` is its ICON_*.
    function show(body as String, icon as Number) as String {
        var sent = sentForTest;
        if (sent != null) {
            sent.add(body);
            sent.add(icon);
            return "sent";
        }
        return AppTraits.notify(body, icon);
    }

    //! The setting itself, read fresh so a change made on the phone counts at the next wake
    //! (ROADMAP phone-settings), with the foreground's copy as the fallback, as Rebuild does
    //! for the max HR, in case the background can't read Properties. Missing means on.
    function enabled() as Boolean {
        try {
            var setting = Properties.getValue("stepAlerts");
            if (setting instanceof Boolean) {
                return setting;
            }
        } catch (e) {
            // Fall back to the copy.
        }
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
