import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Test;
import Toybox.Time;

// The glance app's own logic (ROADMAP #016): rebuild jobs that survive being killed, migration
// from the spike, the journal's pages, and the day model. These run in the simulator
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
                   "jprinted", "jevicted", "jpage", "jnl0", "jnl1", "jnl2", "jnl3", "results", "done", "v",
                   "installed", "answers",
                   "stepalert", "stepalertson", "alerts", "waking",
                   "apitoken", "apiseen", "apiasking", "apistate", "apiglance"] as Array<String>;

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
    // No Personal API key unless a test sets one (api-heart-rate): with one, questions wait.
    Properties.setValue("apiKey", "");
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

//! install-cutoff: this week's Saturday 00:00, as installCutoff finds it.
function cutoffSaturday() as Number {
    return Week.weekStart(Clock.today().value(), PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID));
}

//! install-cutoff: history entries around this week's Saturday, for an app installed at
//! `installed` (none when null). Returns the starts the history read keeps, oldest first, and
//! leaves the count of unrebuilt entries in Rebuild.unrebuilt.
function cutoffStarts(installed as Number?) as Array<Number> {
    rebuildSetup(40);
    if (installed != null) {
        Storage.setValue(Store.KEY_INSTALLED, installed);
    } else {
        Storage.deleteValue(Store.KEY_INSTALLED);
    }
    var saturday = cutoffSaturday();
    Rebuild.historyForTest = [
        [saturday - 7200, 3600, 3000, Activity.SPORT_WALKING],   // Friday 22:00-23:00: before
        [saturday - 3600, -1, 3000, Activity.SPORT_WALKING],     // Friday 23:00, no duration
        [saturday - 1200, 2400, 3000, Activity.SPORT_WALKING],   // Friday 23:40 to Saturday 00:20
        [saturday + 60, 600, 3000, Activity.SPORT_WALKING]       // Saturday, before the install
    ] as Array<Array<Number>>;
    var kept = Rebuild.readHistory(null, Rebuild.MAX_AGE_SEC, 10, Rebuild.installCutoff());
    rebuildTeardown();
    var starts = [] as Array<Number>;
    for (var i = kept.size() - 1; i >= 0; i--) {
        starts.add(kept[i][0] - saturday);
    }
    return starts;
}

(:test)
function rebuild_newInstallSkipsTheWeekBefore(logger as Logger) as Boolean {
    // Saturday 00:02, or now when that is still to come: in this week whenever the test runs.
    var installed = cutoffSaturday() + 120;
    var now = Clock.now().value();
    var starts = cutoffStarts(installed < now ? installed : now);
    Test.assertEqual(starts.toString(), [-1200, 60].toString());
    Test.assertEqual(Rebuild.unrebuilt, 2);
    return true;
}

(:test)
function rebuild_oldInstallKeepsEightDays(logger as Logger) as Boolean {
    var all = [-7200, -3600, -1200, 60].toString();
    Test.assertEqual(cutoffStarts(Clock.now().value() - 30 * 86400).toString(), all);
    Test.assertEqual(cutoffStarts(null).toString(), all);
    // An install time in the future (the clock was wrong at the first wake) cuts nothing.
    Test.assertEqual(cutoffStarts(Clock.now().value() + 3600).toString(), all);
    return true;
}

(:test)
function rebuild_installCutoffIsTheInstallWeeksSaturday(logger as Logger) as Boolean {
    rebuildSetup(40);
    var saturday = cutoffSaturday();
    Storage.setValue(Store.KEY_INSTALLED, saturday - 43200);   // Friday noon, the week before
    var lastWeek = Rebuild.installCutoff();
    Storage.setValue(Store.KEY_INSTALLED, saturday);           // Saturday 00:00 itself
    var thisWeek = Rebuild.installCutoff();
    rebuildTeardown();
    Test.assertEqual(lastWeek, saturday - 7 * 86400);
    Test.assertEqual(thisWeek, saturday);
    return true;
}

//! Flushes `count` journal lines of about 40 characters, `perWake` at a time, as wakes would.
function journalFill(count as Number, perWake as Number) as Void {
    for (var i = 1; i <= count; i++) {
        Journal.result("RECON,1792584642,SH-M,61,1142,3618," + i);
        if (i % perWake == 0 || i == count) {
            Journal.flush();
        }
    }
}

