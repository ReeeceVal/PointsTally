import Toybox.Activity;
import Toybox.Application;
import Toybox.Background;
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
    var week = Tally.weekStart(Time.today().value(), Tally.schema());
    var before = [[0, 0, -1, -1], [50, Tally.C_STEPS, 5100, -1]] as Array<Array<Number> >;
    var workout = [[0, 0, -1, -1], [200, Tally.C_WORKOUT, 5100, 0]] as Array<Array<Number> >;
    var steps = [[0, 0, -1, -1], [100, Tally.C_STEPS, 10020, -1]] as Array<Array<Number> >;
    var acts = [workoutOn(0, 150)] as Array;
    // The week starts on a Saturday, so the second day is a Sunday.
    var sunday = Alert.earned(before, steps, acts, 0, week);
    logger.debug("" + sunday);
    return Alert.workout(acts[0] as Array).equals(Alert.earned(before, workout, acts, 0, week))
        && "Sun: 10,020 steps\n100 points".equals(sunday)
        && Alert.earned(before, before, acts, 0, week) == null
        && Alert.earned(before, steps, acts, 1, week) == null;  // today's steps are steps()'s
}

(:test)
function alert_aWorkoutShowsWhatItsPointsRestOn(logger as Logger) as Boolean {
    Estimate.answered = [] as Array<Array<Number> >;
    var act = workoutOn(Time.today().value(), 180);
    var result = Tally.result(act, Tally.schema());
    var worth = result.points;
    var heart = "\n180 bpm (" + result.tierPct.toNumber() + "%)";
    var plain = Alert.workout(act);
    var start = act[Data.A_START] as Number;
    Estimate.answered = [[start, worth + 100, start]] as Array<Array<Number> >;
    var lower = Alert.workout(act);
    Estimate.answered = [[start, worth - 50, start]] as Array<Array<Number> >;
    var higher = Alert.workout(act);
    // An estimate of nothing was never told, so it isn't corrected.
    Estimate.answered = [[start, 0, start]] as Array<Array<Number> >;
    var untold = Alert.workout(act);
    Estimate.answered = [] as Array<Array<Number> >;
    var guess = Alert.workout(Estimate.rowOf(runAt(start), 45, 45 * 178));
    logger.debug(plain + " / " + lower + " / " + guess);
    var garmins = ("45 min: " + worth + " pts" + heart).equals(plain) && plain.equals(untold);
    var corrected = ("Corrected lower\n" + plain).equals(lower) && ("Corrected higher\n" + plain).equals(higher);
    // Garmin's 180 bpm again: 178 and the 2 the samples read low.
    var estimated = guess.find("45 min: est. ") == 0 && guess.find(heart) != null;
    return worth > 50 && garmins && corrected && estimated;
}

(:test)
function alert_aLossNamesTheWorkoutThatCounted(logger as Logger) as Boolean {
    var schema = Tally.schema();
    var week = Tally.weekStart(Time.today().value(), schema);
    var other = workoutOn(week, 60);
    var counted = workoutOn(week + 7200, 180);
    var acts = [other, counted] as Array;
    var worth = Tally.points(counted, schema);
    var before = [[worth + 100, Tally.C_ESTIMATE, -1, 1]] as Array<Array<Number> >;
    var after = [[worth, Tally.C_WORKOUT, -1, 1]] as Array<Array<Number> >;
    var first = [other[Data.A_START] as Number, 50, week + 40000] as Array<Number>;
    Estimate.answered = [first, [counted[Data.A_START] as Number, worth + 100, week + 47000]] as Array<Array<Number> >;
    var lower = Alert.lost(before, after, acts, week);
    // Only one that settle() dropped as deleted is called removed.
    Estimate.answered = [first, [0, worth + 100, week + 47000]] as Array<Array<Number> >;
    var gone = Alert.lost(before, after, acts, week);
    Estimate.answered = [] as Array<Array<Number> >;
    var unknown = Alert.lost(before, after, acts, week);
    logger.debug("" + lower + " / " + gone + " / " + unknown);
    return lower != null && lower.find("Corrected lower\n45 min: " + worth + " pts\n180 bpm") == 0
        && "Workout removed".equals(gone) && "Points corrected".equals(unknown);
}

