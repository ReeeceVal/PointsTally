import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// The points alerts (ROADMAP #020). As with step alerts, notifications go to
// StepAlert.sentForTest. Max HR is 190 (rebuildSetup), the goal 600, and rows are walkRow's
// 45-minute walks, so a 129 bpm walk scores 100 to 200 across the 132 line (ConfirmTest).

//! A clean app whose alerts have run before (so the first-run marking is out of the way), with
//! the week's summary: `prevLow`/`prevHigh` before today and no steps. Returns today.
function alertsSetup(prevLow as Number, prevHigh as Number) as Number {
    rebuildSetup(30);
    Rebuild.historyForTest = [] as Array<Array<Number>>;
    stepAlertSetup();
    Properties.setValue("weeklyGoal", 600);
    Storage.setValue(Store.KEY_ALERTS, [0, 0, 0] as Array<Storage.ValueType>);
    var today = Clock.today().value();
    alertsWeek(today, prevLow, prevHigh, 0, 0);
    return today;
}

//! The glance's summary, with the week starting two days ago (no recap is due).
function alertsWeek(today as Number, prevLow as Number, prevHigh as Number, todayLow as Number, todayHigh as Number) as Void {
    Storage.setValue("thisweek", [today - 2 * Week.DAY, prevLow, prevHigh, 0, today, 0, todayLow, todayHigh, 0,
        Clock.now().value(), 5000, 50, 10000, 100] as Array<Storage.ValueType>);
}

function alertsTeardown() as Void {
    // Leaves the goal as the other tests expect it.
    Properties.setValue("weeklyGoal", 600);
    stepAlertTeardown();
    rebuildTeardown();
    Storage.deleteValue(Store.KEY_ALERTS);
}

