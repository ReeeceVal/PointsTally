import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! What the catalogue build shows (screen-catalogue): the states in catalogue/states.json, from
//! the tables gen.py writes to gen/CatalogueStates.mc. Never in the Screens check, never shipped.
//!
//! A state is either GlanceDemo's week (as the approved screens use it) or built from plain
//! inputs: steps per day, workouts, manual entries. Workouts go through the real Rebuild.scoreRow,
//! so the catalogue's points are the app's own scoring of those inputs. After seeding, it prints
//! what the app worked out, for the page to set against the hand-written expected numbers:
//!   DAYS,<state>,<goal>,<low>,<high>,<unknown>,<low:high:unknown;...>  this week, day by day
//!   PAST,<state>,<goal>,<low>,<high>                                   last week, if stored
//!   NOTIFY,<state>,<first line>|<second line>                          what a wake would send
(:catalogueTour)
module TourSeed {

    const DAY = 86400;
    const MAX_HR = 190;
    //! The bits of CatalogueData.DUE: alerts left unmarked, so the wake sends them.
    const DUE_GOAL = 1;
    const DUE_NUDGE = 2;
    const DUE_RECAP = 4;
    const DUE_STEPS = 8;
    //! The layout of one CatalogueData.SESSIONS row.
    enum {
        W_DAY,      // days from the week's start
        W_HOUR,
        W_MINUTES,
        W_AVG_X10,  // -1 when there's no heart rate
        W_SAMPLES,
        W_SPORT,
        W_DISTANCE, // metres, or -1
        W_FRESH     // 1 if no wake has handled it yet, so it can alert
    }

    function screens() as Array<[Number, String]> {
        return CatalogueData.SCREENS;
    }

    function seed(state as Number) as Void {
        // Set first: the week's record copies the goal.
        Properties.setValue("weeklyGoal", TourList.GOALS[state]);
        var demo = CatalogueData.DEMOS[state];
        if (demo != null) {
            Tour.seedDemo(demo.slice(0, 5), TourList.CLOCKS[state], demo[5] == 1, demo[6] == 1, demo[7] == 1);
        } else {
            seedPlain(state);
        }
        markAlerts(state);
    }

    function seedPlain(state as Number) as Void {
        Screens.setClock(state);
        Storage.clearValues();
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var start = Week.weekStart(Clock.today().value(), schema);
        Storage.setValue(Store.KEY_VERSION, Store.VERSION);
        Storage.setValue(Store.KEY_INSTALLED, start - 30 * DAY);
        Storage.setValue(Store.KEY_PROMPTED, 1);
        Storage.setValue(Store.KEY_MAX_HR, MAX_HR);
        Properties.setValue("maxHrOverride", MAX_HR);

        var flat = CatalogueData.STEPS[state];
        var steps = [] as Array<Number>;
        for (var i = 0; i + 1 < flat.size(); i += 2) {
            steps.add(start + flat[i] * DAY);
            steps.add(flat[i + 1]);
        }
        Storage.setValue(Store.KEY_STEPS, steps as Array<Storage.ValueType>);
        Week.stepsForTest = steps;

        var workouts = CatalogueData.SESSIONS[state];
        var rows = [] as Array<Array<Number>>;
        for (var i = 0; i < workouts.size(); i++) {
            var w = workouts[i];
            var at = workoutStart(start, w);
            var avg = w[W_AVG_X10] < 0 ? null : w[W_AVG_X10] / 10.0;
            rows.add(Rebuild.scoreRow([at, w[W_MINUTES] * 60, w[W_DISTANCE], w[W_SPORT]] as Array<Number>, avg, w[W_SAMPLES], 0));
        }
        Storage.setValue(Store.KEY_SESSIONS, rows as Array<Storage.ValueType>);

        var entries = CatalogueData.MANUAL[state];
        var manual = [] as Array<Array<Number>>;
        for (var i = 0; i < entries.size(); i++) {
            var day = start + entries[i][0] * DAY;
            manual.add([day, entries[i][1], entries[i][2], day + 19 * 3600 + i] as Array<Number>);
        }
        Storage.setValue(Store.KEY_MANUAL, manual as Array<Storage.ValueType>);

        var past = CatalogueData.PAST[state];
        if (past != null) {
            Storage.setValue(Store.KEY_WEEKS, [[start - 7 * DAY].addAll(past)] as Array<Storage.ValueType>);
        }
        Week.update();
        Celebrate.mark(start);
    }

    function workoutStart(start as Number, w as Array<Number>) as Number {
        return start + w[W_DAY] * DAY + w[W_HOUR] * 3600;
    }

    //! Marks every alert as already handled, except the ones this state is there to show.
    function markAlerts(state as Number) as Void {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var today = Clock.today().value();
        var start = Week.weekStart(today, schema);
        var due = CatalogueData.DUE[state];
        var alerts = [(due & DUE_GOAL) != 0 ? 0 : start, (due & DUE_NUDGE) != 0 ? 0 : start,
                      (due & DUE_RECAP) != 0 ? 0 : start - 7 * DAY] as Array<Number>;
        var fresh = [] as Array<Number>;
        var workouts = CatalogueData.SESSIONS[state];
        for (var i = 0; i < workouts.size(); i++) {
            if (workouts[i][W_FRESH] == 1) {
                fresh.add(workoutStart(start, workouts[i]));
            }
        }
        var rows = Store.sessions();
        for (var i = 0; i < rows.size(); i++) {
            if (fresh.indexOf(rows[i][Store.S_START]) < 0) {
                alerts.add(rows[i][Store.S_START]);
            }
        }
        Storage.setValue(Store.KEY_ALERTS, alerts as Array<Storage.ValueType>);
        // Announced up to every tier, unless the state is about a new one.
        Storage.setValue(Store.KEY_STEP_ALERT, [today, (due & DUE_STEPS) != 0 ? 0 : 1000] as Array<Storage.ValueType>);
    }

    function afterSeed(state as Number) as Void {
        var id = TourList.STATES[state];
        var data = new WeekData(0);
        var line = "DAYS," + id + "," + data.goal + "," + data.low + "," + data.high + "," + (data.unknown ? 1 : 0) + ",";
        for (var i = 0; i < data.days.size(); i++) {
            var day = data.days[i];
            if (day != null) {
                line += day[Week.D_LOW] + ":" + day[Week.D_HIGH] + ":" + day[Week.D_UNKNOWN] + ";";
            }
        }
        System.println(line);
        var past = new WeekData(1);
        if (past.exists) {
            System.println("PAST," + id + "," + past.goal + "," + past.low + "," + past.high);
        }
        // The real checks a background wake runs, in its order, with the notifications kept.
        var sent = [] as Array<String or Number>;
        StepAlert.sentForTest = sent;
        var taken = Alerts.check(false);
        StepAlert.checkAfter(false, taken);
        StepAlert.sentForTest = null;
        // Each is a body and an icon. The body's two lines go on one printed line, because
        // capture.py keeps a figure only by how its line starts.
        for (var i = 0; i + 1 < sent.size(); i += 2) {
            var body = sent[i] as String;
            var cut = body.find("\n") as Number;
            System.println("NOTIFY," + id + "," + body.substring(0, cut) + "|" + body.substring(cut + 1, null));
        }
    }

    //! The newest session waiting for an answer.
    function questionStart(data as WeekData) as Number {
        return new Checks().pending()[0][Store.S_START];
    }
}
