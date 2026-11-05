import Toybox.Activity;
import Toybox.Lang;
import Toybox.Test;

// The day list's rule labels (ROADMAP #038): the rule a day's points came from, never the
// measured figure, and always a rule the session actually meets.

//! A session row as Rebuild.scoreRow stores it.
function dayListRow(minutes as Number, distance as Number, sport as Number, low as Number, high as Number,
                    source as Number) as Array<Number> {
    return [0, minutes * 60, distance, sport, 1300, minutes, low, low, high, source,
            high > low ? Store.FLAG_TENTATIVE : 0, 0] as Array<Number>;
}

function dayListSchema() as Schema {
    return PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
}

(:test)
function dayList_stepsNameTheirTier(logger as Logger) as Boolean {
    var schema = dayListSchema();
    Test.assertEqual(stepRule(50, schema), "5k+ steps");
    Test.assertEqual(stepRule(100, schema), "10k+ steps");
    return true;
}

(:test)
function dayList_hrSessionNamesItsTier(logger as Logger) as Boolean {
    var schema = dayListSchema();
    var walk = dayListRow(45, -1, Activity.SPORT_WALKING, 100, 100, Store.HR_REBUILT);
    Test.assertEqual(sessionRule(walk, schema), "30min+, 60% HR");
    // 15 minutes can only have scored 100 at 70%.
    var short = dayListRow(20, -1, Activity.SPORT_WALKING, 100, 100, Store.HR_CONFIRMED);
    Test.assertEqual(sessionRule(short, schema), "15min+, 70% HR");
    return true;
}

(:test)
function dayList_severalTiersNameTheLowestHr(logger as Logger) as Boolean {
    var schema = dayListSchema();
    // 300 at 95 minutes: 90min/60%, 60min/70% and 30min/80% all pay it; 60% is always true.
    var long = dayListRow(95, -1, Activity.SPORT_WALKING, 300, 300, Store.HR_REBUILT);
    Test.assertEqual(sessionRule(long, schema), "90min+, 60% HR");
    // At 35 minutes only 80% pays 300.
    var hard = dayListRow(35, -1, Activity.SPORT_TRAINING, 300, 300, Store.HR_REBUILT);
    Test.assertEqual(sessionRule(hard, schema), "30min+, 80% HR");
    return true;
}

(:test)
function dayList_speedSessionSaysSpeed(logger as Logger) as Boolean {
    var schema = dayListSchema();
    // 35 min, 4,083 m: 7 km/h, a speed run.
    var run = dayListRow(35, 4083, Activity.SPORT_RUNNING, 100, 100, Store.HR_REBUILT);
    Test.assertEqual(sessionRule(run, schema), "Speed");
    // The same pace walking isn't a speed sport.
    var walk = dayListRow(35, 4083, Activity.SPORT_WALKING, 100, 100, Store.HR_REBUILT);
    Test.assertEqual(sessionRule(walk, schema), "30min+, 60% HR");
    return true;
}

(:test)
function dayList_tentativeSessionsAreMarked(logger as Logger) as Boolean {
    var schema = dayListSchema();
    var range = dayListRow(45, -1, Activity.SPORT_WALKING, 100, 200, Store.HR_REBUILT);
    Test.assertEqual(sessionRule(range, schema), "30min+, 60% HR?");
    var zero = dayListRow(45, -1, Activity.SPORT_WALKING, 0, 100, Store.HR_REBUILT);
    Test.assertEqual(sessionRule(zero, schema), "30min+, HR?");
    return true;
}

// The achievement log (ROADMAP #040): the title names the kind of activity that earned the day
// (#047), and today's row says how far the next step tier is, only when it would raise the day.

//! A day model as Week.day returns it.
function dayListModel(low as Number, code as Number, steps as Number) as Array<Number> {
    return [low, low, 0, code, 0, 0, steps, 0, 0] as Array<Number>;
}

(:test)
function dayList_titleIsTheKindOfActivity(logger as Logger) as Boolean {
    var run = dayListRow(42, -1, Activity.SPORT_RUNNING, 100, 100, Store.HR_REBUILT);
    var rows = [run] as Array<Array<Number>>;
    Test.assertEqual(achievementText(dayListModel(100, Week.C_SESSION, 3410), rows, 0, false), "Run");
    Test.assertEqual(achievementText(dayListModel(100, Week.C_STEPS, 11240), rows, 0, false), "Steps");
    // A past day with no points is a dash (`day-list-tidy`); today still says steps.
    Test.assertEqual(achievementText(dayListModel(0, Week.C_NONE, 3410), rows, 0, false), "-");
    Test.assertEqual(achievementText(dayListModel(0, Week.C_NONE, -1), rows, 0, false), "-");
    Test.assertEqual(achievementText(dayListModel(0, Week.C_NONE, 3410), rows, 0, true), "Steps");
    // A range still open is not a dash: it may yet pay.
    var open = dayListModel(0, Week.C_NONE | Week.F_TENTATIVE, 3410);
    open[Week.D_HIGH] = 100;
    Test.assertEqual(achievementText(open, rows, 0, false), "Steps");
    // Nor is a session with unknown HR: it shows as +?.
    var unknown = dayListModel(0, Week.C_NONE | Week.F_UNKNOWN, 3410);
    unknown[Week.D_UNKNOWN] = 1;
    Test.assertEqual(achievementText(unknown, rows, 0, false), "Steps");
    return true;
}

(:test)
function dayList_nextStepTierOnlyWhenItRaisesTheDay(logger as Logger) as Boolean {
    var schema = dayListSchema();
    var hint = nextStepTier(7102, 50, schema) as Array<Number>;
    Test.assertEqual(hint[0], 2898);
    Test.assertEqual(hint[1], 100);
    Test.assertEqual(hint[2], 10000);
    // Under the first tier, the first tier is next.
    var first = nextStepTier(3410, 0, schema) as Array<Number>;
    Test.assertEqual(first[0], 1590);
    Test.assertEqual(first[1], 50);
    // A 100-point session already counts: 5k pays less, 10k pays the same, so no hint.
    Test.assert(nextStepTier(3410, 100, schema) == null);
    // The top tier is reached, or the steps aren't known.
    Test.assert(nextStepTier(11240, 100, schema) == null);
    Test.assert(nextStepTier(-1, 0, schema) == null);
    return true;
}
