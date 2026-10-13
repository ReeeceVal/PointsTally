import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// The glance app's own logic (ROADMAP #016): rebuild jobs that survive being killed, migration
// from the spike, the journal's eviction order, and the day model. These run in the simulator
// against its Storage, so each test starts by clearing the app's keys.

//! HR samples one a minute at `bpm`, from five minutes before `start` to `end`, and a source
//! that feeds them as SensorHistory would. It can throw on chosen chunks, as if the watchdog
//! had killed the wake there.
class FakeSource extends HrSource {

    var samples as Array<Array<Number>>;
    var chunk as Number = 0;
    //! Chunk numbers (from 0) that throw instead of returning; -1 for all of them.
    var dieOn as Array<Number> = [] as Array<Number>;

    public function initialize(start as Number, end as Number, bpm as Number) {
        HrSource.initialize();
        samples = [] as Array<Array<Number>>;
        for (var at = start - 300; at <= end; at += 60) {
            samples.add([at, bpm] as Array<Number>);
        }
    }

    public function stream(from as Number, acc as HrAccumulator, limit as Number) as Number {
        streamed = 0;
        var thisChunk = chunk;
        chunk++;
        if (dieOn.indexOf(thisChunk) >= 0 || dieOn.indexOf(-1) >= 0) {
            throw new KilledForTest();
        }
        for (var i = 0; i < samples.size(); i++) {
            var at = samples[i][0];
            if (at > acc.end) {
                return HrHistory.STREAM_DONE;
            }
            if (at >= from && at > acc.lastAt) {
                acc.add(at, samples[i][1]);
                streamed++;
                if (streamed >= limit) {
                    return HrHistory.STREAM_MORE;
                }
            }
        }
        return HrHistory.STREAM_DONE;
    }
}

const TEST_KEYS = ["sessions", "job", "thisweek", "weeks", "daysteps", "manual", "health", "jnl", "jseq",
                   "jprinted", "jevicted", "results", "done", "v", "installed", "answers",
                   "stepalert", "stepalertson", "waking"] as Array<String>;

//! A clean app with max HR 190, and one history entry: a walk that started 2 hours ago.
function rebuildSetup(minutes as Number) as Array<Number> {
    Store.killAfter = -1;
    Journal._pending = [] as Array<String>;
    Health._values = null;
    for (var i = 0; i < TEST_KEYS.size(); i++) {
        Storage.deleteValue(TEST_KEYS[i]);
    }
    Storage.setValue("v", Store.VERSION);
    Storage.setValue("installed", Time.now().value() - 30 * 86400);
    Properties.setValue("maxHrOverride", 190);
    var start = Time.now().value() - 2 * 3600 - minutes * 60;
    var entry = [start, minutes * 60, 3000, Activity.SPORT_WALKING] as Array<Number>;
    Rebuild.historyForTest = [entry] as Array<Array<Number>>;
    return entry;
}

function rebuildTeardown() as Void {
    Store.killAfter = -1;
    Rebuild.historyForTest = null;
    Week.stepsForTest = null;
    Properties.setValue("maxHrOverride", 0);
}

//! Wakes until nothing is pending (at most `limit` times), swallowing test kills.
function wakeUntilDone(source as HrSource, limit as Number) as Number {
    for (var i = 0; i < limit; i++) {
        try {
            if (!Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source)) {
                return i + 1;
            }
        } catch (e instanceof KilledForTest) {
            Store.killAfter = -1;
        }
    }
    return -1;
}

(:test)
function rebuild_scoresARowWithItsRange(logger as Logger) as Boolean {
    // 40 minutes at 129: 125-133 (band 4) spans 60-69% and 70%, so 100-200, tentative.
    var entry = rebuildSetup(40);
    var start = entry[0];
    var pending = Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, new FakeSource(start, start + 2400, 129));
    var rows = Store.sessions();
    rebuildTeardown();
    Test.assertMessage(!pending, "nothing should be pending");
    Test.assertEqual(rows.size(), 1);
    var row = rows[0];
    Test.assertEqual(row[Store.S_START], start);
    Test.assertEqual(row[Store.S_AVG_X10], 1290);
    Test.assertEqual(row[Store.S_LOW], 100);
    Test.assertEqual(row[Store.S_EST], 100);
    Test.assertEqual(row[Store.S_HIGH], 200);
    Test.assertEqual(row[Store.S_HR_SOURCE], Store.HR_REBUILT);
    Test.assertEqual(row[Store.S_FLAGS], Store.FLAG_TENTATIVE);
    return true;
}

