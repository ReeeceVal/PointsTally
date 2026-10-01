import Toybox.Lang;
import Toybox.Test;
import Toybox.Time.Gregorian;

// Max HR 190 (age 30, 220 - age): 60% = 114 bpm, 70% = 133 bpm, 80% = 152 bpm.
const TEST_MAX_HR = 190;

function testSession(minutes as Number, avgHr as Number?) as SessionSummary {
    return new SessionSummary(0, minutes * 60, minutes * 60, avgHr, null, null);
}

function testSchema() as Schema {
    return PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
}

function expectPoints(session as SessionSummary, expected as Number) as Boolean {
    var result = Classifier.classify(session, TEST_MAX_HR, testSchema());
    Test.assertEqualMessage(result.points, expected, "got " + result.points + " (" + result.reason + ")");
    return true;
}

//! Every boundary of reference/fitness_points_2026_18-64.csv: [avg HR, minutes, expected points].
//! HR % is rounded up before the comparison (D-024), so each threshold is probed from just below.
(:test)
function classifier_2026TableBoundaries(logger as Logger) as Boolean {
    var cases = [
        [112, 120, 0],   // 58.95% -> 59%: below every band
        [113, 29, 0],    // 59.47% -> 60%
        [113, 30, 100],
        [114, 29, 0],    // exactly 60%
        [114, 30, 100],
        [114, 59, 100],
        [114, 60, 200],
        [114, 89, 200],
        [114, 90, 300],
        [132, 90, 300],  // 69.47% -> 70%: the 90+ min tier is 60%+, not capped at 69%
        [131, 15, 0],    // 68.95% -> 69%: short of the 70% tier
        [132, 15, 100],  // 69.47% -> 70%
        [133, 14, 0],    // exactly 70%
        [133, 15, 100],
        [133, 29, 100],
        [133, 30, 200],
        [133, 59, 200],
        [133, 60, 300],
        [150, 30, 200],  // 78.95% -> 79%
        [151, 30, 300],  // 79.47% -> 80%
        [152, 14, 0],    // exactly 80%
        [152, 15, 100],
        [152, 29, 100],
        [152, 30, 300]
    ] as Array<[Number, Number, Number]>;

    var schema = testSchema();
    for (var i = 0; i < cases.size(); i++) {
        var c = cases[i];
        var result = Classifier.classify(testSession(c[1], c[0]), TEST_MAX_HR, schema);
        Test.assertEqualMessage(result.points, c[2],
            c[0] + " bpm for " + c[1] + " min: got " + result.points + ", expected " + c[2]);
    }
    return true;
}

(:test)
function classifier_hrPctRoundsUp(logger as Logger) as Boolean {
    // The wear-test session (ROADMAP #024): 116 bpm / max 196 = 59.18%, 91 min elapsed.
    // Officially paid as 60%+, so it takes the 90+ min tier.
    var wearTest = new SessionSummary(0, 5474, 5474, 116, null, null);
    var result = Classifier.classify(wearTest, 196, testSchema());
    Test.assertEqualMessage(result.points, 300, "got " + result.points + " (" + result.reason + ")");
    Test.assertEqual(result.reason, "ok");
    Test.assertMessage(result.tierPct == 60.0, "tierPct " + result.tierPct);
    Test.assertMessage(result.hrPct < 60.0, "the logged hrPct stays raw: " + result.hrPct);

    // A whole percentage is exact: never pushed up to the next one.
    Test.assertMessage(Classifier.classify(testSession(30, 114), TEST_MAX_HR, testSchema()).tierPct == 60.0, "114/190");
    Test.assertMessage(Classifier.classify(testSession(30, 133), TEST_MAX_HR, testSchema()).tierPct == 70.0, "133/190");

    // Switching the schema back to exact comparison restores the old behaviour (the rollback).
    var exact = testSchema();
    exact.hrPctRounding = PointsConfig.HR_PCT_EXACT;
    result = Classifier.classify(wearTest, 196, exact);
    Test.assertEqual(result.points, 0);
    Test.assertEqual(result.reason, "below_tiers");
    Test.assertEqual(Classifier.classify(testSession(120, 113), TEST_MAX_HR, exact).points, 0);
    return true;
}