//! Storage and settings the alert tests write, emptied before and after each.
(:debug)
function clearAlerts() as Void {
    var keys = [Data.KEY_TOLD, Data.KEY_ALERT_LOG, Data.KEY_ACTS, Data.KEY_STEPS, Data.KEY_MANUAL, Data.KEY_GOAL_WEEK,
        Data.KEY_GLANCE, Estimate.KEY_ROWS, Wakes.KEY_LEFT] as Array<String>;
    for (var i = 0; i < keys.size(); i++) {
        Application.Storage.deleteValue(keys[i]);
    }
    Live.stepsForTest = null;
    Estimate.entryForTest = null;
    Estimate.answered = [] as Array<Array<Number> >;
}

//! 45 minutes' running at 6 km/h from `start`: 100 points without a heart rate.
(:debug)
function runAt(start as Number) as Array<Number> {
    return [start, 2700, 4500, Activity.SPORT_RUNNING] as Array<Number>;
}

(:test)
function alert_aStepTierIsToldOnce(logger as Logger) as Boolean {
    clearAlerts();
    var today = Time.today().value();
    var first = Alert.steps(today, 5009);           // an update of the app: marked, not told
    Data.put(Data.KEY_TOLD, [today - Tally.DAY, 100] as Array<Application.Storage.ValueType>);
    var early = Alert.steps(today, 4990);
    var five = Alert.steps(today, 5009);
    var again = Alert.newTier(9000) || Alert.steps(today, 9000) != null;
    var ten = Alert.steps(today, 10007);
    clearAlerts();
    logger.debug("" + five + " / " + ten);
    return first == null && early == null && !again && "Steps: 50 points".equals(five)
        && "Steps: 100 points".equals(ten);
}

(:test)
function alert_aStepTierThatAddsNothingIsQuiet(logger as Logger) as Boolean {
    clearAlerts();
    var today = Time.today().value();
    Data.put(Data.KEY_TOLD, [today, 0] as Array<Application.Storage.ValueType>);
    Data.put(Data.KEY_MANUAL, [[today, 100]] as Array<Application.Storage.ValueType>);
    var quiet = Alert.steps(today, 10007) == null && !Alert.newTier(10007);
    clearAlerts();
    return quiet;
}

(:test)
function live_watchStepsLeadUntilGarminHasThem(logger as Logger) as Boolean {
    clearAlerts();
    var today = Time.today().value();
    var start = Tally.weekStart(today, Tally.schema());
    var index = (today - start + Tally.DAY / 2) / Tally.DAY;
    Live.stepsForTest = [5009, 10010] as Array<Number>;
    var none = Tally.week(start)[index][Tally.D_STEPS];
    var older = Live.on(Live.days(today), today - 2 * Tally.DAY);
    var yesterday = Live.on(Live.days(today), today - Tally.DAY);
    var steps = [today] as Array;
    for (var i = 0; i < 14; i++) {
        steps.add(5200);
    }
    Data.put(Data.KEY_STEPS, steps as Array<Application.Storage.ValueType>);
    var garmin = Tally.week(start)[index][Tally.D_STEPS];
    clearAlerts();
    return none == 5009 && older == -1 && yesterday == 10010 && garmin == 5200;
}