(:test)
function alerts_workoutThatRaisesTheDayAlertsOnce(logger as Logger) as Boolean {
    var today = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    storeRows([walkRow(today, 1, 1500, 100, 100, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Alerts.check(false);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent, ["+100 points\n45 min workout", StepAlert.ICON_WORKOUT] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

//! A row older than KEEP_SEC stays in Storage until the next row is written. Its mark must stay
//! too, or it alerts again on every wake (found on the VA5, 5 Nov).
(:test)
function alerts_agedRowKeepsItsMark(logger as Logger) as Boolean {
    var today = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    var old = walkRow(today - 17 * Week.DAY, 1, 1500, 100, 100, Store.HR_REBUILT, 0);
    storeRows([old] as Array<Array<Number>>);
    Storage.setValue(Store.KEY_ALERTS, [0, 0, 0, old[Store.S_START]] as Array<Storage.ValueType>);
    Alerts.check(false);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent, [] as Array<String or Number>)
        && (Storage.getValue(Store.KEY_ALERTS) as Array<Number>).indexOf(old[Store.S_START]) >= 0;
    alertsTeardown();
    return ok;
}

(:test)
function alerts_workoutThatAddsNothingIsOnlyMarked(logger as Logger) as Boolean {
    var today = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    Storage.setValue(Store.KEY_STEPS, [today, 10000] as Array<Storage.ValueType>);
    storeRows([walkRow(today, 1, 1500, 100, 100, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent, [] as Array<String or Number>)
        && (Storage.getValue(Store.KEY_ALERTS) as Array<Number>).size() == Alerts.AL_STARTS + 1;
    alertsTeardown();
    return ok;
}

//! A walk rebuilt the next morning is judged against its own day, not today.
(:test)
function alerts_workoutIsJudgedOnItsOwnDay(logger as Logger) as Boolean {
    var today = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    var yesterday = today - Week.DAY;
    // Today already has 100 from steps; yesterday has nothing, so the late walk raises it.
    Storage.setValue(Store.KEY_STEPS, [yesterday, 0, today, 10000] as Array<Storage.ValueType>);
    storeRows([walkRow(yesterday, 20, 1500, 100, 100, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent, ["+100 points\n45 min workout", StepAlert.ICON_WORKOUT] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

(:test)
function alerts_unsureWorkoutNudgesOnce(logger as Logger) as Boolean {
    var today = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    storeRows([walkRow(today, 1, 1290, 100, 200, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Alerts.check(false);
    // Rewritten (re-rebuilt, or an answer put back): still handled.
    storeRows([walkRow(today, 1, 1290, 100, 200, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent, ["+100 or +200?\nCheck your workout", StepAlert.ICON_NUDGE] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

(:test)
function alerts_workoutWithNoHeartRateNudges(logger as Logger) as Boolean {
    var today = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    storeRows([walkRow(today, 1, -1, 0, 300, Store.HR_NONE, 0)] as Array<Array<Number>>);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent, ["+0 or +300?\nCheck your workout", StepAlert.ICON_NUDGE] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

(:test)
function alerts_unsureWorkoutThatCantChangeTheDayIsQuiet(logger as Logger) as Boolean {
    var today = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    Storage.setValue(Store.KEY_MANUAL, [[today, 300, 0, 1]] as Array<Storage.ValueType>);
    storeRows([walkRow(today, 1, 1290, 100, 200, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent, [] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

//! Every session the nudge goes out for is one the to-check list asks about.
(:test)
function alerts_nudgedWorkoutIsOnTheToCheckList(logger as Logger) as Boolean {
    var today = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    var yesterday = today - Week.DAY;
    Week.stepsForTest = [yesterday, 0] as Array<Number>;
    Storage.setValue(Store.KEY_STEPS, [yesterday, 0] as Array<Storage.ValueType>);
    var row = walkRow(yesterday, 10, 1290, 100, 200, Store.HR_REBUILT, 0);
    storeRows([row] as Array<Array<Number>>);
    Alerts.check(false);
    var pending = new Checks().pending();
    var ok = sent.size() == 2 && pending.size() == 1 && pending[0][Store.S_START] == row[Store.S_START];
    logger.debug("sent " + sent + ", pending " + pending.size());
    alertsTeardown();
    return ok;
}

(:test)
function alerts_goalReachedOncePerWeek(logger as Logger) as Boolean {
    var today = alertsSetup(500, 500);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    Alerts.check(false);
    var before = sent.size() == 0;
    alertsWeek(today, 500, 500, 112, 112);
    Alerts.check(false);
    // A higher goal reached again the same week says nothing more.
    Properties.setValue("weeklyGoal", 700);
    alertsWeek(today, 600, 600, 112, 112);
    Alerts.check(false);
    var ok = before && stepAlertExpect(logger, sent, ["Goal reached!\n612 / 600 points", StepAlert.ICON_GOAL] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

(:test)
function alerts_goalOnlyAtTheHighEndNudges(logger as Logger) as Boolean {
    var today = alertsSetup(450, 650);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    Alerts.check(false);
    Alerts.check(false);
    // Reaching it for real afterwards still says so.
    alertsWeek(today, 600, 650, 0, 0);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent,
        ["Goal in reach\nCheck your workouts", StepAlert.ICON_NUDGE, "Goal reached!\n600 / 600 points", StepAlert.ICON_GOAL] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

//! One alert a wake: the goal goes out, the workout and the step tier that got it there are
//! marked, never sent later.
(:test)
function alerts_goalWinsOverWorkoutAndSteps(logger as Logger) as Boolean {
    var today = alertsSetup(500, 500);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    storeRows([walkRow(today, 1, 1500, 100, 100, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Storage.setValue("thisweek", [today - 2 * Week.DAY, 500, 500, 0, today, 5200, 100, 100, 0,
        Clock.now().value(), 5000, 50, 10000, 100] as Array<Storage.ValueType>);
    StepAlert.checkAfter(false, Alerts.check(false));
    StepAlert.checkAfter(false, Alerts.check(false));
    var ok = stepAlertExpect(logger, sent, ["Goal reached!\n600 / 600 points", StepAlert.ICON_GOAL] as Array<String or Number>)
        && StepAlert.announcedOn(today) == 50;
    alertsTeardown();
    return ok;
}

(:test)
function alerts_appOpenOrOffMarksWithoutShowing(logger as Logger) as Boolean {
    var today = alertsSetup(600, 600);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    storeRows([walkRow(today, 1, 1500, 100, 100, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Alerts.check(true);
    var silent = sent.size() == 0;

    Storage.setValue(Store.KEY_ALERTS, [0, 0, 0] as Array<Storage.ValueType>);
    Properties.setValue("stepAlerts", false);
    Alerts.check(false);
    Properties.setValue("stepAlerts", true);
    Alerts.check(false);
    var ok = silent && stepAlertExpect(logger, sent, [] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

(:test)
function alerts_firstRunMarksEverything(logger as Logger) as Boolean {
    var today = alertsSetup(700, 700);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    Storage.deleteValue(Store.KEY_ALERTS);
    storeRows([walkRow(today, 1, 1500, 100, 100, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Alerts.check(false);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent, [] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

//! The recap: from 09:00 on the week's first day, once; never at 08:59 or on a later day.
(:test)
function alerts_recapOnSaturdayMorning(logger as Logger) as Boolean {
    var start = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    var last = start - 7 * Week.DAY;
    Storage.setValue(Store.KEY_WEEKS, [[last, 600, 540, 560, 0, 0]] as Array<Storage.ValueType>);
    var state = [0, 0, 0] as Array<Number>;
    Alerts.begin(false);
    Alerts.recap(state, start, start, start + 9 * 3600 - 60);
    var early = sent.size() == 0;
    Alerts.recap(state, start, start + Week.DAY, start + Week.DAY + 10 * 3600);
    var later = sent.size() == 0;
    Alerts.recap(state, start, start, start + 9 * 3600);
    Alerts.begin(false);
    Alerts.recap(state, start, start, start + 10 * 3600);
    var ok = early && later && state[Alerts.AL_RECAP] == last
        && stepAlertExpect(logger, sent, ["Last week: missed\n540 / 600 points", StepAlert.ICON_RECAP_MISSED] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

(:test)
function alerts_recapSaysMetAndNeedsARecord(logger as Logger) as Boolean {
    var start = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    var last = start - 7 * Week.DAY;
    Alerts.begin(false);
    Alerts.recap([0, 0, 0] as Array<Number>, start, start, start + 9 * 3600);
    var none = sent.size() == 0;
    Storage.setValue(Store.KEY_WEEKS, [[last, 600, 1250, 1250, 0, 0]] as Array<Storage.ValueType>);
    Alerts.begin(false);
    Alerts.recap([0, 0, 0] as Array<Number>, start, start, start + 9 * 3600);
    var ok = none && stepAlertExpect(logger, sent, ["Last week: goal met\n1,250 / 600 points", StepAlert.ICON_RECAP_MET] as Array<String or Number>);
    alertsTeardown();
    return ok;
}

//! ROADMAP recap-wording: the vivoactive 5 fits about 20 characters on a line, so no line of a
//! body may run past that, at the longest figures it will realistically carry. Only a character
//! count: the watch's notification font can't be measured here, so whether the longest line
//! really fits is a check on the watch (the spec's acceptance criteria).
(:test)
function alerts_bodyLinesFitTheWatch(logger as Logger) as Boolean {
    var today = alertsSetup(0, 1300);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    Properties.setValue("weeklyGoal", 1200);
    Alerts.check(false);                       // goal in reach
    alertsWeek(today, 1250, 1250, 0, 0);
    Alerts.check(false);                       // goal reached
    var last = today - 7 * Week.DAY;
    Storage.setValue(Store.KEY_WEEKS, [[last, 9999, 9999, 9999, 0, 0]] as Array<Storage.ValueType>);
    Alerts.begin(false);
    Alerts.recap([0, 0, 0] as Array<Number>, today, today, today + 9 * 3600);
    Storage.setValue(Store.KEY_WEEKS, [[last, 9999, 9998, 9998, 0, 0]] as Array<Storage.ValueType>);
    Alerts.begin(false);
    Alerts.recap([0, 0, 0] as Array<Number>, today, today, today + 9 * 3600);
    var unsure = walkRow(today, 1, 1290, 100, 200, Store.HR_REBUILT, 0);
    storeRows([unsure] as Array<Array<Number>>);
    Alerts.check(false);                       // an unsure workout
    storeRows([unsure, walkRow(today, 3, 1500, 300, 300, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Alerts.check(false);                       // a settled one
    stepAlertWeek(today, 10000, 0);
    StepAlert.check(false);

    var ok = sent.size() == 14;
    for (var i = 0; ok && i < sent.size(); i += 2) {
        var body = sent[i] as String;
        var cut = body.find("\n");
        ok = cut != null && cut <= 20 && body.length() - cut - 1 <= 20;
    }
    logger.debug("sent " + sent);
    alertsTeardown();
    return ok;
}

//! Tests see only an icon's number, so this holds each number to its picture.
(:test)
function alerts_iconNamesMapToTheirPictures(logger as Logger) as Boolean {
    return AppTraits.iconFor(StepAlert.ICON_STEPS) == Rez.Drawables.AlertSteps
        && AppTraits.iconFor(StepAlert.ICON_WORKOUT) == Rez.Drawables.AlertWorkout
        && AppTraits.iconFor(StepAlert.ICON_NUDGE) == Rez.Drawables.AlertNudge
        && AppTraits.iconFor(StepAlert.ICON_GOAL) == Rez.Drawables.AlertGoal
        && AppTraits.iconFor(StepAlert.ICON_RECAP_MET) == Rez.Drawables.AlertRecapMet
        && AppTraits.iconFor(StepAlert.ICON_RECAP_MISSED) == Rez.Drawables.AlertRecapMissed;
}

//! A wake killed around showing an alert must not repeat it on the wakes after: the marks are
//! written before it's shown. k is how many writes the wake gets before it's killed.
(:test)
function alerts_killedWakeDoesNotRepeatTheAlert(logger as Logger) as Boolean {
    var ok = true;
    for (var k = 0; ok && k <= 1; k++) {
        var today = alertsSetup(0, 0);
        var sent = StepAlert.sentForTest as Array<String or Number>;
        storeRows([walkRow(today, 1, 1500, 100, 100, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
        Store.killAfter = k;
        Alerts.check(false);
        Store.killAfter = -1;
        Alerts.check(false);
        ok = stepAlertExpect(logger, sent, ["+100 points\n45 min workout", StepAlert.ICON_WORKOUT] as Array<String or Number>);
        alertsTeardown();
    }
    return ok;
}