//! The characters in a stored page.
function journalPageChars(p as Number) as Number {
    var entries = Journal.page(p);
    var chars = 0;
    for (var i = 0; i < entries.size(); i++) {
        chars += entries[i].length();
    }
    return chars;
}

(:test)
function journal_pagesStayUnderTheirBudget(logger as Logger) as Boolean {
    rebuildSetup(40);
    journalFill(500, 7);  // about 20,000 characters, the ring three times over
    var sizes = [] as Array<Number>;
    for (var p = 0; p < Journal.PAGES; p++) {
        sizes.add(journalPageChars(p));
    }
    var newest = Store.number(Journal.KEY_PAGE, -1);
    // One wake with more lines than a page holds fills pages in turn.
    Journal._pending = [] as Array<String>;
    journalFill(100, 100);
    var big = 0;
    for (var p = 0; p < Journal.PAGES; p++) {
        big = journalPageChars(p) > big ? journalPageChars(p) : big;
    }
    var old = Storage.getValue(Journal.KEY);
    rebuildTeardown();
    for (var p = 0; p < sizes.size(); p++) {
        Test.assertMessage(sizes[p] > 0 && sizes[p] <= Journal.PAGE_CHARS, "page " + p + " holds " + sizes[p]);
    }
    Test.assertMessage(newest >= Journal.PAGES, "the ring should have wrapped: newest page " + newest);
    Test.assertMessage(big <= Journal.PAGE_CHARS, "a big wake made a page of " + big);
    Test.assertMessage(old == null, "nothing should write the old single value");
    return true;
}

(:test)
function journal_flushHoldsOnePage(logger as Logger) as Boolean {
    rebuildSetup(40);
    journalFill(300, 5);  // a full ring
    var n = Store.number(Journal.KEY_PAGE, 0);
    var before = System.getSystemStats().usedMemory;
    var entries = Journal.page(n);
    var held = System.getSystemStats().usedMemory - before;
    var size = entries.size();
    entries = null;
    rebuildTeardown();
    // The single value it replaces held about 9.9 KB when full (measured 29 Oct).
    Test.assertMessage(size > 0 && held < 4096, "a page of " + size + " lines held " + held + " bytes");
    return true;
}

(:test)
function journal_printsEveryStoredLineInOrder(logger as Logger) as Boolean {
    rebuildSetup(40);
    journalFill(300, 3);
    var printed = [] as Array<String>;
    Journal.printedForTest = printed;
    Journal.printAll();
    Journal.printedForTest = null;
    var stored = 0;
    for (var p = 0; p < Journal.PAGES; p++) {
        stored += Journal.page(p).size();
    }
    rebuildTeardown();
    // The lines, then HEALTH and JOURNAL.
    var lines = printed.size() - 2;
    Test.assertEqual(lines, stored);
    var first = 300 - stored + 1;  // the oldest pages went first, whole
    for (var i = 0; i < lines; i++) {
        Test.assertEqual(printed[i], "RECON,1792584642,SH-M,61,1142,3618," + (first + i));
    }
    var journal = printed[lines + 1];
    var tail = "," + first + ",300," + (300 - stored);
    Test.assertMessage(journal.find("JOURNAL,") == 0
        && Journal.part(journal, journal.length() - tail.length(), journal.length()).equals(tail),
        "JOURNAL line " + journal + " should end " + tail);
    return true;
}

