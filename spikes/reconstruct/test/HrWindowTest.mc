import Toybox.Activity;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// Tests for the spike's estimators (ROADMAP #027). HrWindow is pure, so these cover it
// completely; the rest of the spike needs a watch and is answered by the log.

// Max HR 190 (age 30): 60% = 114 bpm, 70% = 133 bpm, 80% = 152 bpm. The field's test files
// aren't compiled here, so the spike keeps its own copy of this.
const SPIKE_MAX_HR = 190;

function samples(pairs as Array<Array<Number>>) as Array<Array<Number>> {
    return pairs;
}

function expectMean(actual as Float?, expected as Float, label as String) as Void {
    Test.assertMessage(actual != null, label + ": expected " + expected + ", got null");
    var value = actual as Float;
    // Floats, so compare within a hundredth of a bpm.
    var diff = value - expected;
    Test.assertMessage(diff > -0.01 && diff < 0.01,
        label + ": expected " + expected + ", got " + value);
}

(:test)
function hrWindow_meanOfSamplesInsideWindow(logger as Logger) as Boolean {
    var hr = samples([[100, 120], [200, 130], [300, 140]] as Array<Array<Number>>);
    expectMean(HrWindow.mean(hr, 100, 300), 130.0, "three samples");
    return true;
}

(:test)
function hrWindow_samplesOutsideWindowIgnored(logger as Logger) as Boolean {
    var hr = samples([[50, 60], [100, 120], [200, 140], [500, 200]] as Array<Array<Number>>);
    expectMean(HrWindow.mean(hr, 100, 200), 130.0, "mean ignores outside");
    Test.assertEqual(HrWindow.countInside(hr, 100, 200), 2);
    return true;
}

(:test)
function hrWindow_boundarySamplesInclusive(logger as Logger) as Boolean {
    // Both ends count: a sample exactly at the start or the end belongs to the session.
    var hr = samples([[100, 100], [200, 200]] as Array<Array<Number>>);
    expectMean(HrWindow.mean(hr, 100, 200), 150.0, "both ends");
    expectMean(HrWindow.mean(hr, 101, 200), 200.0, "start excluded by one second");
    expectMean(HrWindow.mean(hr, 100, 199), 100.0, "end excluded by one second");
    return true;
}

(:test)
function hrWindow_emptyWindowIsUnknown(logger as Logger) as Boolean {
    // The samples are long before the window, so nothing holds into it (MAX_HOLD_SEC).
    var hr = samples([[10, 120], [20, 130]] as Array<Array<Number>>);
    // No samples in the window is unknown, never 0 bpm (VISION principle 5).
    Test.assert(HrWindow.mean(hr, 1000, 2000) == null);
    Test.assert(HrWindow.timeWeighted(hr, 1000, 2000) == null);
    Test.assert(HrWindow.mean([] as Array<Array<Number>>, 0, 100) == null);
    Test.assert(HrWindow.timeWeighted([] as Array<Array<Number>>, 0, 100) == null);
    return true;
}

(:test)
function hrWindow_timeWeightedUnevenIntervals(logger as Logger) as Boolean {
    // A 10 s sample at 100 and a 110 s sample at 160 average 155 by time, not 130 by count.
    var hr = samples([[0, 100], [10, 160]] as Array<Array<Number>>);
    expectMean(HrWindow.timeWeighted(hr, 0, 119), 155.0, "time weighted");
    expectMean(HrWindow.mean(hr, 0, 119), 130.0, "plain mean");
    return true;
}

(:test)
function hrWindow_timeWeightedClipsFirstAndLastSample(logger as Logger) as Boolean {
    // Window 50..149. The 0 s sample holds 50..99 (50 s at 100), the 100 s one 100..149 (50 s
    // at 200), so the average is 150. The 200 s sample is outside and holds nothing.
    var hr = samples([[0, 100], [100, 200], [200, 60]] as Array<Array<Number>>);
    expectMean(HrWindow.timeWeighted(hr, 50, 149), 150.0, "clipped at both ends");
    return true;
}

