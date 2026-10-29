import Toybox.Activity;
import Toybox.Lang;
import Toybox.Test;

//! SessionLog is the field's own log, so its tests stay with the field. The helpers
//! testSession and testSchema come from shared/test/ClassifierTest.mc.

//! check_sessions.py and quality_report.py parse these columns, so #033's move from a stored
//! entry to a log-only line must not change them.
(:test)
function sessionLog_csvColumnsUnchanged(logger as Logger) as Boolean {
    var session = new SessionSummary(1789484849, 1800, 1830, 140, null, null);
    var result = new ClassifyResult(100, 73.68, 74.0, "ok");
    Test.assertEqual(SessionLog.toCsv(session, 190, result, testSchema(), SessionLog.COMMIT_RESET),
        "SESSION,1789484849,1800,1830,140,736,190,100,ok," + testSchema().id + ",reset");
    var noHr = new SessionSummary(1789484849, 1800, 1830, null, null, null);
    var unscored = new ClassifyResult(0, 0.0, 0.0, "no_hr");
    Test.assertEqual(SessionLog.toCsv(noHr, 190, unscored, testSchema(), SessionLog.COMMIT_STOP),
        "SESSION,1789484849,1800,1830,-1,0,190,0,no_hr," + testSchema().id + ",stop");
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

//! The version line printed before each session's header (#046), for check_sessions.py.
(:test)
function sessionLog_versionLineNamesTheBuild(logger as Logger) as Boolean {
    Test.assertEqual(SessionLog.versionLine(), "VERSION," + Version.VERSION);
    return true;
}
