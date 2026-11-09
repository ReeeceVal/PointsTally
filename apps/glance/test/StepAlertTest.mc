import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// Step notifications (ROADMAP #043). Notifications go to StepAlert.sentForTest instead of the
// screen: the simulator dismisses real ones at once, so only the watch can show them.

//! A clean alert state, and the list the notifications land in as [title, subtitle, ...].
function stepAlertSetup() as Array<String or Number> {
    Journal._pending = [] as Array<String>;
    Storage.deleteValue("stepalert");
    Storage.deleteValue("stepalertson");
    var sent = [] as Array<String or Number>;
    StepAlert.sentForTest = sent;
    return sent;
}

function stepAlertTeardown() as Void {
    StepAlert.sentForTest = null;
    Properties.setValue("stepAlerts", true);
    Storage.deleteValue("stepalert");
    Storage.deleteValue("stepalertson");
    Storage.deleteValue("thisweek");
}

//! The glance's summary as Week.update() writes it, with today's steps and best session low.
function stepAlertWeek(dayStart as Number, steps as Number, bestLow as Number) as Void {
    Storage.setValue("thisweek", [dayStart - 2 * 86400, 0, 0, 0, dayStart, steps, bestLow, bestLow, 0,
        Clock.now().value(), 5000, 50, 10000, 100] as Array<Storage.ValueType>);
}

function stepAlertExpect(logger as Logger, sent as Array<String or Number>, expected as Array<String or Number>) as Boolean {
    logger.debug("sent " + sent);
    if (sent.size() != expected.size()) {
        return false;
    }
    for (var i = 0; i < expected.size(); i++) {
        if (!sent[i].equals(expected[i])) {
            return false;
        }
    }
    return true;
}

(:test)
function stepAlert_gainIsTheDaysIncrease(logger as Logger) as Boolean {
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    // [steps, best session low, already announced, expected gain]
    var cases = [
        [4999, 0, 0, 0], [5000, 0, 0, 50], [10000, 0, 0, 100], [12000, 0, 0, 100],
        [10000, 50, 0, 50], [5000, 100, 0, 0], [10000, 100, 0, 0],
        [10000, 0, 50, 50], [10000, 100, 50, 0], [5000, 0, 50, 0]
    ] as Array<Array<Number>>;
    var ok = true;
    for (var i = 0; i < cases.size(); i++) {
        var c = cases[i];
        var got = StepAlert.gain(c[0], c[1], c[2], schema);
        if (got != c[3]) {
            logger.debug("case " + c + " gave " + got);
            ok = false;
        }
    }
    return ok;
}

(:test)
function stepAlert_announcesATierOnce(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    stepAlertWeek(Clock.today().value(), 5200, 0);
    StepAlert.check(false);
    StepAlert.check(false);
    var ok = stepAlertExpect(logger, sent, ["+50 points\n5,000 steps today", StepAlert.ICON_STEPS] as Array<String or Number>);
    stepAlertTeardown();
    return ok;
}

(:test)
function stepAlert_tenThousandAfterFiveThousand(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    var today = Clock.today().value();
    stepAlertWeek(today, 5000, 0);
    StepAlert.check(false);
    stepAlertWeek(today, 10000, 0);
    StepAlert.check(false);
    var ok = stepAlertExpect(logger, sent,
        ["+50 points\n5,000 steps today", StepAlert.ICON_STEPS, "+50 points\n10,000 steps today", StepAlert.ICON_STEPS] as Array<String or Number>);
    stepAlertTeardown();
    return ok;
}

(:test)
function stepAlert_bothTiersInOneWakeSendOne(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    stepAlertWeek(Clock.today().value(), 12345, 0);
    StepAlert.check(false);
    var ok = stepAlertExpect(logger, sent, ["+100 points\n10,000 steps today", StepAlert.ICON_STEPS] as Array<String or Number>);
    stepAlertTeardown();
    return ok;
}

(:test)
function stepAlert_nothingWhenASessionAlreadyScoredMore(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    stepAlertWeek(Clock.today().value(), 10000, 100);
    StepAlert.check(false);
    var ok = stepAlertExpect(logger, sent, [] as Array<String or Number>);
    stepAlertTeardown();
    return ok;
}

(:test)
function stepAlert_partialGainAfterASession(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    var today = Clock.today().value();
    stepAlertWeek(today, 5000, 50);
    StepAlert.check(false);
    stepAlertWeek(today, 10000, 50);
    StepAlert.check(false);
    var ok = stepAlertExpect(logger, sent, ["+50 points\n10,000 steps today", StepAlert.ICON_STEPS] as Array<String or Number>);
    stepAlertTeardown();
    return ok;
}

(:test)
function stepAlert_appOpenMarksWithoutShowing(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    stepAlertWeek(Clock.today().value(), 6000, 0);
    StepAlert.check(true);
    StepAlert.check(false);
    var ok = stepAlertExpect(logger, sent, [] as Array<String or Number>);
    stepAlertTeardown();
    return ok;
}

(:test)
function stepAlert_offMarksWithoutShowing(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    Properties.setValue("stepAlerts", false);
    stepAlertWeek(Clock.today().value(), 6000, 0);
    StepAlert.check(false);
    // Turning it back on doesn't fire the tier passed while it was off.
    Properties.setValue("stepAlerts", true);
    StepAlert.check(false);
    var ok = stepAlertExpect(logger, sent, [] as Array<String or Number>);
    stepAlertTeardown();
    return ok;
}