(:test)
function rebuild_sparseWindowIsTentative(logger as Logger) as Boolean {
    // 40 minutes at 122 is firm (118-126 all 60-69%), but 20 samples is under 80% of 40.
    var entry = rebuildSetup(40);
    var start = entry[0];
    var source = new FakeSource(start, start + 2400, 122);
    var thin = [] as Array<Array<Number>>;
    for (var i = 0; i < source.samples.size(); i += 2) {
        thin.add(source.samples[i]);
    }
    source.samples = thin;
    Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source);
    var row = Store.sessions()[0];
    rebuildTeardown();
    Test.assertEqual(row[Store.S_LOW], 0);
    Test.assertEqual(row[Store.S_HIGH], 100);
    Test.assertEqual(row[Store.S_FLAGS], Store.FLAG_TENTATIVE | Store.FLAG_SPARSE);
    return true;
}

(:test)
function rebuild_survivesAKillAtEveryWrite(logger as Logger) as Boolean {
    for (var k = 0; k < 20; k++) {
        var entry = rebuildSetup(40);
        var start = entry[0];
        var source = new FakeSource(start, start + 2400, 129);
        Store.killAfter = k;
        try {
            Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source);
        } catch (e instanceof KilledForTest) {
        }
        Store.killAfter = -1;
        var wakes = wakeUntilDone(source, 6);
        var rows = Store.sessions();
        var job = Store.get(Store.KEY_JOB);
        rebuildTeardown();
        Test.assertMessage(wakes > 0, "kill after " + k + " writes: still pending after 6 wakes");
        Test.assertMessage(rows.size() == 1, "kill after " + k + " writes: " + rows.size() + " rows");
        Test.assertMessage(rows[0][Store.S_START] == start && rows[0][Store.S_LOW] == 100,
            "kill after " + k + " writes: wrong row");
        Test.assertMessage(job == null, "kill after " + k + " writes: the job was left behind");
    }
    return true;
}

(:test)
function rebuild_longSessionResumesAcrossWakes(logger as Logger) as Boolean {
    // 600 minutes is 606 samples with the lead-in: one chunk of 500, then the rest. The second
    // chunk dies once, so it's retried at half size; nothing may be counted twice.
    var entry = rebuildSetup(600);
    var start = entry[0];
    var source = new FakeSource(start, start + 36000, 120);
    source.dieOn = [1] as Array<Number>;
    var first = Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source);
    var wakes = wakeUntilDone(source, 6);
    var rows = Store.sessions();
    rebuildTeardown();
    Test.assertMessage(first, "the first wake should leave the job pending");
    Test.assertMessage(wakes > 0, "never finished");
    Test.assertEqual(rows.size(), 1);
    Test.assertEqual(rows[0][Store.S_SAMPLES], 601);  // the samples inside the window
    Test.assertEqual(rows[0][Store.S_AVG_X10], 1200);
    return true;
}

(:test)
function rebuild_abandonedIsUnknownNotLost(logger as Logger) as Boolean {
    var entry = rebuildSetup(40);
    var start = entry[0];
    var source = new FakeSource(start, start + 2400, 129);
    source.dieOn = [-1] as Array<Number>;
    wakeUntilDone(source, 6);
    var rows = Store.sessions();
    var job = Store.get(Store.KEY_JOB);
    rebuildTeardown();
    Test.assertEqual(rows.size(), 1);
    Test.assertEqual(rows[0][Store.S_HR_SOURCE], Store.HR_NONE);
    Test.assertEqual(rows[0][Store.S_FLAGS] & Store.FLAG_ABANDONED, Store.FLAG_ABANDONED);
    // A walk earns nothing without heart rate, and up to 300 with it (30+ minutes at 80%+).
    Test.assertEqual(rows[0][Store.S_LOW], 0);
    Test.assertEqual(rows[0][Store.S_HIGH], 300);
    Test.assertMessage(job == null, "the job was left behind");
    return true;
}

(:test)
function rebuild_migratesTheSpikesRows(logger as Logger) as Boolean {
    var entry = rebuildSetup(40);
    var start = entry[0];
    Storage.deleteValue("v");
    // The spike's row: [start, points, avg HR x10, samples, estimator, when, duration], and an
    // unknown one, which is left for an ordinary rebuild.
    Storage.setValue("results", [
        [start, 100, 1225, 40, "SH-T", start + 2500, 2400],
        [start - 86400, -1, -1, 0, "SH-T", start, 1800]
    ] as Array<Storage.ValueType>);
    Storage.setValue("buf", ["UAH,1"] as Array<Storage.ValueType>);
    var source = new FakeSource(start, start + 2400, 150);
    source.dieOn = [-1] as Array<Number>;  // migration must not read the HR history
    Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source);
    var rows = Store.sessions();
    var version = Storage.getValue("v");
    var results = Storage.getValue("results");
    var buf = Storage.getValue("buf");
    rebuildTeardown();
    Test.assertEqual(rows.size(), 1);
    Test.assertEqual(rows[0][Store.S_AVG_X10], 1225);
    Test.assertEqual(rows[0][Store.S_LOW], 100);  // 122.5 rounds to 123; 119-127 at band 4: firm
    Test.assertEqual(rows[0][Store.S_HIGH], 100);
    Test.assertMessage(version instanceof Number && version.toNumber() == Store.VERSION, "version not set");
    Test.assertMessage(results == null && buf == null, "the spike's keys are still there");
    return true;
}