(:test)
function hrWindow_priorSampleHoldsIntoWindow(logger as Logger) as Boolean {
    // The only sample is from before the session, but it is what the watch last measured, so it
    // holds through the window. Sparse history makes this the common case for a short session.
    var hr = samples([[0, 140]] as Array<Array<Number>>);
    expectMean(HrWindow.timeWeighted(hr, 100, 200), 140.0, "prior sample holds");
    Test.assert(HrWindow.mean(hr, 100, 200) == null);  // the plain mean has nothing inside
    return true;
}

//! A sample stands for at most MAX_HOLD_SEC. Otherwise one reading from before a gap would be
//! spread over the whole gap, and a session the watch measured nothing during would still get an
//! average — exactly the "close but wrong" number VISION rules out.
(:test)
function hrWindow_staleSampleDoesNotHoldForever(logger as Logger) as Boolean {
    var hr = samples([[0, 140]] as Array<Array<Number>>);
    // Within the hold: the whole window is covered by the prior sample.
    expectMean(HrWindow.timeWeighted(hr, 100, 200), 140.0, "inside the hold");
    // Past it: nothing covers the window, so the answer is unknown.
    Test.assert(HrWindow.timeWeighted(hr, 400, 500) == null);
    // A gap between two samples is not a plateau: only the held seconds count. The 0 s sample
    // holds 0..299 and the 1,000 s one 1,000..1,299, so a window over the gap sees only the
    // second sample's first 100 seconds.
    var gapped = samples([[0, 100], [1000, 200]] as Array<Array<Number>>);
    expectMean(HrWindow.timeWeighted(gapped, 500, 1099), 200.0, "across a gap");
    return true;
}

(:test)
function hrWindow_singleSample(logger as Logger) as Boolean {
    var hr = samples([[150, 133]] as Array<Array<Number>>);
    expectMean(HrWindow.mean(hr, 100, 200), 133.0, "single sample mean");
    expectMean(HrWindow.timeWeighted(hr, 100, 200), 133.0, "single sample weighted");
    return true;
}

(:test)
function hrWindow_unsortedInputHandled(logger as Logger) as Boolean {
    // The SensorHistory iterator is newest first by default, so the input may be reversed.
    var reversed = samples([[200, 60], [100, 200], [0, 100]] as Array<Array<Number>>);
    expectMean(HrWindow.timeWeighted(reversed, 50, 149), 150.0, "newest first");
    var sorted = HrWindow.sortByTime(reversed);
    Test.assertEqual(sorted[0][0], 0);
    Test.assertEqual(sorted[2][0], 200);
    return true;
}

//! What HRPROBE and HRGAPS report. The gap histogram is the thing that says whether the watch
//! samples faster during an activity than the 60 s it uses at rest — the ceiling on how close
//! any estimator can get (Q3, Q4) — so it is worth a test of its own.
(:test)
function hrGaps_bucketsAndMedian(logger as Logger) as Boolean {
    var gaps = new HrGaps();
    Test.assertEqual(gaps.median(), -1);          // nothing seen yet
    Test.assertEqual(gaps.oldest, -1);
    // Newest first, as the probe reads: 120 s apart, then one long power-cycle gap.
    gaps.add(4000);
    gaps.add(240);
    gaps.add(120);
    gaps.add(0);
    Test.assertEqual(gaps.count, 4);
    Test.assertEqual(gaps.oldest, 0);
    Test.assertEqual(gaps.newest, 4000);
    // The median gap is 120 s whichever way round the samples arrived, and the 3760 s gap sits
    // in the "more than 300" bucket rather than dragging the middle with it.
    Test.assertEqual(gaps.median(), 120);
    Test.assertEqual(gaps.buckets[gaps.bucketFor(120)], 2);
    Test.assertEqual(gaps.buckets[gaps.buckets.size() - 1], 1);
    Test.assertEqual(gaps.bucketFor(1), 0);
    Test.assertEqual(gaps.bucketFor(60), 6);
    Test.assertEqual(gaps.bucketFor(301), 9);

    // A one-second cadence is the case that would break the window reads, so it must be
    // visible in the histogram rather than rounded into the same bucket as a minute.
    var fast = new HrGaps();
    for (var t = 0; t < 10; t++) {
        fast.add(t);
    }
    Test.assertEqual(fast.median(), 1);
    return true;
}

