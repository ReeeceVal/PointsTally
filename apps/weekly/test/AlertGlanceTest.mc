import Toybox.Activity;
import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// Tests for the glance, alerts and estimates, which the older watches' build
// (apps/weekly-widget) leaves out.

(:test)
function alert_namesWhatEarnedThePoints(logger as Logger) as Boolean {
    var before = [[0, 0, -1, -1], [50, Tally.C_STEPS, 5100, -1]] as Array<Array<Number> >;
    var workout = [[0, 0, -1, -1], [200, Tally.C_WORKOUT, 5100, 0]] as Array<Array<Number> >;
    var steps = [[0, 0, -1, -1], [100, Tally.C_STEPS, 10020, -1]] as Array<Array<Number> >;
    var acts = [workoutOn(0, 150)] as Array;
    return "+150 points\nStrength training, 45 min".equals(Alert.earned(before, workout, acts, 0))
        && "+50 points\n10020 steps".equals(Alert.earned(before, steps, acts, 0))
        && Alert.earned(before, before, acts, 0) == null
        && Alert.earned(before, steps, acts, 1) == null;  // today's steps are steps()'s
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
    return first == null && early == null && !again && "+50 points\n5,000 steps today".equals(five)
        && "+50 points\n10,000 steps today".equals(ten);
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
    var said = Alert.earned(before, after, Tally.activities(), index);
    var glance = Data.list(Data.KEY_GLANCE);
    // Garmin's own row for the same run, 20 seconds apart, too short to score.
    var real = [at + 20, 1200, 1200, 2000, Activity.SPORT_RUNNING, -1, "Running"] as Array;
    Data.put(Data.KEY_ACTS, [real] as Array<Application.Storage.ValueType>);
    Estimate.settle([real] as Array, true, at + 4000);
    var settled = Tally.week(start);
    var less = Alert.lost(after, settled);
    var left = Data.list(Estimate.KEY_ROWS).size();
    var lines = Data.list(Data.KEY_ALERT_LOG).size();
    var day = after[index];
    logger.debug(day.toString() + " " + said + " " + less + " " + glance.toString());
    clearAlerts();
    // One thing at a time: one long condition ran the compiler out of memory.
    var stored = row != null && twice == null;
    var counted = day[Tally.D_POINTS] == 100 && day[Tally.D_FACTS] == 0 && day[Tally.D_WHAT] == Tally.C_ESTIMATE;
    var drawn = (glance[Data.G_TOTAL] as Number) == 100 && (glance[Data.G_GUESS] as Number) == 100;
    var told = "About +100 points\n45 min workout".equals(said) && "-100 points\nWorkout updated".equals(less);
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
function glance_aNewWeekStartsAtZero(logger as Logger) as Boolean {
    var stored = [0, 450, 100, 5 * 86400] as Array;
    var today = WeeklyGlance.figures(stored, 5 * 86400);
    var tomorrow = WeeklyGlance.figures(stored, 6 * 86400);
    return today[0] == 450 && today[1] == 100 && tomorrow[0] == 450 && tomorrow[1] == 0
        && WeeklyGlance.figures(stored, 7 * 86400)[0] == 0 && WeeklyGlance.figures([] as Array, 0)[0] == 0;
}

(:test)
function glance_sleepEndsWithItsWeek(logger as Logger) as Boolean {
    var week = 1000 * 86400;
    var stored = [week, 289] as Array;
    return WeeklyGlance.sleep(stored, week + 6 * 86400) == 289 && WeeklyGlance.sleep(stored, week + 7 * 86400) == 0
        && WeeklyGlance.sleep([] as Array, week) == 0;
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
function alert_lastNightWithTheWeek(logger as Logger) as Boolean {
    // Five weeks at 23:00, then two nights of the week that starts on day 100.
    var rows = [] as Array;
    for (var i = 65; i < 102; i++) {
        var row = night(0, 450, 13, 13);
        row[Nights.N_DAY] = i;
        rows.add(row);
    }
    return "Sleep: about 75\n150 / 440 this week".equals(Alert.slept(rows, 101, 440))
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