(:test)
function estimate_countsUntilGarminAnswers(logger as Logger) as Boolean {
    clearAlerts();
    Live.stepsForTest = [0, 0] as Array<Number>;
    var today = Time.today().value();
    var start = Tally.weekStart(today, Tally.schema());
    var index = (today - start + Tally.DAY / 2) / Tally.DAY;
    var before = Tally.week(start);
    var at = today + 3600;
    Estimate.entryForTest = runAt(at);
    var row = Estimate.add(at + 2710);
    var twice = Estimate.add(at + 2720);
    var after = Tally.update();
    var said = Alert.earned(before, after, Tally.activities(), index, start);
    var glance = Data.list(Data.KEY_GLANCE);
    // Garmin's own row for the same run, 20 seconds apart, too short to score.
    var real = [at + 20, 1200, 1200, 2000, Activity.SPORT_RUNNING, -1, "Running"] as Array;
    Data.put(Data.KEY_ACTS, [real] as Array<Application.Storage.ValueType>);
    Estimate.settle([real] as Array, true, at + 4000);
    var settled = Tally.week(start);
    var less = Alert.lost(after, settled, Tally.activities(), start);
    var left = Data.list(Estimate.KEY_ROWS).size();
    var lines = Data.list(Data.KEY_ALERT_LOG).size();
    var day = after[index];
    logger.debug(day.toString() + " " + said + " " + less + " " + glance.toString());
    clearAlerts();
    // One thing at a time: one long condition ran the compiler out of memory.
    var stored = row != null && twice == null;
    var counted = day[Tally.D_POINTS] == 100 && day[Tally.D_FACTS] == 0 && day[Tally.D_WHAT] == Tally.C_ESTIMATE;
    var drawn = (glance[Data.G_TOTAL] as Number) == 100 && (glance[Data.G_GUESS] as Number) == 100;
    var told = "45 min: est. 100 pts".equals(said) && "Corrected lower\n20 min: 0 pts".equals(less);
    var answered = settled[index][Tally.D_POINTS] == 0 && left == 0 && lines == 3;
    return stored && counted && drawn && told && answered;
}

(:test)
function estimate_goalWaitsForGarmin(logger as Logger) as Boolean {
    clearAlerts();
    Live.stepsForTest = [0, 0] as Array<Number>;
    var was = Properties.getValue("weeklyGoal");
    Properties.setValue("weeklyGoal", 100);
    var at = Time.today().value() + 3600;
    Estimate.entryForTest = runAt(at);
    Estimate.add(at + 2710);
    var days = Tally.update();
    Alert.check(days, days, true);
    var early = Data.number(Data.KEY_GOAL_WEEK, 0);
    Data.put(Data.KEY_ACTS, [[at, 2700, 2700, 4500, Activity.SPORT_RUNNING, -1, "Running"]] as Array<Application.Storage.ValueType>);
    days = Tally.update();
    Alert.check(days, days, true);
    var reached = Data.number(Data.KEY_GOAL_WEEK, 0);
    Properties.setValue("weeklyGoal", was as Number);
    clearAlerts();
    return early == 0 && reached > 0;
}

(:test)
function estimate_addsToAReadAverageAndDistrustsAFew(logger as Logger) as Boolean {
    var entry = [1000000, 1800, 0, -1] as Array<Number>;
    return (Estimate.rowOf(entry, 30, 30 * 120)[Data.A_AVG] as Number) == 120 + Estimate.ADD_BPM
        && (Estimate.rowOf(entry, 23, 23 * 120)[Data.A_AVG] as Number) == -1
        && (Estimate.rowOf(entry, 0, 0)[Data.A_AVG] as Number) == -1;
}

(:test)
function estimate_oldOrDeletedWorkoutsGo(logger as Logger) as Boolean {
    clearAlerts();
    var now = Time.today().value() + 36000;
    Estimate.entryForTest = runAt(now - 6 * 3600);
    var old = Estimate.add(now);
    Estimate.entryForTest = runAt(now - 3000);
    Estimate.add(now);
    // The first complete list without it comes 9 hours later, as the phone returns.
    Estimate.settle([] as Array, true, now + 9 * 3600);
    var kept = Data.list(Estimate.KEY_ROWS).size();
    Estimate.settle([] as Array, false, now + 16 * 3600);
    var part = Data.list(Estimate.KEY_ROWS).size();
    Estimate.settle([] as Array, true, now + 16 * 3600);
    var gone = Data.list(Estimate.KEY_ROWS).size();
    clearAlerts();
    return old == null && kept == 1 && part == 1 && gone == 0;
}