(:test)
function journal_evictsDiagnosticsFirst(logger as Logger) as Boolean {
    var entries = ["31|CHUNK,aaaa", "12|RECON,bbbb", "23|ABANDON,cc", "34|CHUNK,dddd", "15|RECON,eeee"] as Array<String>;
    // 13 characters each, 65 in all.
    var kept = Journal.trim(entries, 65);
    Test.assertEqual(kept.size(), 5);
    kept = Journal.trim(entries, 40);  // both CHUNK lines go
    Test.assertEqual(kept.size(), 3);
    Test.assertEqual(kept[0], "12|RECON,bbbb");
    Test.assertEqual(kept[1], "23|ABANDON,cc");
    kept = Journal.trim(entries, 26);  // then the problem
    Test.assertEqual(kept.size(), 2);
    Test.assertEqual(kept[1], "15|RECON,eeee");
    kept = Journal.trim(entries, 13);  // then the oldest result
    Test.assertEqual(kept.size(), 1);
    Test.assertEqual(kept[0], "15|RECON,eeee");
    return true;
}

(:test)
function journal_printsEachLineOnce(logger as Logger) as Boolean {
    rebuildSetup(40);
    Journal.result("RECON,1");
    Journal.diag("CHUNK,1");
    Journal.flush();
    Journal.printNew();
    var printed = Store.number(Journal.KEY_PRINTED, 0);
    Journal.printNew();  // nothing new: nothing printed, watermark unchanged
    var again = Store.number(Journal.KEY_PRINTED, 0);
    Journal.result("RECON,2");
    Journal.flush();
    Journal.printNew();
    var third = Store.number(Journal.KEY_PRINTED, 0);
    rebuildTeardown();
    Test.assertEqual(printed, 2);
    Test.assertEqual(again, 2);
    Test.assertEqual(third, 3);
    return true;
}

//! A row for the day model: [start, duration, -1, sport, avg x10, samples, low, est, high, source, flags, at].
function dayRow(start as Number, minutes as Number, low as Number, high as Number, source as Number) as Array<Number> {
    return [start, minutes * 60, -1, Activity.SPORT_WALKING, source == Store.HR_NONE ? -1 : 1200, minutes,
            low, low, high, source, high > low ? Store.FLAG_TENTATIVE : 0, start] as Array<Number>;
}

(:test)
function week_dayTakesTheBestAndFlagsDoubt(logger as Logger) as Boolean {
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    var day = 1000 * 86400;
    var none = [] as Array<Array<Number>>;
    // 7,000 steps (50) and a tentative 100-200 session: 100-200, the session counted.
    var model = Week.day(day, [dayRow(day + 3600, 40, 100, 200, Store.HR_REBUILT)] as Array<Array<Number>>,
        7000, none, schema);
    Test.assertEqual(model[Week.D_LOW], 100);
    Test.assertEqual(model[Week.D_HIGH], 200);
    Test.assertEqual(model[Week.D_CODE], Week.C_SESSION | Week.F_TENTATIVE);
    // 12,000 steps (100) and a 0-100 session: firm at 100 from steps (D-033's example).
    model = Week.day(day, [dayRow(day + 3600, 40, 0, 100, Store.HR_REBUILT)] as Array<Array<Number>>,
        12000, none, schema);
    Test.assertEqual(model[Week.D_HIGH], 100);
    Test.assertEqual(model[Week.D_CODE], Week.C_STEPS);
    // An unknown session (0, up to 300) on a 50-step-point day: 50, with a "+?", no range.
    model = Week.day(day, [dayRow(day + 3600, 40, 0, 300, Store.HR_NONE)] as Array<Array<Number>>,
        6000, none, schema);
    Test.assertEqual(model[Week.D_LOW], 50);
    Test.assertEqual(model[Week.D_HIGH], 50);
    Test.assertEqual(model[Week.D_UNKNOWN], 1);
    Test.assertEqual(model[Week.D_CODE], Week.C_STEPS | Week.F_UNKNOWN);
    // A manual 100 beats the steps; a session past midnight counts on the next day.
    model = Week.day(day, [dayRow(day - 1800, 40, 300, 300, Store.HR_REBUILT)] as Array<Array<Number>>,
        6000, [[day, 100, 0] as Array<Number>] as Array<Array<Number>>, schema);
    Test.assertEqual(model[Week.D_LOW], 300);
    Test.assertEqual(model[Week.D_CODE], Week.C_SESSION);
    model = Week.day(day, none, 6000, [[day, 100, 0] as Array<Number>] as Array<Array<Number>>, schema);
    Test.assertEqual(model[Week.D_CODE], Week.C_MANUAL);
    return true;
}
