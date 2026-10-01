import Toybox.Activity;
import Toybox.Lang;
import Toybox.Test;

// Tentative sessions and day ranges for rebuilt sessions (D-033, D-036, ROADMAP #016).
// Uses TEST_MAX_HR (190) and the helpers in ClassifierTest.mc and SpeedTest.mc. With the HR %
// rounded up (D-024), 113 bpm is the first at 60%, 132 the first at 70%, 151 the first at 80%.

function expectRange(session as SessionSummary, maxHr as Number, low as Number, high as Number,
                     label as String) as Void {
    var minutes = session.elapsedSec / 60;
    var range = Classifier.hrRange(session, maxHr, Classifier.rebuiltBand(minutes), testSchema());
    Test.assertEqualMessage(range[0], low, label + ": low " + range[0] + " expected " + low);
    Test.assertEqualMessage(range[1], high, label + ": high " + range[1] + " expected " + high);
}

function hrSession(minutes as Number, avgHr as Number?) as SessionSummary {
    return speedSession(Activity.SPORT_WALKING, minutes * 60, minutes * 60, null, avgHr);
}

(:test)
function range_bandNarrowsWithLength(logger as Logger) as Boolean {
    Test.assertEqual(Classifier.rebuiltBand(0), 5);
    Test.assertEqual(Classifier.rebuiltBand(29), 5);
    Test.assertEqual(Classifier.rebuiltBand(30), 4);
    Test.assertEqual(Classifier.rebuiltBand(89), 4);
    Test.assertEqual(Classifier.rebuiltBand(90), 3);
    Test.assertEqual(Classifier.rebuiltBand(300), 3);
    return true;
}

(:test)
function range_firmInTheMiddleOfATier(logger as Logger) as Boolean {
    expectRange(hrSession(45, 122), TEST_MAX_HR, 100, 100, "45 min at 122 (118-126 all 60-69%)");
    expectRange(hrSession(95, 120), TEST_MAX_HR, 300, 300, "95 min at 120 (117-123, band 3)");
    expectRange(hrSession(20, 140), TEST_MAX_HR, 100, 100, "20 min at 140 (135-145 all 70%+)");
    return true;
}

(:test)
function range_tentativeNearATierLine(logger as Logger) as Boolean {
    expectRange(hrSession(45, 129), TEST_MAX_HR, 100, 200, "45 min at 129 reaches 132");
    expectRange(hrSession(45, 115), TEST_MAX_HR, 0, 100, "45 min at 115 reaches down to 112");
    // Under 30 minutes only the 70% tier pays, and the wider band reaches 130-131 (69%).
    expectRange(hrSession(20, 135), TEST_MAX_HR, 0, 100, "20 min at 135");
    // 95 minutes at 115 is 300 whatever the band (90+ min at 60%+), but 112 is below 60%.
    expectRange(hrSession(95, 115), TEST_MAX_HR, 0, 300, "95 min at 115 reaches down to 112");
    expectRange(hrSession(95, 116), TEST_MAX_HR, 300, 300, "95 min at 116 (113-119)");
    return true;
}

(:test)
function range_unknownHeartRate(logger as Logger) as Boolean {
    // No HR: nothing without it, and the best the duration allows with it (30+ min at 80%).
    expectRange(hrSession(45, null), TEST_MAX_HR, 0, 300, "45 min, no HR");
    expectRange(hrSession(20, null), TEST_MAX_HR, 0, 100, "20 min, no HR");
    expectRange(hrSession(45, 129), 0, 0, 300, "45 min, no max HR");
    // A run fast enough for the speed tier keeps its 100 without heart rate.
    var run = speedSession(Activity.SPORT_RUNNING, 2700, 2700, 5250.0, null);
    expectRange(run, TEST_MAX_HR, 100, 300, "45 min run at 7 km/h, no HR");
    return true;
}

(:test)
function range_speedAndHeartRateTogether(logger as Logger) as Boolean {
    // 35 minutes at 7 km/h is 100 on speed; 129 bpm could be 100 or 200 on heart rate.
    var run = speedSession(Activity.SPORT_RUNNING, 2100, 2100, 4083.0, 129);
    expectRange(run, TEST_MAX_HR, 100, 200, "35 min run at 129");
    // The probe leaves the session as it found it.
    Test.assertMessage(run.avgHr == 129, "avgHr changed to " + run.avgHr);
    return true;
}

(:test)
function range_dayTakesTheBestOfEachEnd(logger as Logger) as Boolean {
    var none = [] as Array<Number>;
    var r = Classifier.dayRange(100, [0] as Array<Number>, [100] as Array<Number>, none);
    Test.assertMessage(r[0] == 100 && r[1] == 100, "steps 100 make a 0-100 session firm: " + r[0] + "-" + r[1]);
    r = Classifier.dayRange(50, [100] as Array<Number>, [200] as Array<Number>, none);
    Test.assertMessage(r[0] == 100 && r[1] == 200, "steps 50 and a 100-200 session: " + r[0] + "-" + r[1]);
    r = Classifier.dayRange(0, [0] as Array<Number>, [300] as Array<Number>, [100] as Array<Number>);
    Test.assertMessage(r[0] == 100 && r[1] == 300, "manual 100 and a 0-300 session: " + r[0] + "-" + r[1]);
    r = Classifier.dayRange(0, none, none, none);
    Test.assertMessage(r[0] == 0 && r[1] == 0, "an empty day: " + r[0] + "-" + r[1]);
    r = Classifier.dayRange(0, [100, 0] as Array<Number>, [100, 200] as Array<Number>, none);
    Test.assertMessage(r[0] == 100 && r[1] == 200, "two sessions: " + r[0] + "-" + r[1]);
    return true;
}