(:test)
function estimate_aWeekWithoutThePhoneKeepsThemAll(logger as Logger) as Boolean {
    clearAlerts();
    var now = Time.today().value() + 36000;
    for (var i = 9; i >= 0; i--) {
        Estimate.entryForTest = runAt(now - i * Tally.DAY - 3000);
        Estimate.add(now - i * Tally.DAY);
    }
    var kept = Data.list(Estimate.KEY_ROWS).size();
    Estimate.entryForTest = runAt(now + 10 * Tally.DAY - 3000);
    Estimate.add(now + 10 * Tally.DAY);
    var later = Data.list(Estimate.KEY_ROWS).size();
    clearAlerts();
    logger.debug(kept + " " + later);
    return kept == 10 && later == 6;
}

(:test)
function wakes_soonOnesRunOut(logger as Logger) as Boolean {
    clearAlerts();
    Data.put(Wakes.KEY_LEFT, Wakes.SOON_WAKES);
    var counted = 0;
    while (Data.number(Wakes.KEY_LEFT, 0) > 0 && counted < 9) {
        Wakes.count();
        counted++;
    }
    var set = Background.getTemporalEventRegisteredTime();
    clearAlerts();
    return counted == Wakes.SOON_WAKES && set instanceof Time.Duration && set.value() == Wakes.USUAL_MINUTES * 60;
}