//! The history iterator gave oldest first on the VA5, and process() takes the first entries it
//! is handed, so the sort is what stops the spike reconstructing a year-old activity instead of
//! the one that just finished.
(:test)
function recon_historySortedNewestFirst(logger as Logger) as Boolean {
    var rows = [[100, 60, 0, 1], [300, 60, 0, 1], [200, 60, 0, 1]] as Array<Array<Number>>;
    var sorted = Reconstruct.sortNewestFirst(rows);
    Test.assertEqual(sorted[0][0], 300);
    Test.assertEqual(sorted[1][0], 200);
    Test.assertEqual(sorted[2][0], 100);
    Test.assertEqual(Reconstruct.sortNewestFirst([] as Array<Array<Number>>).size(), 0);
    return true;
}

//! When the log buffer overflows, the raw samples go and the findings stay. Getting this the
//! wrong way round would have lost a whole session's SensorHistory estimators on the first real
//! session, silently (Q12).
(:test)
function spikeLog_dropsSamplesBeforeFindings(logger as Logger) as Boolean {
    var buffer = [] as Array<String>;
    for (var i = 0; i < SpikeLog.MAX_BUFFER_LINES; i++) {
        buffer.add("HRS,100,sh," + i + ",120");
    }
    buffer.add("RECON,100,SH-T,30,1200,1800,-1,1,190,300,ok,-1,-1");
    buffer.add("BUDGET,100,20000,21000,900");

    var dropped = SpikeLog.trim(buffer);
    var kept = SpikeLog._trimmed;
    Test.assertEqual(dropped, 2);
    Test.assertEqual(kept.size(), SpikeLog.MAX_BUFFER_LINES);
    Test.assert(SpikeLog.isKind(kept[kept.size() - 2], "RECON,"));
    Test.assert(SpikeLog.isKind(kept[kept.size() - 1], "BUDGET,"));
    // The oldest samples are the ones that went, not the newest.
    Test.assert(SpikeLog.isKind(kept[0], "HRS,"));
    Test.assertEqual(kept[0], "HRS,100,sh,2,120");

    // A buffer inside its limits is left exactly as it is.
    var small = ["RECON,1,SH-T,1,1200,60,-1,1,190,0,below_tiers,-1,-1"] as Array<String>;
    Test.assertEqual(SpikeLog.trim(small), 0);
    Test.assertEqual(SpikeLog._trimmed.size(), 1);
    return true;
}

//! The tier-boundary columns in each RECON line are what lets the PC report say how close a
//! session was to changing tier, without the PC tool knowing anything about tiers (D-015). They
//! are found by probing the Classifier, so they are checkable here.
(:test)
function recon_boundaryColumnsFindTheTierEdges(logger as Logger) as Boolean {
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);

    // The 12 Sep session: 91 min at 116 bpm of max 196 scores 300, the best there is. One bpm
    // lower is 59% after rounding (D-024) and scores nothing, and nothing pays more than 300.
    var walk = new SessionSummary(0, 5474, 5474, 116, null, null);
    Test.assertEqual(Reconstruct.boundaryBpmX10(walk, 196, schema, false), 1150);
    Test.assertEqual(Reconstruct.boundaryBpmX10(walk, 196, schema, true), -1);
    // The probe mutates one session object to avoid allocating, so it must put it back.
    Test.assertMessage(walk.avgHr != null && walk.avgHr == 116, "the probe changed the session");

    // 30 min at 133 bpm of max 190 is the 70% tier (200). The boundaries follow the rounded
    // percentage (D-024), not the exact one: at 131 bpm (68.9%, rounded to 69%) it drops to the
    // 60% tier's 100, and at 151 bpm (79.5%, rounded to 80%) the 80% tier already pays 300.
    var session = new SessionSummary(0, 1800, 1800, 133, null, null);
    Test.assertEqual(Reconstruct.boundaryBpmX10(session, SPIKE_MAX_HR, schema, false), 1310);
    Test.assertEqual(Reconstruct.boundaryBpmX10(session, SPIKE_MAX_HR, schema, true), 1510);

    // No heart rate and no max HR mean there is no boundary to report, not a boundary of 0.
    var noHr = new SessionSummary(0, 1800, 1800, null, null, null);
    Test.assertEqual(Reconstruct.boundaryBpmX10(noHr, 190, schema, true), -1);
    Test.assertEqual(Reconstruct.boundaryBpmX10(session, 0, schema, true), -1);
    return true;
}

