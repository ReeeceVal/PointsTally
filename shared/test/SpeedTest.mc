import Toybox.Activity;
import Toybox.Lang;
import Toybox.Test;

// Speed workouts: reference/fitness_points_speed_2026_18-64.csv and D-023.
// Uses TEST_MAX_HR (190) and the helpers in ClassifierTest.mc.

function speedSession(sport as Number?, timerSec as Number, elapsedSec as Number, distanceM as Float?,
                      avgHr as Number?) as SessionSummary {
    return new SessionSummary(0, timerSec, elapsedSec, avgHr, distanceM, sport);
}

function expectScore(session as SessionSummary, maxHr as Number, points as Number, reason as String,
                     label as String) as Void {
    var result = Classifier.classify(session, maxHr, testSchema());
    Test.assertEqualMessage(result.points, points, label + ": got " + result.points + " (" + result.reason + ")");
    Test.assertEqualMessage(result.reason, reason, label + ": reason " + result.reason + ", expected " + reason);
}

//! Every boundary of the speed table: [sport, seconds (timer and elapsed), metres, expected].
(:test)
function classifier_2026SpeedBoundaries(logger as Logger) as Boolean {
    var cases = [
        [Activity.SPORT_RUNNING, 1800, 2750, 100],  // exactly 30:00 at exactly 5.5 km/h
        [Activity.SPORT_RUNNING, 1800, 2749, 0],    // 1 m short
        [Activity.SPORT_RUNNING, 1799, 2750, 0],    // 29:59, even though it's faster
        [Activity.SPORT_SWIMMING, 1800, 750, 100],  // 1.5 km/h
        [Activity.SPORT_SWIMMING, 1800, 749, 0],
        [Activity.SPORT_SWIMMING, 1799, 750, 0],
        [Activity.SPORT_CYCLING, 1800, 5000, 100],  // 10 km/h
        [Activity.SPORT_CYCLING, 1800, 4999, 0],
        [Activity.SPORT_CYCLING, 1799, 5000, 0]
    ] as Array<Array<Number>>;

    var schema = testSchema();
    for (var i = 0; i < cases.size(); i++) {
        var c = cases[i];
        var session = speedSession(c[0], c[1], c[1], c[2].toFloat(), null);
        var result = Classifier.classify(session, TEST_MAX_HR, schema);
        Test.assertEqualMessage(result.points, c[3],
            // Not ", ": SDK 9.2.0 names string constants by Java's hashCode, and ", " collides
            // with the glance's "+?" (both 1396), which crashes the glance's test build.
            "sport " + c[0] + " with " + c[2] + " m in " + c[1] + " s: got " + result.points + ", expected " + c[3]);
    }
    return true;
}

(:test)
function classifier_speedNeedsAMatchingSport(logger as Logger) as Boolean {
    // 45 min at 7 km/h clears the running bar, but only a run counts.
    expectScore(speedSession(Activity.SPORT_WALKING, 2700, 2700, 5250.0, null), TEST_MAX_HR, 0, "no_hr", "walk");
    expectScore(speedSession(Activity.SPORT_GENERIC, 2700, 2700, 5250.0, null), TEST_MAX_HR, 0, "no_hr", "generic");
    expectScore(speedSession(null, 2700, 2700, 5250.0, null), TEST_MAX_HR, 0, "no_hr", "unknown sport");
    // A swim at running pace is still judged against the swimming bar, and a ride against cycling's.
    expectScore(speedSession(Activity.SPORT_CYCLING, 2700, 2700, 5250.0, null), TEST_MAX_HR, 0, "no_hr", "slow ride");
    return true;
}

(:test)
function classifier_speedSubSportsCountAsTheirSport(logger as Logger) as Boolean {
    // Sub-sports never reach the classifier: a treadmill run is a run, a pool swim a swim.
    expectScore(speedSession(Activity.SPORT_RUNNING, 1800, 1800, 3000.0, null), TEST_MAX_HR, 100, "ok_speed", "treadmill run");
    expectScore(speedSession(Activity.SPORT_SWIMMING, 1800, 1800, 900.0, null), TEST_MAX_HR, 100, "ok_speed", "pool swim");
    // An indoor ride with no distance sensor has no speed, so it can't qualify.
    expectScore(speedSession(Activity.SPORT_CYCLING, 3600, 3600, null, null), TEST_MAX_HR, 0, "no_hr", "indoor ride");
    return true;
}

(:test)
function classifier_speedUsesTimerTimeAndElapsedDuration(logger as Logger) as Boolean {
    // 3,000 m in 30 min moving inside 40 min elapsed: 6.0 km/h on timer time (4.5 on elapsed).
    expectScore(speedSession(Activity.SPORT_RUNNING, 1800, 2400, 3000.0, null), TEST_MAX_HR, 100, "ok_speed", "paused run");
    // 25 min moving inside 30 min elapsed: the 30 minutes are elapsed time, as for HR tiers.
    expectScore(speedSession(Activity.SPORT_RUNNING, 1500, 1800, 2400.0, null), TEST_MAX_HR, 100, "ok_speed", "short moving time");
    return true;
}

