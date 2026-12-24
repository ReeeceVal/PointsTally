import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// Tests for Weekly Points' own code (weekly-app); the rules' tests are in shared/test.

//! An activity-list reply cut to the fields around the ones read, in Garmin's order.
(:test)
const RUN_REPLY = "[{\"activityId\":1,\"activityName\":\"A \\\"duration\\\" run\",\"activityType\":{\"typeId\":18,"
    + "\"typeKey\":\"treadmill_running\",\"parentTypeId\":1},\"eventType\":{\"typeId\":9,\"typeKey\":\"uncategorized\"},"
    + "\"distance\":5012.34,\"duration\":1805.5,\"elapsedDuration\":2100.2,\"averageHR\":149.0,"
    + "\"beginTimestamp\":1798000000000,\"minElevation\":null}]";

(:test)
function reply_readsAnActivity(logger as Logger) as Boolean {
    var row = Reply.activity(RUN_REPLY) as Array;
    logger.debug(row.toString());
    return (row[Data.A_START] as Number) == 1798000000 && (row[Data.A_ELAPSED] as Number) == 2100 && (row[Data.A_TIMER] as Number) == 1805
        && (row[Data.A_DISTANCE] as Number) == 5012 && (row[Data.A_SPORT] as Number) == Activity.SPORT_RUNNING
        && (row[Data.A_AVG] as Number) == 149 && (row[Data.A_NAME] as String).equals("Treadmill running");
}

(:test)
function reply_missingFieldsAreUnknown(logger as Logger) as Boolean {
    var row = Reply.activity("[{\"beginTimestamp\":1798000000000,\"duration\":60.0,\"averageHR\":null}]") as Array;
    return (row[Data.A_AVG] as Number) == -1 && (row[Data.A_ELAPSED] as Number) == 60 && (row[Data.A_SPORT] as Number) == -1
        && (row[Data.A_NAME] as String).equals("Workout");
}

(:test)
function reply_emptyListIsTheEndButAnErrorIsNot(logger as Logger) as Boolean {
    if (Reply.activity("[]") != null) {
        return false;
    }
    try {
        Reply.activity("{\"message\":\"Too many requests\"}");
    } catch (e) {
        return true;
    }
    return false;
}

(:test)
function reply_readsStepsByDate(logger as Logger) as Boolean {
    var days = ["2026-12-19", "2026-12-20", "2026-12-21"] as Array<String>;
    var steps = Reply.steps("[{\"calendarDate\":\"2026-12-21\",\"totalSteps\":7204,\"stepGoal\":8000},"
        + "{\"totalSteps\":null,\"calendarDate\":\"2026-12-20\"},{\"calendarDate\":\"2026-12-19\",\"totalSteps\": 12001}]", days);
    logger.debug(steps.toString());
    return steps[0] == 12001 && steps[1] == -1 && steps[2] == 7204;
}

(:test)
function reply_stepsInAnotherShapeThrow(logger as Logger) as Boolean {
    try {
        Reply.steps("[{\"date\":\"2026-12-19\",\"steps\":100}]", ["2026-12-19"] as Array<String>);
    } catch (e) {
        return true;
    }
    return false;
}

//! Some of Garmin's stats put the figures in an object of their own.
(:test)
function reply_readsNestedSteps(logger as Logger) as Boolean {
    var days = ["2026-12-19", "2026-12-20"] as Array<String>;
    var steps = Reply.steps("[{\"calendarDate\":\"2026-12-19\",\"values\":{\"totalSteps\":812,\"stepGoal\":9000}},"
        + "{\"calendarDate\":\"2026-12-20\",\"values\":{\"totalSteps\":900}}]", days);
    return steps[0] == 812 && steps[1] == 900;
}

//! 45 minutes from 10:00 on `day`, at `avg`. (:debug), as (:test) would run it as a test.
(:debug)
function workoutOn(day as Number, avg as Number) as Array {
    return [day + 36000, 2700, 2700, 0, -1, avg, "Strength training"] as Array;
}

(:test)
function tally_bestOfTheDayCounts(logger as Logger) as Boolean {
    var schema = Tally.schema();
    var start = Tally.weekStart(Time.today().value(), schema);
    var none = [] as Array;
    var workout = Tally.points(workoutOn(start, 180), schema);
    var steps = [start - 7 * Tally.DAY, -1, -1, -1, -1, -1, -1, -1, 10500] as Array;
    var stepPoints = Classifier.stepPoints(10500, schema);
    var stepsOnly = Tally.day(start, none, steps, none, schema);
    var both = Tally.day(start, [workoutOn(start, 180)] as Array, steps, none, schema);
    var manual = Tally.day(start, [workoutOn(start, 180)] as Array, steps, [[start, 300]] as Array, schema);
    logger.debug("workout " + workout + ", steps " + stepPoints + ", both " + both);
    return stepPoints > 0 && workout > stepPoints
        && stepsOnly[Tally.D_POINTS] == stepPoints && stepsOnly[Tally.D_WHAT] == Tally.C_STEPS && stepsOnly[Tally.D_STEPS] == 10500
        && both[Tally.D_POINTS] == workout && both[Tally.D_WHAT] == Tally.C_WORKOUT && both[Tally.D_ROW] == 0
        && manual[Tally.D_POINTS] == 300 && manual[Tally.D_WHAT] == (workout == 300 ? Tally.C_WORKOUT : Tally.C_MANUAL);
}