(:test)
function journal_oldSingleValueIsPrintedThenDeleted(logger as Logger) as Boolean {
    rebuildSetup(40);
    Storage.setValue(Journal.KEY, ["11|RECON,a", "32|CHUNK,b", "13|RECON,c"] as Array<Storage.ValueType>);
    Storage.setValue(Journal.KEY_SEQ, 3);
    Storage.setValue(Journal.KEY_PRINTED, 1);
    Storage.setValue(Journal.KEY_EVICTED, 0);
    // A background wake adds a line without touching the old value.
    Journal.result("RECON,d");
    Journal.flush();
    var kept = Storage.getValue(Journal.KEY);
    var printed = [] as Array<String>;
    Journal.printedForTest = printed;
    Journal.printNew();
    Journal.printedForTest = null;
    var gone = Storage.getValue(Journal.KEY) == null && Storage.getValue(Journal.KEY_EVICTED) == null;
    var watermark = Store.number(Journal.KEY_PRINTED, 0);
    rebuildTeardown();
    Test.assertMessage(kept != null && (kept as Array).size() == 3, "the flush changed the old value");
    Test.assertEqual(printed.size(), 5);  // CHUNK,b, RECON,c, RECON,d, HEALTH, JOURNAL
    Test.assertEqual(printed[0], "CHUNK,b");
    Test.assertEqual(printed[1], "RECON,c");
    Test.assertEqual(printed[2], "RECON,d");
    Test.assertMessage(gone, "the old value should be deleted once printed");
    Test.assertEqual(watermark, 4);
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

//! A history of `size` entries, oldest first as the watch lists it: all but the last are a month
//! old, and the last is the walk from rebuildSetup, the one with no row. Rebuild.historyForTest
//! is set to it; returns the newest entry.
function longHistory(size as Number) as Array<Number> {
    var newest = rebuildSetup(40);
    var history = [] as Array<Array<Number>>;
    var old = Time.now().value() - 30 * 86400;
    for (var i = 0; i < size - 1; i++) {
        history.add([old + i * 60, 2400, 3000, Activity.SPORT_WALKING] as Array<Number>);
    }
    if (size > 0) {
        history.add(newest);
    }
    Rebuild.historyForTest = history;
    return newest;
}

//! Journal lines this process has added that contain `text`.
function pendingCount(text as String) as Number {
    var n = 0;
    for (var i = 0; i < Journal._pending.size(); i++) {
        if (Journal._pending[i].find(text) != null) {
            n++;
        }
    }
    return n;
}

(:test)
function rebuild_historyPastTheCapIsReported(logger as Logger) as Boolean {
    // One entry past the cap: the walk stops before the newest, and says so, once.
    longHistory(Rebuild.MAX_HISTORY_WALK + 1);
    var kept = Rebuild.readHistory(null, Rebuild.MAX_AGE_SEC, Rebuild.KEEP_NEWEST, 0);
    var seen = Health.values()[Health.H_HISTORY];
    var again = Rebuild.readHistory(null, Rebuild.MAX_AGE_SEC, Rebuild.KEEP_NEWEST, 0);
    var lines = pendingCount("HISTCAP,");
    var text = HealthText.items(Health.values(), Time.now().value(), 0, 0, 0)[4][1];
    rebuildTeardown();
    Test.assertEqual(kept.size(), 0);
    Test.assertEqual(again.size(), 0);
    Test.assertEqual(seen, Rebuild.MAX_HISTORY_WALK + 1);
    Test.assertEqual(lines, 1);
    Test.assertEqual(text, "history too long");
    return true;
}

(:test)
function rebuild_historyAtTheCapReachesTheNewest(logger as Logger) as Boolean {
    var newest = longHistory(Rebuild.MAX_HISTORY_WALK);
    var kept = Rebuild.readHistory(null, Rebuild.MAX_AGE_SEC, Rebuild.KEEP_NEWEST, 0);
    var seen = Health.values()[Health.H_HISTORY];
    var lines = pendingCount("HISTCAP,");
    var text = HealthText.items(Health.values(), Time.now().value(), 0, 0, 0)[4][1];
    rebuildTeardown();
    Test.assertEqual(kept.size(), 1);
    Test.assertEqual(kept[0][0], newest[0]);
    Test.assertEqual(seen, Rebuild.MAX_HISTORY_WALK);
    Test.assertEqual(lines, 0);
    Test.assertEqual(text, "None");
    return true;
}

(:test)
function rebuild_emptyHistoryIsNotAProblem(logger as Logger) as Boolean {
    longHistory(0);
    // A walk that was cut short before: an empty history clears it.
    Health.set(Health.H_HISTORY, Rebuild.MAX_HISTORY_WALK + 1);
    var kept = Rebuild.readHistory(null, Rebuild.MAX_AGE_SEC, Rebuild.KEEP_NEWEST, 0);
    var seen = Health.values()[Health.H_HISTORY];
    var lines = pendingCount("HISTCAP,");
    rebuildTeardown();
    Test.assertEqual(kept.size(), 0);
    Test.assertEqual(seen, 0);
    Test.assertEqual(lines, 0);
    return true;
}
