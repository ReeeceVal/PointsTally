import Toybox.ActivityMonitor;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! One week as the views show it: the current week from the session rows and live steps, or a
//! past week from its stored final tally (D-035). Foreground only.
class WeekData {

    //! 0 for this week, 1 for last week, and so on.
    var age as Number;
    var start as Number = 0;
    //! Per day: Week's day model for the current week; [low, low, unknown, code] for a past
    //! week, whose per-day high ends aren't kept. Null for days still to come.
    var days as Array<Array<Number>?> = [null, null, null, null, null, null, null] as Array<Array<Number>?>;
    var low as Number = 0;
    var high as Number = 0;
    var unknown as Boolean = false;
    var goal as Number = Week.DEFAULT_GOAL;
    //! Index of today, or -1 for a past week.
    var today as Number = -1;
    //! False when there is no such week stored.
    var exists as Boolean = true;
    //! Points that came from manual entries (D-034), and, for this week, the sessions waiting
    //! for an answer in this week and last (ROADMAP #029).
    var manual as Number = 0;
    var toCheck as Number = 0;

    public function initialize(age as Number) {
        self.age = age;
        if (age == 0) {
            loadCurrent();
        } else {
            loadPast(age);
        }
    }

    private function loadCurrent() as Void {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var todayStart = Clock.today().value();
        start = Week.weekStart(todayStart, schema);
        goal = Week.currentGoal();
        var rows = Store.sessions();
        var entries = Store.manual();
        var stored = Store.get(Store.KEY_STEPS);
        var steps = stored != null ? stored as Array<Number> : [] as Array<Number>;
        var live = Week.liveSteps(todayStart);
        today = (todayStart - start) / Week.DAY;
        for (var i = 0; i <= today && i < 7; i++) {
            var dayStart = start + i * Week.DAY;
            var count = i == today ? live : Week.stepsOn(steps, dayStart);
            var model = Week.day(dayStart, rows, count, entries, schema);
            days[i] = model;
            low += model[Week.D_LOW];
            high += model[Week.D_HIGH];
            unknown = unknown || model[Week.D_UNKNOWN] == 1;
            if ((model[Week.D_CODE] & 3) == Week.C_MANUAL) {
                manual += model[Week.D_LOW];
            }
        }
        try {
            toCheck = new Checks().pending().size();
        } catch (e) {
            toCheck = 0;
        }
    }

    private function loadPast(age as Number) as Void {
        var weeks = Store.weeks();
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        start = Week.weekStart(Clock.today().value(), schema) - age * 7 * Week.DAY;
        var record = null as Array<Number>?;
        for (var i = 0; i < weeks.size(); i++) {
            if (weeks[i][Store.P_WEEK_START] == start) {
                record = weeks[i];
            }
        }
        if (record == null) {
            exists = false;
            return;
        }
        goal = record[Store.P_GOAL];
        low = record[Store.P_LOW];
        high = record[Store.P_HIGH];
        unknown = record[Store.P_UNKNOWN_DAYS] > 0;
        manual = record[Store.P_MANUAL];
        manual = record[Store.P_MANUAL];
        for (var i = 0; i < 7; i++) {
            var dayLow = record[Store.P_DAYS + i];
            var code = record[Store.P_DAYS + 7 + i];
            days[i] = [dayLow, dayLow, (code & Week.F_UNKNOWN) != 0 ? 1 : 0, code] as Array<Number>;
        }
    }

    //! How many past weeks are stored, for paging.
    static function pastCount() as Number {
        return Store.weeks().size();
    }
}

//! "100", "100-200?" (a range, D-033), "50+?" (an unknown session could add to it).
function pointsText(low as Number, high as Number, unknown as Boolean) as String {
    var text = low.format("%d");
    if (high > low) {
        text += "-" + high.format("%d") + (unknown ? "+?" : "?");
    } else if (unknown) {
        text += "+?";
    }
    return text;
}

//! "Sat", "Sun", ...
function dayName(dayStart as Number) as String {
    return Gregorian.info(new Time.Moment(dayStart + Week.DAY / 2), Time.FORMAT_MEDIUM).day_of_week as String;
}

//! "27 Sep".
function dayDate(dayStart as Number) as String {
    var info = Gregorian.info(new Time.Moment(dayStart + Week.DAY / 2), Time.FORMAT_MEDIUM);
    return info.day.format("%d") + " " + info.month;
}

//! "27": the day of the month.
function dayNumber(dayStart as Number) as String {
    return Gregorian.info(new Time.Moment(dayStart + Week.DAY / 2), Time.FORMAT_SHORT).day.format("%d");
}

//! 41230 -> "41,230".
function thousands(n as Number) as String {
    if (n < 1000) {
        return n.format("%d");
    }
    return thousands(n / 1000) + "," + (n % 1000).format("%03d");
}

//! The activity's sport by name, from Activity.SPORT_*.
function sportName(sport as Number) as String {
    var names = ["Activity", "Run", "Ride", "Transition", "Cardio", "Swim", "Basketball", "Soccer",
                 "Tennis", "Football", "Training", "Walk", "XC ski", "Ski", "Snowboard", "Rowing",
                 "Mountaineering", "Hike", "Multisport", "Paddle"] as Array<String>;
    return sport >= 0 && sport < names.size() ? names[sport] : "Activity";
}

