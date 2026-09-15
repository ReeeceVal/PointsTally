import Toybox.Lang;
import Toybox.Test;

// Uses TEST_MAX_HR (190) and the helpers in ClassifierTest.mc.

function testPreview(minutes as Number, avgHr as Number?, todayBest as Number) as LivePreview {
    return Classifier.preview(testSession(minutes, avgHr), TEST_MAX_HR, todayBest, testSchema());
}

(:test)
function preview_gainWithNoSessionToday(logger as Logger) as Boolean {
    Test.assertEqual(Classifier.weeklyGain(200, 0, true), 200);
    // 30 min at 70%: 200 points, all of it new.
    var preview = testPreview(30, 133, 0);
    Test.assertEqual(preview.result.points, 200);
    Test.assertEqual(preview.gain, 200);
    return true;
}

(:test)
function preview_gainBelowTodaysBest(logger as Logger) as Boolean {
    // Today already has 200: a live 100 adds nothing to the week.
    Test.assertEqual(Classifier.weeklyGain(100, 200, true), 0);
    Test.assertEqual(Classifier.weeklyGain(200, 200, true), 0);
    Test.assertEqual(testPreview(15, 133, 200).gain, 0);
    return true;
}

(:test)
function preview_gainAboveTodaysBest(logger as Logger) as Boolean {
    // Today has 100: a live 300 replaces it, so the week gains 200.
    Test.assertEqual(Classifier.weeklyGain(300, 100, true), 200);
    Test.assertEqual(testPreview(30, 152, 100).gain, 200);
    // Without the best-session-per-day rule every session counts in full.
    Test.assertEqual(Classifier.weeklyGain(100, 200, false), 100);
    return true;
}

(:test)
function preview_hrThresholdsFromTiers(logger as Logger) as Boolean {
    // The scale's tick marks: each distinct tier threshold once, lowest first.
    var thresholds = Classifier.hrThresholds(testSchema());
    Test.assertEqual(thresholds.size(), 3);
    Test.assertEqual(thresholds[0], 60);
    Test.assertEqual(thresholds[1], 70);
    Test.assertEqual(thresholds[2], 80);
    return true;
}

(:test)
function preview_hrScalePosition(logger as Logger) as Boolean {
    // 40-100% across 300 px: 20 px per 4%, readings outside pinned to the ends.
    Test.assertEqual(FieldDisplay.scaleOffset(40.0, 300), 0);
    Test.assertEqual(FieldDisplay.scaleOffset(70.0, 300), 150);
    Test.assertEqual(FieldDisplay.scaleOffset(100.0, 300), 300);
    Test.assertEqual(FieldDisplay.scaleOffset(25.0, 300), 0);
    Test.assertEqual(FieldDisplay.scaleOffset(112.5, 300), 300);
    return true;
}

function expectNextTier(preview as LivePreview, points as Number, secToGo as Number) as Void {
    var tier = preview.nextTier;
    Test.assertMessage(tier != null, "expected a next tier of " + points);
    if (tier != null) {
        Test.assertEqual(tier.points, points);
        Test.assertEqual(preview.secToNextTier, secToGo);
    }
}

(:test)
function preview_nextTimeTier(logger as Logger) as Boolean {
    // 137 bpm = 72%: 100 at 15 min, then 200 at 30 min.
    expectNextTier(testPreview(10, 137, 0), 100, 5 * 60);
    expectNextTier(testPreview(20, 137, 0), 200, 10 * 60);
    // 162 bpm = 85%: at 30 min both the 70% (200) and 80% (300) tiers apply; 300 wins.
    expectNextTier(testPreview(20, 162, 0), 300, 10 * 60);
    // 124 bpm = 65%: 100 now, 200 at 60 min.
    expectNextTier(testPreview(45, 124, 0), 200, 15 * 60);
    // 65% for 95 min already scores 300: nothing more at this heart rate.
    Test.assert(testPreview(95, 124, 0).nextTier == null);
    // Below 60% no tier is reachable by time alone.
    Test.assert(testPreview(10, 100, 0).nextTier == null);
    // 113 bpm = 59.47%, rounded up to 60%: the preview agrees with the committed score.
    expectNextTier(testPreview(20, 113, 0), 100, 10 * 60);
    return true;
}