//! A smoke test for the paths that otherwise only ever run on the watch, where a crash would
//! cost wear days: reading both histories, the whole catch-up pass, the probe, the step log and
//! the max HR resolution. It asserts shapes and invariants rather than values, because what the
//! simulator supplies varies — the numbers themselves are what the wear days are for.
(:test)
function recon_runsAgainstTheSimulatorsHistory(logger as Logger) as Boolean {
    var now = Time.now().value();
    var sensor = HrHistory.readWindow(HrHistory.SOURCE_SENSOR, now - 3600, now);
    var monitor = HrHistory.readWindow(HrHistory.SOURCE_MONITOR, now - 3600, now);
    Test.assert(sensor != null && monitor != null);
    Test.assert(sensor.size() <= HrHistory.MAX_SAMPLES);
    // The window is what bounds the read, so nothing outside it may come back.
    for (var i = 0; i < sensor.size(); i++) {
        Test.assert(sensor[i][0] >= now - 3600 && sensor[i][0] <= now);
    }
    // A window that ends before it starts is empty, not an error.
    Test.assertEqual(HrHistory.readWindow(HrHistory.SOURCE_SENSOR, now, now - 10).size(), 0);
    // A window before any sample must stay unknown, whatever the history holds.
    Test.assert(HrWindow.mean(sensor, 0, 1) == null);
    Test.assert(HrWindow.timeWeighted(sensor, 0, 1) == null);

    var history = Reconstruct.readHistory();
    Test.assert(history != null);
    // The whole catch-up path, including scoring and logging, must not throw.
    Reconstruct.process(Reconstruct.TRIGGER_CATCHUP);
    HrHistory.logProbe(HrHistory.SOURCE_SENSOR, 3600);
    Steps.log();

    // Either a plausible max HR or an honest 0, never a nonsense number (0 scores as no_max_hr).
    var maxHr = Reconstruct.resolveMaxHr();
    Test.assertMessage(maxHr == 0 || (maxHr >= 100 && maxHr <= 240), "max HR " + maxHr);

    SpikeLog.flush();
    Test.assert(SpikeLog.dump() >= 0);
    return true;
}

//! The reconstruction has to agree with the field on the sessions we already know the answer
//! for: the wear-test sessions of 12 and 15 Sep 2026, scored here from a rebuilt summary
//! through the same Classifier the field uses (D-015).
(:test)
function recon_scoresThroughClassifier(logger as Logger) as Boolean {
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);

    // 12 Sep: 91 minutes at an average of 116 bpm, max HR 196. The field logged 300 (D-024's
    // rounding). Rebuilt, the history gives one duration, used as both timer and elapsed.
    var walk = new SessionSummary(1789200000, 5474, 5474, 116, null, null);
    var walkResult = Classifier.classify(walk, 196, schema);
    Test.assertEqualMessage(walkResult.points, 300, "12 Sep: got " + walkResult.points);
    Test.assertEqual(walkResult.reason, "ok");

    // 15 Sep: a run below every HR tier that scores 100 on speed alone (D-023). The rebuilt
    // summary has only one duration, so the speed test uses the elapsed 1,939 s rather than the
    // timer's 1,937 s — still 10.5 km/h, still a speed workout.
    var run = new SessionSummary(1789484849, 1939, 1939, 114, 5695.0, Activity.SPORT_RUNNING);
    var runResult = Classifier.classify(run, 196, schema);
    Test.assertEqualMessage(runResult.points, 100, "15 Sep: got " + runResult.points);
    Test.assertEqual(runResult.reason, "ok_speed");

    // An HR the history couldn't supply must score nothing, not zero bpm.
    var unknown = new SessionSummary(1789200000, 3600, 3600, null, null, null);
    Test.assertEqual(Classifier.classify(unknown, 196, schema).reason, "no_hr");
    return true;
}