(:test)
function classifier_speedNeedsNoHeartRate(logger as Logger) as Boolean {
    expectScore(speedSession(Activity.SPORT_RUNNING, 1800, 1800, 3000.0, null), TEST_MAX_HR, 100, "ok_speed", "no HR");
    expectScore(speedSession(Activity.SPORT_RUNNING, 1800, 1800, 3000.0, 120), 0, 100, "ok_speed", "no max HR");
    return true;
}

(:test)
function classifier_higherOfHeartRateAndSpeed(logger as Logger) as Boolean {
    // 60 min at 70% on a fast run: 300 on HR beats 100 on speed.
    expectScore(speedSession(Activity.SPORT_RUNNING, 3600, 3600, 10000.0, 133), TEST_MAX_HR, 300, "ok", "HR wins");
    // 30 min at 60% on a fast run: 100 either way, and the tie keeps the HR reason.
    expectScore(speedSession(Activity.SPORT_RUNNING, 1800, 1800, 5000.0, 114), TEST_MAX_HR, 100, "ok", "tie");
    // A slow run still scores on HR: a speed bar is a way in, never a limit (D-009).
    expectScore(speedSession(Activity.SPORT_RUNNING, 2700, 2700, 3000.0, 133), TEST_MAX_HR, 200, "ok", "slow run");
    return true;
}

//! The wear-test run of Tue 15 Sep 2026 as the field captured it: 58.1% of max HR, below every HR
//! tier, officially awarded 100 as a speed-only workout.
(:test)
function classifier_capturedRunScoresOnSpeed(logger as Logger) as Boolean {
    var run = new SessionSummary(1789484849, 1937, 1939, 114, 5695.0, Activity.SPORT_RUNNING);
    expectScore(run, 196, 100, "ok_speed", "15 Sep run");
    return true;
}

(:test)
function classifier_bestSessionPerDayAcrossCategories(logger as Logger) as Boolean {
    var fastRun = speedSession(Activity.SPORT_RUNNING, 2100, 2100, 5833.0, null);
    // A 100-point speed session adds nothing to a day that already has a 200 on HR, and all of
    // itself to an empty day.
    Test.assertEqual(Classifier.preview(fastRun, TEST_MAX_HR, 200, testSchema()).gain, 0);
    Test.assertEqual(Classifier.preview(fastRun, TEST_MAX_HR, 0, testSchema()).gain, 100);
    return true;
}

function speedPreview(timerSec as Number, metres as Float, avgHr as Number?) as LivePreview {
    return Classifier.preview(speedSession(Activity.SPORT_RUNNING, timerSec, timerSec, metres, avgHr),
        TEST_MAX_HR, 0, testSchema());
}

(:test)
function preview_speedTierCountdown(logger as Logger) as Boolean {
    // 20 min at 10 km/h and 52% HR: the speed tier is 10 min away.
    expectNextTier(speedPreview(1200, 3333.0, 100), 100, 600);
    // Past 30 min it has scored, and at this HR there's nothing further.
    var done = speedPreview(2100, 5833.0, 100);
    Test.assertEqual(done.result.points, 100);
    Test.assertEqual(done.nextPoints, 0);
    // 72% HR for 10 min: HR's 100 at 15 min comes before speed's at 30...
    expectNextTier(speedPreview(600, 1667.0, 137), 100, 300);
    // ...and at 20 min HR's 200 at 30 min pays more than speed's 100.
    expectNextTier(speedPreview(1200, 3333.0, 137), 200, 600);
    // Too slow and no HR: nothing to count down to.
    Test.assertEqual(speedPreview(1200, 1333.0, null).nextPoints, 0);
    return true;
}

//! The line the field's speed row shows: the sport's lowest speed tier, none for other sports.
(:test)
function classifier_speedTierForSport(logger as Logger) as Boolean {
    var run = Classifier.speedTierFor(Activity.SPORT_RUNNING, testSchema());
    Test.assert(run != null);
    Test.assertEqual((run as SpeedTier).minMetresPerHour, 5500);
    Test.assertEqual((Classifier.speedTierFor(Activity.SPORT_SWIMMING, testSchema()) as SpeedTier).minMetresPerHour, 1500);
    Test.assertEqual((Classifier.speedTierFor(Activity.SPORT_CYCLING, testSchema()) as SpeedTier).minMetresPerHour, 10000);
    Test.assert(Classifier.speedTierFor(Activity.SPORT_WALKING, testSchema()) == null);
    Test.assert(Classifier.speedTierFor(null, testSchema()) == null);
    return true;
}