(:test)
function classifier_missingHrScoresZero(logger as Logger) as Boolean {
    var result = Classifier.classify(testSession(45, null), TEST_MAX_HR, testSchema());
    Test.assertEqual(result.points, 0);
    Test.assertEqual(result.reason, "no_hr");
    return true;
}

(:test)
function classifier_pausedTimeCounts(logger as Logger) as Boolean {
    // 25 min moving inside a 35 min activity at 80%: 300 on elapsed time (100 on timer time).
    return expectPoints(new SessionSummary(0, 25 * 60, 35 * 60, 152, null, null), 300);
}

(:test)
function classifier_bestSessionPerDayOnly(logger as Logger) as Boolean {
    // Day 1: 100 and 300 -> 300. Day 2: 200 -> 200.
    var dayKeys = [20260907, 20260907, 20260908] as Array<Number>;
    var points = [100, 300, 200] as Array<Number>;
    Test.assertEqual(Classifier.sumSessions(dayKeys, points, true), 500);
    Test.assertEqual(Classifier.sumSessions(dayKeys, points, false), 600);
    return true;
}

(:test)
function classifier_weeklyTotalIsUncapped(logger as Logger) as Boolean {
    // Seven 300-point days: 2100, well past any goal or goal cap.
    var dayKeys = [1, 2, 3, 4, 5, 6, 7] as Array<Number>;
    var points = [300, 300, 300, 300, 300, 300, 300] as Array<Number>;
    Test.assertEqual(Classifier.sumSessions(dayKeys, points, true), 2100);
    return true;
}

(:test)
function maxHr_overrideWins(logger as Logger) as Boolean {
    Test.assertEqual(MaxHr.resolve(185, 36, PointsConfig.MAXHR_220_MINUS_AGE), 185);
    return true;
}

(:test)
function maxHr_220MinusAge(logger as Logger) as Boolean {
    Test.assertEqual(MaxHr.resolve(0, 30, PointsConfig.MAXHR_220_MINUS_AGE), 190);
    Test.assertEqual(MaxHr.resolve(0, null, PointsConfig.MAXHR_220_MINUS_AGE), 0);
    return true;
}

function expectAge(actual as Number?, expected as Number) as Void {
    Test.assertMessage(actual != null && actual == expected,
        "age: got " + (actual == null ? "null" : actual.toString()) + ", expected " + expected);
}

(:test)
function maxHr_exactAgeFromBirthDate(logger as Logger) as Boolean {
    // Born 12 Sep 1996: 29 on 11 Sep 2026, 30 on 12 Sep 2026.
    expectAge(MaxHr.ageOn(1996, 9, 12, 2026, 9, 11), 29);
    expectAge(MaxHr.ageOn(1996, 9, 12, 2026, 9, 12), 30);
    expectAge(MaxHr.ageOn(1996, 10, 1, 2026, 9, 30), 29);
    // Month/day unknown: year only.
    expectAge(MaxHr.ageOn(1996, 0, 0, 2026, 1, 1), 30);
    Test.assert(MaxHr.ageOn(0, 0, 0, 2026, 1, 1) == null);
    return true;
}

(:test)
function sessionLog_weekStartsSaturday(logger as Logger) as Boolean {
    Test.assertEqual(SessionLog.daysSinceWeekStart(Gregorian.DAY_SATURDAY, Gregorian.DAY_SATURDAY), 0);
    Test.assertEqual(SessionLog.daysSinceWeekStart(Gregorian.DAY_SUNDAY, Gregorian.DAY_SATURDAY), 1);
    Test.assertEqual(SessionLog.daysSinceWeekStart(Gregorian.DAY_FRIDAY, Gregorian.DAY_SATURDAY), 6);
    return true;
}