//! The setting wins over the foreground's copy, so turning alerts back on from the phone
//! counts before the app is opened (ROADMAP phone-settings).
(:test)
function stepAlert_settingWinsOverTheCopy(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    Storage.setValue("stepalertson", false);
    Properties.setValue("stepAlerts", true);
    var today = Clock.today().value();
    Storage.setValue("stepalert", [today - 86400, 100] as Array<Storage.ValueType>);
    stepAlertWeek(today, 5000, 0);
    StepAlert.check(false);
    var ok = stepAlertExpect(logger, sent, ["+50 points\n5,000 steps today", StepAlert.ICON_STEPS] as Array<String or Number>);
    stepAlertTeardown();
    return ok;
}

(:test)
function stepAlert_aNewDayStartsAgain(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    var today = Clock.today().value();
    Storage.setValue("stepalert", [today - 86400, 100] as Array<Storage.ValueType>);
    stepAlertWeek(today, 5000, 0);
    StepAlert.check(false);
    var ok = stepAlertExpect(logger, sent, ["+50 points\n5,000 steps today", StepAlert.ICON_STEPS] as Array<String or Number>);
    stepAlertTeardown();
    return ok;
}

(:test)
function stepAlert_staleSummaryIsIgnored(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    stepAlertWeek(Clock.today().value() - 86400, 10000, 0);
    StepAlert.check(false);
    var ok = stepAlertExpect(logger, sent, [] as Array<String or Number>);
    stepAlertTeardown();
    return ok;
}

(:test)
function stepAlert_stepsEventWakesOnlyForANewTier(logger as Logger) as Boolean {
    stepAlertSetup();
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    // [steps, already announced, expected]
    var cases = [
        [1000, 0, 0], [4999, 0, 0], [5000, 0, 1], [6000, 50, 0], [10000, 50, 1], [11000, 100, 0]
    ] as Array<Array<Number>>;
    var ok = true;
    for (var i = 0; i < cases.size(); i++) {
        var c = cases[i];
        if (StepAlert.due(c[0], c[1], schema) != (c[2] == 1)) {
            logger.debug("case " + c);
            ok = false;
        }
    }
    // With the alerts off, no steps event is worth a wake. The setting itself is read, not the
    // copy, so turning them off on the phone counts at the next wake (ROADMAP phone-settings).
    Properties.setValue("stepAlerts", false);
    ok = ok && !StepAlert.due(5000, 0, schema);
    stepAlertTeardown();
    return ok;
}

//! A tier that adds nothing is still marked, so the steps events after it stay cheap.
(:test)
function stepAlert_aTierThatAddsNothingIsStillMarked(logger as Logger) as Boolean {
    var sent = stepAlertSetup();
    var today = Clock.today().value();
    stepAlertWeek(today, 5000, 100);
    StepAlert.check(false);
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    var ok = sent.size() == 0 && StepAlert.announcedOn(today) == 50
        && !StepAlert.due(6000, StepAlert.announcedOn(today), schema);
    stepAlertTeardown();
    return ok;
}

//! End to end through the steps event: the 5,000 event shows it, the 6,000 one stops at once.
(:test)
function stepAlert_stepsEventAnnouncesAtTheTier(logger as Logger) as Boolean {
    rebuildSetup(30);
    var sent = stepAlertSetup();
    var today = Clock.today().value();

    Week.stepsForTest = [today, 4000] as Array<Number>;
    StepAlert.onSteps();
    var quiet = sent.size() == 0 && Storage.getValue("thisweek") == null;

    Week.stepsForTest = [today, 5000] as Array<Number>;
    StepAlert.onSteps();
    var shown = stepAlertExpect(logger, sent, ["+50 points\n5,000 steps today", StepAlert.ICON_STEPS] as Array<String or Number>);

    Week.stepsForTest = [today, 6000] as Array<Number>;
    StepAlert.onSteps();
    var ok = quiet && shown && sent.size() == 2
        && Health.values()[Health.H_TRIGGER] == Rebuild.TRIGGER_STEPS;
    stepAlertTeardown();
    rebuildTeardown();
    return ok;
}

//! End to end through a wake: the temporal wake shows it, after the app opened marks nothing.
(:test)
function stepAlert_wakesAnnounceButOpeningDoesNot(logger as Logger) as Boolean {
    var entry = rebuildSetup(30);
    var sent = stepAlertSetup();
    var today = Clock.today().value();
    var source = new FakeSource(entry[0], entry[0] + entry[1], 70);

    Week.stepsForTest = [today, 4000] as Array<Number>;
    Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source);
    var quiet = sent.size() == 0;

    Week.stepsForTest = [today, 5500] as Array<Number>;
    Rebuild.wakeWith(Rebuild.TRIGGER_OPENED, source);
    var silent = sent.size() == 0;

    Week.stepsForTest = [today, 10500] as Array<Number>;
    Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source);
    var ok = quiet && silent
        && stepAlertExpect(logger, sent, ["+50 points\n10,000 steps today", StepAlert.ICON_STEPS] as Array<String or Number>);
    stepAlertTeardown();
    rebuildTeardown();
    return ok;
}