(:test)
function manual_oneEntryADay(logger as Logger) as Boolean {
    var a = 100 * 86400;
    var b = 101 * 86400;
    var entries = ManualInput.with([[a, 50], [b, 100]] as Array, b, 300, 0);
    // The last drops the entry from before `b`.
    return entries.size() == 2 && Tally.manualOn(entries, b) == 300
        && ManualInput.with(entries, b, 0, 0).size() == 1 && ManualInput.with(entries, b + 86400, 50, b).size() == 2;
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

// Sleep. Every figure here is made up.

//! A night as Garmin sends one, cut to the fields around the ones read.
(:debug)
function nightReply(day as String, start as String, sleep as String, rem as String) as String {
    return "{\"id\":1,\"userProfilePK\":2,\"calendarDate\":" + day + ",\"sleepTimeSeconds\":" + sleep
        + ",\"napTimeSeconds\":900,\"sleepStartTimestampGMT\":1,\"sleepStartTimestampLocal\":" + start
        + ",\"unmeasurableSleepSeconds\":60,\"deepSleepSeconds\":3600,\"lightSleepSeconds\":9,\"remSleepSeconds\":" + rem
        + ",\"sleepNeed\":{\"calendarDate\":\"2020-01-01\"}}";
}

(:test)
function reply_readsNightsAndSkipsEmptyOnes(logger as Logger) as Boolean {
    // Starts of 22:30 on the 19th and 00:30 on the 21st, as UTC.
    var rows = Reply.nights("[" + nightReply("\"2026-12-20\"", "1797719400000", "27000", "5400") + ","
        + nightReply("null", "null", "null", "null") + "," + nightReply("\"2026-12-21\"", "1797813000000", "21600", "null") + "]");
    logger.debug(rows.toString());
    var a = rows[0] as Array<Number>;
    var b = rows[1] as Array<Number>;
    return rows.size() == 2 && Nights.key(a[Nights.N_DAY]).equals("2026-12-20") && a[Nights.N_BED] == 81000
        && a[Nights.N_SLEEP] == 27060 && a[Nights.N_REM] == 5400 && a[Nights.N_DEEP] == 3600
        && Nights.key(b[Nights.N_DAY]).equals("2026-12-21") && b[Nights.N_BED] == 88200 && b[Nights.N_REM] == 0
        && Reply.nights("[]").size() == 0;
}

(:test)
function reply_nightsInAnotherShapeThrow(logger as Logger) as Boolean {
    try {
        Reply.nights("{\"message\":\"Forbidden\"}");
    } catch (e) {
        return true;
    }
    return false;
}

(:test)
function nights_weeksStartOnSaturday(logger as Logger) as Boolean {
    var sat = Nights.number(2026, 12, 19);
    return Nights.week(sat) == sat && Nights.week(sat + 6) == sat && Nights.week(sat - 1) == sat - 7
        && Nights.fromKey("2026-12-19") == sat && Nights.fromKey(null) == null;
}

(:test)
function nights_appAsksForEverythingOnceThenTheLastWeek(logger as Logger) as Boolean {
    var today = Nights.number(2026, 12, 24);
    var need = Nights.needFrom(today);
    return need == today - 5 - 42
        && Nights.askFrom([] as Array, today) == need
        && Nights.askFrom([need, today - 1] as Array, today) == today - 6
        && Nights.askFrom([need, today - 20] as Array, today) == today - 21
        && Nights.askFrom([need + 1, today] as Array, today) == need;
}

(:test)
function nights_backgroundAsksOnlyForMissingNights(logger as Logger) as Boolean {
    var today = 1000;
    var rows = [[995, 0, 1, 1, 1], [998, 0, 1, 1, 1]] as Array;
    var cover = [900, 999] as Array;
    return Nights.nextMissing(rows, [] as Array, 0, today, false) == null
        // 996 was asked for and had none; 999 may still sync.
        && Nights.nextMissing(rows, cover, 0, today, false) == 999
        && Nights.nextMissing(rows, cover, 1000, today, false) == 1000
        && Nights.nextMissing(rows, cover, 1001, today, false) == null
        && Nights.nextMissing(rows, [900, 995] as Array, 0, today, false) == 996;
}

(:test)
function nights_coverNeverSpansAGap(logger as Logger) as Boolean {
    var next = Nights.covered([900, 995] as Array, 996, 996, 900);
    var gap = Nights.covered([900, 995] as Array, 999, 999, 900);
    var first = Nights.covered([] as Array, 900, 906, 900);
    var old = Nights.covered([950, 995] as Array, 900, 906, 900);
    return next[1] == 996 && gap[1] == 995 && first[0] == 900 && first[1] == 906 && old[0] == 900 && old[1] == 906;
}

(:test)
function nights_freshDaysReplaceAndOldOnesGo(logger as Logger) as Boolean {
    var rows = Nights.merged([[10, 1, 1, 1, 1], [20, 1, 1, 1, 1], [21, 1, 1, 1, 1], [22, 1, 1, 1, 1]] as Array,
        [[22, 2, 1, 1, 1], [20, 2, 1, 1, 1]] as Array, 20, 22, 15);
    logger.debug(rows.toString());
    // 21 is gone from Garmin, 10 is too old.
    return rows.size() == 2 && (rows[0] as Array<Number>)[0] == 20 && (rows[0] as Array<Number>)[1] == 2 && (rows[1] as Array<Number>)[0] == 22;
}

(:test)
function nights_newGoalLeavesLastWeeks(logger as Logger) as Boolean {
    var changed = Nights.goals([100, 440, 420] as Array, 100, 450);
    var next = Nights.goals(changed as Array, 107, 460);
    var first = Nights.goals([] as Array, 100, 440);
    return changed[1] == 450 && changed[2] == 420 && next[1] == 460 && next[2] == 450 && first[2] == 440;
}

//! A night `off` minutes after a 23:00 target, `minutes` long, with these per cents of REM and deep.
(:debug)
function night(off as Number, minutes as Number, rem as Number, deep as Number) as Array<Number> {
    return [100, (1380 + off) * 60, minutes * 60, minutes * 60 * rem / 100, minutes * 60 * deep / 100] as Array<Number>;
}

(:test)
function sleep_ratingsAtTheirEdges(logger as Logger) as Boolean {
    var a = SleepScore.ratings(night(29, 420, 16, 15), 1380);
    var b = SleepScore.ratings(night(-30, 419, 11, 10), 1380);
    var c = SleepScore.ratings(night(60, 541, 0, 20), 1380);
    var d = SleepScore.ratings(night(0, 360, 20, 20), 1380);
    logger.debug(a + " " + b + " " + c + " " + d);
    return a[0] == 2 && a[1] == 2 && a[2] == 2 && a[3] == 1
        && b[0] == 1 && b[1] == 1 && b[2] == 1 && b[3] == 0
        && c[0] == 0 && c[1] == 0 && c[2] == -1 && c[3] == -1 && d[1] == 1;
}

(:test)
function sleep_estimates(logger as Logger) as Boolean {
    var best = SleepScore.estimate(night(0, 450, 13, 13), 1380);
    var late = SleepScore.estimate(night(200, 450, 13, 13), 1380);
    var more = SleepScore.estimate(night(30, 380, 20, 18), 1380);
    logger.debug(best + " " + late + " " + more);
    // 75; 75 - 14; 75 - 3.5 - 10 + 7 + 5 = 73.5.
    return best == 75 && late == 61 && more == 74
        && SleepScore.estimate(night(200, 290, 0, 10), 1380) == 45 && SleepScore.estimate(night(60, 367, 0, 10), 1380) == 54;
}

(:test)
function sleep_neverUnderThePublishedMinimum(logger as Logger) as Boolean {
    // 59 minutes late and 6 h long comes to 54, but Good, Good and Good is at least 60.
    return SleepScore.estimate(night(59, 361, 16, 16), 1380) == 60
        && SleepScore.minimum([2, 2, 2, 1] as Array<Number>) == 60 && SleepScore.minimum([0, 2, 2, 2] as Array<Number>) == 0;
}

(:test)
function sleep_targetIsTheMedianToTheQuarterHour(logger as Logger) as Boolean {
    var rows = [] as Array;
    var beds = [1390, 1395, 1300, 1500, 1391] as Array<Number>;
    for (var i = 0; i < 4; i++) {
        rows.add([60 + i, beds[i] * 60, 1, 1, 1] as Array<Number>);
    }
    var few = SleepScore.target(rows, 70);
    rows.add([64, beds[4] * 60, 1, 1, 1] as Array<Number>);
    rows.add([70, 0, 1, 1, 1] as Array<Number>);
    return few == -1 && SleepScore.target(rows, 70) == 1395 && SleepScore.target(rows, 98) == -1;
}

(:test)
function sleep_aMissingNightWaitsUntilALaterOneComes(logger as Logger) as Boolean {
    var rows = [[100, 0, 1, 1, 1]] as Array;
    return SleepScore.settled(rows, 99, 0) && !SleepScore.settled(rows, 101, 102 * 86400) && SleepScore.settled(rows, 101, 103 * 86400);
}

(:test)
function goals_listsOpenAtTheGoal(logger as Logger) as Boolean {
    var sleep = Goals.SLEEP;
    var points = Goals.EXERCISE;
    return Goals.indexOf(sleep, 100) == 1 && Goals.indexOf(sleep, 270) == 18 && Goals.indexOf(sleep, 0) == 36
        && Goals.indexOf(sleep, 900) == 61 && Goals.indexOf(points, 50) == 0 && Goals.indexOf(points, 600) == 11
        && Goals.indexOf(points, 9000) == 41;
}

(:test)
function short_longLinesTakeFewerWords(logger as Logger) as Boolean {
    return Short.of("Updated 59 min ago").equals("59 min ago") && Short.of("No phone, 23 h ago").equals("No phone, 23 h")
        && Short.of("Connect your phone").equals("No phone yet") && Short.of("Updating...").equals("Updating...")
        && Short.of("goal reached, 1200 points").equals("reached 1200");
}

(:test)
function glance_sleepEndsWithItsWeek(logger as Logger) as Boolean {
    var week = 1000 * 86400;
    var stored = [week, 289] as Array;
    return WeeklyGlance.sleep(stored, week + 6 * 86400) == 289 && WeeklyGlance.sleep(stored, week + 7 * 86400) == 0
        && WeeklyGlance.sleep([] as Array, week) == 0;
}

(:test)
function nights_morningAsksForLastNightAgain(logger as Logger) as Boolean {
    var rows = [[999, 0, 1, 1, 1], [1000, 0, 1, 1, 1]] as Array;
    var cover = [900, 1000] as Array;
    return Nights.nextMissing(rows, cover, 0, 1000, true) == 1000 && Nights.nextMissing(rows, cover, 1001, 1000, true) == null
        && Nights.nextMissing(rows, cover, 0, 1000, false) == null;
}

(:test)
function manual_entrySurvivesAnotherTimeZone(logger as Logger) as Boolean {
    var day = 1000 * 86400;
    var entries = [[day, 100]] as Array;
    var moved = day + 7200;
    return Tally.manualOn(entries, moved) == 100 && Tally.manualOn(entries, moved + 86400) == 0
        && ManualInput.with(entries, moved, 0, 0).size() == 0;
}

(:test)
function glance_lateIsShort(logger as Logger) as Boolean {
    return Age.late(24 * 3600 - 1) == null && "24h".equals(Age.late(24 * 3600))
        && "99h".equals(Age.late(100 * 3600 - 1)) && "5d".equals(Age.late(120 * 3600));
}

(:test)
function glance_mixGoesFromOneColourToTheOther(logger as Logger) as Boolean {
    return WeeklyGlance.mix(0x9050E8, 0xC48CFF, 0) == 0x9050E8 && WeeklyGlance.mix(0x000000, 0x804020, 128) == 0x402010
        && WeeklyGlance.mix(0x804020, 0x000000, 128) == 0x402010;
}

// The glance's room on real watches: [height, the FONT_TINY height, the FONT_XTINY height].

(:test)
function glance_rowsFitTheirHeight(logger as Logger) as Boolean {
    // Large letters with bars, small ones with bars, then small ones alone.
    return GlanceRows.fits(141, 43, 11, 20) && !GlanceRows.fits(63, 30, 5, 17) && GlanceRows.fits(63, 19, 5, 17)
        && !GlanceRows.fits(50, 30, 4, 17);
}

(:test)
function keyCode_hasItsThreeCorners(logger as Logger) as Boolean {
    var corner = [127, 65, 93, 93, 93, 65, 127] as Array<Number>;
    var last = KeyCode.SIZE - 7;
    for (var i = 0; i < 7; i++) {
        if (KeyCode.ROWS[i] >> last != corner[i] || (KeyCode.ROWS[i] & 127) != corner[i]
                || KeyCode.ROWS[last + i] >> last != corner[i]) {
            return false;
        }
    }
    return KeyCode.ROWS.size() == KeyCode.SIZE && KeyCode.dark(0, 0) && !KeyCode.dark(1, 1);
}

(:test)
function keyCode_squaresFillTheCard(logger as Logger) as Boolean {
    // The vivoactive 5, the smallest round screen, and one whose squares had to shrink for the margin.
    return KeyCode.square(390) == 7 && KeyCode.square(218) == 4 && KeyCode.square(454) == 8;
}

(:test)
function alert_lastNightWithTheWeek(logger as Logger) as Boolean {
    // Five weeks at 23:00, then two nights of the week that starts on day 100.
    var rows = [] as Array;
    for (var i = 65; i < 102; i++) {
        var row = night(0, 450, 13, 13);
        row[Nights.N_DAY] = i;
        rows.add(row);
    }
    return "Sleep score: 75\n\nWeek: 150 / 440".equals(Alert.slept(rows, 101, 440))
        && Alert.slept(rows, 102, 440) == null && Alert.slept([] as Array, 101, 440) == null;
}

(:test)
function alert_shortNightWaitsForTheRest(logger as Logger) as Boolean {
    var half = night(0, 180, 13, 13);
    var all = night(0, 450, 13, 13);
    return !Alert.whole(half, 9) && Alert.whole(half, 12) && !Alert.whole(all, 6) && Alert.whole(all, 7);
}

(:test)
function alert_eachKindHasItsSwitch(logger as Logger) as Boolean {
    Properties.setValue(Alert.SLEEP, false);
    var off = !Alert.on(Alert.SLEEP);
    var other = Alert.on(Alert.EXERCISE) == Alert.can();
    Properties.setValue(Alert.SLEEP, true);
    return off && other && Alert.on(Alert.SLEEP) == Alert.can();
}

(:test)
function firstOpen_leavingAGoalWhereItOpensKeepsTheOneFromThePhone(logger as Logger) as Boolean {
    var exercise = Goals.EXERCISE;
    var sleep = Goals.SLEEP;
    var kept = !FirstOpen.changes(exercise, 625, 625, 625) && !FirstOpen.changes(sleep, 440, 440, 440);
    var typedMeanwhile = !FirstOpen.changes(exercise, 600, 800, 600) && !FirstOpen.changes(sleep, 0, 440, 450);
    return kept && typedMeanwhile && FirstOpen.changes(exercise, 625, 625, 650) && FirstOpen.changes(sleep, 0, 0, 450)
        && FirstOpen.opened(sleep, 0) == 450 && FirstOpen.opened(exercise, 625) == 625;
}

(:test)
function firstOpen_aGoalBetweenTheStepsMovesToTheNextOne(logger as Logger) as Boolean {
    var exercise = Goals.EXERCISE;
    var sleep = Goals.SLEEP;
    return FirstOpen.next(exercise, 625, 1) == 650 && FirstOpen.next(exercise, 625, -1) == 600
        && FirstOpen.next(exercise, 650, 1) == 700 && FirstOpen.next(exercise, 650, -1) == 600
        && FirstOpen.next(exercise, 2100, 1) == 2100 && FirstOpen.next(exercise, 2099, 1) == 2100
        && FirstOpen.next(exercise, 50, -1) == 50 && FirstOpen.next(sleep, 60, 1) == 100 && FirstOpen.next(sleep, 60, -1) == 60;
}

(:test)
function maxHr_anOldOverrideCountsNoMore(logger as Logger) as Boolean {
    var schema = Tally.schema();
    var now = Time.now().value();
    Properties.setValue("birthYearFromProfile", false);
    Properties.setValue("birthYearValue", 1990);
    var byAge = Tally.maxHr(now, schema);
    Properties.setValue("maxHrOverrideOn", true);
    Properties.setValue("maxHrOverrideBpm", 150);
    var ok = byAge > 150 && Tally.maxHr(now, schema) == byAge && MaxHr.on(schema, new Time.Moment(now)) == 150;
    Properties.setValue("maxHrOverrideOn", false);
    Properties.setValue("birthYearFromProfile", true);
    return ok;
}

(:test)
function firstOpen_tapsMoveTheGoalWithinItsRange(logger as Logger) as Boolean {
    var input = new FirstGoalInput(new WeekScreen(), Goals.SLEEP, 110);
    input.tapped(FirstOpen.UP);
    var raised = input.view().value() == 120;
    for (var i = 0; i < 5; i++) {
        input.tapped(FirstOpen.DOWN);
    }
    var least = input.view().value() == 100;
    input.onPreviousPage();
    return raised && least && input.view().value() == 110;
}

(:test)
function alert_theWeekStandsApartUnlessTheNewsIsLong(logger as Logger) as Boolean {
    return "Steps: 50 points\n\nWeek: 150 / 700".equals(Alert.spaced("Steps: 50 points", "Week: 150 / 700"))
        && "45 min: est. 200 pts\n142 bpm (75%)\n\nWeek: 300 / 700".equals(Alert.spaced("45 min: est. 200 pts\n142 bpm (75%)", "Week: 300 / 700"))
        && "Corrected lower\n45 min: 100 pts\n130 bpm (69%)\nWeek: 200 / 700".equals(Alert.spaced("Corrected lower\n45 min: 100 pts\n130 bpm (69%)", "Week: 200 / 700"));
}

(:test)
function alert_stepsThatBeatAWorkoutAreToldWithIt(logger as Logger) as Boolean {
    return "Steps: 100 points\n45 min: est. 50 pts".equals(Alert.both("Steps: 100 points", "45 min: est. 50 pts\n120 bpm (64%)"))
        && "Steps: 100 points\n45 min: est. 50 pts".equals(Alert.both("Steps: 100 points", "45 min: est. 50 pts"));
}