(:test)
function tally_aWorkoutPastMidnightCountsOnTheNextDay(logger as Logger) as Boolean {
    var schema = Tally.schema();
    var day = Tally.weekStart(Time.today().value(), schema);
    var acts = [[day + Tally.DAY - 600, 2700, 2700, 0, -1, 180, "Walking"]] as Array;
    var none = [] as Array;
    return Tally.day(day, acts, none, none, schema)[Tally.D_POINTS] == 0
        && Tally.day(day + Tally.DAY, acts, none, none, schema)[Tally.D_POINTS] > 0;
}

(:test)
function sync_wholeListDropsDeletedWorkouts(logger as Logger) as Boolean {
    var old = [workoutOn(1000000, 100), workoutOn(2000000, 100)] as Array;
    var fresh = [workoutOn(3000000, 120), workoutOn(2000000, 130)] as Array;
    var part = Sync.merged(old, fresh, 0, false);
    var whole = Sync.merged(old, fresh, 0, true);
    return part.size() == 3 && ((part[0] as Array)[Data.A_START] as Number) == 1036000 && ((part[1] as Array)[Data.A_AVG] as Number) == 130
        && whole.size() == 2 && ((whole[0] as Array)[Data.A_START] as Number) == 2036000
        && Sync.merged(old, fresh, 2500000, false).size() == 1;
}

(:test)
function alert_namesWhatEarnedThePoints(logger as Logger) as Boolean {
    var before = [[0, 0, -1, -1], [50, Tally.C_STEPS, 5100, -1]] as Array<Array<Number> >;
    var workout = [[0, 0, -1, -1], [200, Tally.C_WORKOUT, 5100, 0]] as Array<Array<Number> >;
    var steps = [[0, 0, -1, -1], [100, Tally.C_STEPS, 10020, -1]] as Array<Array<Number> >;
    var acts = [workoutOn(0, 150)] as Array;
    return "+150 points\nStrength training, 45 min".equals(Alert.earned(before, workout, acts))
        && "+50 points\n10020 steps".equals(Alert.earned(before, steps, acts))
        && Alert.earned(before, before, acts) == null;
}

(:test)
function manual_oneEntryADay(logger as Logger) as Boolean {
    var entries = ManualInput.with([[100, 50], [200, 100]] as Array, 200, 300, 0);
    return entries.size() == 2 && Tally.manualOn(entries, 200) == 300
        && ManualInput.with(entries, 200, 0, 0).size() == 1 && ManualInput.with(entries, 300, 50, 150).size() == 2;
}

(:test)
function glance_aNewWeekStartsAtZero(logger as Logger) as Boolean {
    var stored = [0, 450, 100, 5 * 86400] as Array;
    var today = WeeklyGlance.figures(stored, 5 * 86400);
    var tomorrow = WeeklyGlance.figures(stored, 6 * 86400);
    return today[0] == 450 && today[1] == 100 && tomorrow[0] == 450 && tomorrow[1] == 0
        && WeeklyGlance.figures(stored, 7 * 86400)[0] == 0 && WeeklyGlance.figures([] as Array, 0)[0] == 0;
}

(:test)
function data_saysWhatIsWrongOrHowOld(logger as Logger) as Boolean {
    var was = Properties.getValue("apiKey");
    var synced = Application.Storage.getValue(Data.KEY_SYNCED);
    Properties.setValue("apiKey", " \n");
    var noKey = Data.status();
    Properties.setValue("apiKey", " abc\n");
    var trimmed = "abc".equals(Data.key());
    Data.put(Data.KEY_REFUSED, ["abc".hashCode(), 0] as Array<Application.Storage.ValueType>);
    var refused = Data.status();
    Properties.setValue("apiKey", "new");
    var cleared = !Data.refused();
    Application.Storage.deleteValue(Data.KEY_REFUSED);
    Properties.setValue("apiKey", was as String);
    if (synced != null) {
        Application.Storage.setValue(Data.KEY_SYNCED, synced);
    }
    return noKey.equals("No Garmin key") && trimmed && refused.equals("Key not accepted") && cleared
        && Data.ago(30).equals("just now") && Data.ago(7300).equals("2 h ago") && Data.ago(86400).equals("1 d ago");
}

(:test)
function data_logKeepsOneLineForRepeatedMisses(logger as Logger) as Boolean {
    var lines = Data.logged([] as Array, 1, "SYNC,wake,ok,200,1,4,35000");
    lines = Data.logged(lines, 2, "SYNC,wake,nophone,0,0,4,35000");
    lines = Data.logged(lines, 3, "SYNC,wake,nophone,0,0,4,35100");
    lines = Data.logged(lines, 4, "SYNC,wake,ok,200,1,4,35000");
    lines = Data.logged(lines, 5, "SYNC,wake,ok,200,1,4,35000");
    logger.debug(lines.toString());
    var full = lines;
    for (var i = 0; i < Data.LOG_LINES; i++) {
        full = Data.logged(full, i, "WEEK," + i);
    }
    return lines.size() >= 4 && full.size() == Data.LOG_LINES && "2,SYNC,wake,nophone,0,0,4,35000".equals(lines[1] as String);
}

(:test)
function sync_anyRefusalBlamesTheKeyButNotABusyServer(logger as Logger) as Boolean {
    return Sync.refuses(401) && Sync.refuses(403) && Sync.refuses(404)
        && !Sync.refuses(200) && !Sync.refuses(429) && !Sync.refuses(500) && !Sync.refuses(-104);
}