(:test)
function sessionLog_overnightSessionCountsNextDay(logger as Logger) as Boolean {
    // Starts 23:30, runs 60 min: the day is decided by the end, 00:30.
    var start = 1000000;
    Test.assertEqual(SessionLog.sessionDayEpoch(start, 3600, true), start + 3600);
    Test.assertEqual(SessionLog.sessionDayEpoch(start, 3600, false), start);
    return true;
}

//! One stored entry per session: the start epoch is the identity, so the reset commit lands
//! on top of the stop commit instead of counting the session twice (ROADMAP #009).
function testEntry(startEpoch as Number, points as Number) as SessionLog.Entry {
    return [startEpoch, 1800, 1800, 140, 700, 190, points, "ok", "2026"] as SessionLog.Entry;
}

(:test)
function sessionLog_resetCommitReplacesStopCommit(logger as Logger) as Boolean {
    var entries = [testEntry(500, 25)] as Array<SessionLog.Entry>;
    entries = SessionLog.upsert(entries, testEntry(1000, 50));
    Test.assertEqualMessage(entries.size(), 2, "the stop commit should add an entry");

    entries = SessionLog.upsert(entries, testEntry(1000, 100));
    Test.assertEqualMessage(entries.size(), 2, "the reset commit should replace, not append");
    Test.assertEqual(entries[1][SessionLog.F_POINTS] as Number, 100);
    Test.assertEqual(entries[0][SessionLog.F_POINTS] as Number, 25);
    return true;
}

(:test)
function sessionLog_repeatedStopsKeepOneEntry(logger as Logger) as Boolean {
    // start, stop, resume, stop, reset: three commits, one session, the last one wins.
    var entries = [] as Array<SessionLog.Entry>;
    entries = SessionLog.upsert(entries, testEntry(1000, 25));
    entries = SessionLog.upsert(entries, testEntry(1000, 50));
    entries = SessionLog.upsert(entries, testEntry(1000, 100));
    Test.assertEqual(entries.size(), 1);
    Test.assertEqual(entries[0][SessionLog.F_POINTS] as Number, 100);
    return true;
}

(:test)
function sessionLog_upsertOnlyMatchesTheSameStart(logger as Logger) as Boolean {
    Test.assertEqual(SessionLog.indexOfStart([] as Array<SessionLog.Entry>, 1000), -1);
    var entries = [testEntry(1000, 25), testEntry(2000, 50)] as Array<SessionLog.Entry>;
    Test.assertEqual(SessionLog.indexOfStart(entries, 2000), 1);
    Test.assertEqualMessage(SessionLog.indexOfStart(entries, 1500), -1,
        "a different session must never match");
    return true;
}

//! The step rows of reference/fitness_points_2026_18-64.csv, at every boundary.
(:test)
function classifier_2026StepTiers(logger as Logger) as Boolean {
    var schema = testSchema();
    Test.assertEqual(Classifier.stepPoints(0, schema), 0);
    Test.assertEqual(Classifier.stepPoints(4999, schema), 0);
    Test.assertEqual(Classifier.stepPoints(5000, schema), 50);
    Test.assertEqual(Classifier.stepPoints(9999, schema), 50);
    Test.assertEqual(Classifier.stepPoints(10000, schema), 100);
    Test.assertEqual(Classifier.stepPoints(40000, schema), 100);
    return true;
}

//! A day earns the better of its step points and its best session, never both (D-027).
(:test)
function classifier_dayTakesBetterOfStepsAndSession(logger as Logger) as Boolean {
    Test.assertEqual(Classifier.dayPoints(50, 200), 200);
    Test.assertEqual(Classifier.dayPoints(100, 0), 100);
    Test.assertEqual(Classifier.dayPoints(100, 100), 100);
    return true;
}