//! The kind of activity that earned a day its points, the day list's title (ROADMAP #040,
//! simplified in #047): "Steps", "Run", "Gym". The rule under it says the rest. A past day that
//! scored nothing, with no range or unknown HR still open, is "-"; today keeps "Steps" until
//! something beats it, since its row says how far the next step tier is (`day-list-tidy`).
function achievementText(model as Array<Number>, rows as Array<Array<Number>>, dayStart as Number,
                         today as Boolean) as String {
    var what = model[Week.D_CODE] & 3;
    // Same signal as ruleText's "No points", so the title and the rule underneath agree.
    if (!today && what == Week.C_NONE && model[Week.D_HIGH] == 0 && model[Week.D_UNKNOWN] == 0) {
        return "-";
    }
    if (what == Week.C_SESSION) {
        var row = countedSession(model, rows, dayStart);
        return row != null ? sportName(row[Store.S_SPORT]) : "Workout";
    }
    if (what == Week.C_MANUAL) {
        var entry = Manual.counted(dayStart, model[Week.D_LOW]);
        return entry != null ? Manual.label(entry) : "Manual";
    }
    return "Steps";
}

//! What the next step tier would do for a day: [steps still needed, the points it pays, its
//! threshold], or null when no step tier left would raise the day's low end (a 200-point
//! session already counts, or the top tier is reached). Thresholds come from PointsConfig.
function nextStepTier(steps as Number, dayLow as Number, schema as Schema) as Array<Number>? {
    if (steps < 0) {
        return null;
    }
    var best = null as StepTier?;
    for (var i = 0; i < schema.stepTiers.size(); i++) {
        var tier = schema.stepTiers[i];
        if (tier.minSteps > steps && tier.points > dayLow && (best == null || tier.minSteps < best.minSteps)) {
            best = tier;
        }
    }
    return best != null ? [best.minSteps - steps, best.points, best.minSteps] as Array<Number> : null;
}

//! The rule that earned a day its points, for the day list (ROADMAP #038): "10k+ steps",
//! "30min+, 60% HR", "Speed", "Gym". The day view keeps the measured figures.
function ruleText(model as Array<Number>, rows as Array<Array<Number>>, dayStart as Number) as String {
    var what = model[Week.D_CODE] & 3;
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    if (what == Week.C_SESSION) {
        var row = countedSession(model, rows, dayStart);
        return row != null ? sessionRule(row, schema) : "Workout";
    }
    if (what == Week.C_MANUAL) {
        var entry = Manual.counted(dayStart, model[Week.D_LOW]);
        return entry != null ? Manual.label(entry) : "Manual";
    }
    if (what == Week.C_STEPS) {
        return stepRule(model[Week.D_LOW], schema);
    }
    return "No points";
}

//! "10k+ steps": the step tier worth `points`.
function stepRule(points as Number, schema as Schema) as String {
    for (var i = 0; i < schema.stepTiers.size(); i++) {
        var tier = schema.stepTiers[i];
        if (tier.points == points) {
            var k = tier.minSteps / 1000;
            return (k * 1000 == tier.minSteps ? k.format("%d") + "k" : thousands(tier.minSteps)) + "+ steps";
        }
    }
    return "Steps";
}

//! The rule a session's low end meets, with "?" while it's a range (D-033). Speed when the
//! speed tier pays the low end. Otherwise the HR tier worth the low end, among those whose
//! minutes the session meets, with the lowest HR %: whichever tier scored it needed at least
//! that HR %, so the label is true without knowing the heart rate. A low end of 0 names the
//! minutes of the tier its high end could reach: "30min+, HR?".
function sessionRule(row as Array<Number>, schema as Schema) as String {
    var low = row[Store.S_LOW];
    var high = row[Store.S_HIGH];
    var doubt = high > low || row[Store.S_HR_SOURCE] == Store.HR_NONE ? "?" : "";
    if (low > 0 && Classifier.speedPoints(Confirm.session(row), schema) == low) {
        return "Speed" + doubt;
    }
    var minutes = row[Store.S_DURATION] / 60;
    var tier = hrRule(low > 0 ? low : high, minutes, schema);
    if (tier == null) {
        return "Workout" + doubt;
    }
    var text = tier.minMinutes.format("%d") + "min+, ";
    return low > 0 ? text + tier.minHrPct.format("%d") + "% HR" + doubt : text + "HR?";
}

//! The HR tier worth exactly `points` that `minutes` meets, with the lowest HR %, or null.
function hrRule(points as Number, minutes as Number, schema as Schema) as Tier? {
    var best = null as Tier?;
    for (var i = 0; i < schema.tiers.size(); i++) {
        var tier = schema.tiers[i];
        if (tier.points == points && minutes >= tier.minMinutes && (best == null || tier.minHrPct < best.minHrPct)) {
            best = tier;
        }
    }
    return best;
}

//! The session that earned the day its low end (the first, if several tie).
function countedSession(model as Array<Number>, rows as Array<Array<Number>>, dayStart as Number) as Array<Number>? {
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    for (var i = 0; i < rows.size(); i++) {
        var at = Week.sessionDay(rows[i], schema);
        if (at >= dayStart && at < dayStart + Week.DAY && rows[i][Store.S_LOW] == model[Week.D_LOW]) {
            return rows[i];
        }
    }
    return null;
}
