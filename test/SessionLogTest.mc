import Toybox.Activity;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time.Gregorian;

//! SessionLog is the field's own storage and log, so its tests stay with the field. The
//! helpers testSession and testSchema come from shared/test/ClassifierTest.mc.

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

(:test)
function sessionLog_csvCarriesSpeedColumns(logger as Logger) as Boolean {
    var run = new SessionSummary(1789484849, 1937, 1939, 114, 5695.4, Activity.SPORT_RUNNING);
    var speed = Classifier.avgSpeedMph(run, testSchema());
    Test.assertEqual(speed, 10585);  // 5695.4 m over 1937 s of timer time = 10.585 km/h
    Test.assertEqual(SessionLog.captureCsv(run, 0, speed), ",1,0,5695,10585");
    var unknown = testSession(30, null);
    Test.assertEqual(SessionLog.captureCsv(unknown, null, Classifier.avgSpeedMph(unknown, testSchema())), ",-1,-1,-1,-1");
    return true;
}
