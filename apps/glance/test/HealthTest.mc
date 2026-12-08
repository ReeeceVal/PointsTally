import Toybox.Activity;
import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// The health screen and its counters (ROADMAP #032 part B): killed wakes, activities waiting to
// be rebuilt, old counter arrays, and the screen's words. journalHas is in ConfirmTest.mc.

//! What the app's start registers. The crash this guards against (29 Oct) was a process that
//! couldn't load the code at all, which only the type checker sees: TallyApp.onStart keeps it on.
(:test)
function health_startRegistersTheWakes(logger as Logger) as Boolean {
    rebuildSetup(40);
    Background.deleteTemporalEvent();
    Registration.register();
    var registered = Background.getTemporalEventRegisteredTime();
    var problem = journalHas("|REGISTER_FAIL,");
    rebuildTeardown();
    Test.assertMessage(registered instanceof Time.Duration
        && registered.value() == Registration.TEMPORAL_MINUTES * 60, "temporal wake: " + registered);
    Test.assertMessage(!problem, "registering failed");
    return true;
}

(:test)
function health_killedWakeIsCounted(logger as Logger) as Boolean {
    var entry = rebuildSetup(40);
    var start = entry[0];
    // A wake ten minutes ago that never cleared its mark.
    Storage.setValue("waking", Time.now().value() - 600);
    Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, new FakeSource(start, start + 2400, 129));
    var killed = Health.values()[Health.H_KILLED];
    var mark = Storage.getValue("waking");
    var line = journalHas("|KILLED,");
    rebuildTeardown();
    Test.assertEqual(killed, 1);
    Test.assertMessage(mark == null, "a finished wake should clear its mark");
    Test.assertMessage(line, "a KILLED line should be journalled");
    return true;
}

(:test)
function health_killLeavesTheMark(logger as Logger) as Boolean {
    var entry = rebuildSetup(40);
    var start = entry[0];
    var source = new FakeSource(start, start + 2400, 129);
    source.dieOn = [0] as Array<Number>;
    var threw = false;
    try {
        Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source);
    } catch (e instanceof KilledForTest) {
        threw = true;
    }
    var mark = Storage.getValue("waking");
    // The next process: a wake straight after doesn't count it (it could still be running)...
    Health._values = null;
    Journal._pending = [] as Array<String>;
    Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source);
    var soon = Health.values()[Health.H_KILLED];
    // ...but a mark left long ago does.
    Storage.setValue("waking", Time.now().value() - 3600);
    Health._values = null;
    Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source);
    var later = Health.values()[Health.H_KILLED];
    rebuildTeardown();
    Test.assertMessage(threw, "the first wake should have been killed");
    Test.assertMessage(mark != null, "a killed wake should leave its mark");
    Test.assertEqual(soon, 0);
    Test.assertEqual(later, 1);
    return true;
}

(:test)
function health_waitingCountsUnrebuiltActivities(logger as Logger) as Boolean {
    var entry = rebuildSetup(40);
    var newest = entry[0];
    var history = [entry] as Array<Array<Number>>;
    for (var i = 1; i <= 2; i++) {
        history.add([newest - i * 3600, 2400, 3000, Activity.SPORT_WALKING] as Array<Number>);
    }
    Rebuild.historyForTest = history;
    var source = new FakeSource(newest - 2 * 3600, newest + 2400, 129);
    // One wake rebuilds the newest and starts on the next: two still waiting.
    Rebuild.wakeWith(Rebuild.TRIGGER_TEMPORAL, source);
    var afterOne = Health.values()[Health.H_WAITING];
    wakeUntilDone(source, 10);
    var afterAll = Health.values()[Health.H_WAITING];
    rebuildTeardown();
    Test.assertEqual(afterOne, 2);
    Test.assertEqual(afterAll, 0);
    return true;
}

(:test)
function health_oldCountersStillLoad(logger as Logger) as Boolean {
    rebuildSetup(40);
    // Ten counters, as written before part B.
    Storage.setValue("health", [1, 0, 3, 4, 5, 6, 7, 8, 9, 10] as Array<Storage.ValueType>);
    Health._values = null;
    var values = Health.values();
    rebuildTeardown();
    Test.assertEqual(values.size(), Health.H_SIZE);
    Test.assertEqual(values[Health.H_WAKES], 3);
    Test.assertEqual(values[Health.H_KILLED], 0);
    Test.assertEqual(values[Health.H_APP_PEAK], 0);
    return true;
}

(:test)
function health_textReadsPlainly(logger as Logger) as Boolean {
    var now = 1800000000;
    var values = [] as Array<Number>;
    for (var i = 0; i < Health.H_SIZE; i++) {
        values.add(0);
    }
    var fresh = HealthText.items(values, now, 0, 0, 0);
    Test.assertEqual(fresh[0][1], "Never");
    Test.assertEqual(fresh[1][1], "None");
    Test.assertEqual(fresh[2][1], "0 this week, 0 given up");
    Test.assertEqual(fresh[3][1], "None");
    Test.assertEqual(fresh[4][1], "None");
    Test.assertEqual(fresh[5][1], "Not measured yet");

    values[Health.H_LAST_WAKE] = now - 720;
    values[Health.H_TRIGGER] = Rebuild.TRIGGER_COMPLETED;
    values[Health.H_WAITING] = 1;
    values[Health.H_ABANDONS] = 2;
    values[Health.H_KILLED] = 2;
    values[Health.H_STORE_FAILS] = 1;
    values[Health.H_APP_PEAK] = 40960;
    values[Health.H_GLANCE_PEAK] = 32768;
    var items = HealthText.items(values, now, 1, 3, 131072);
    Test.assertEqual(items[0][1], "12 min ago (activity)");
    Test.assertEqual(items[1][1], "1 activity");
    Test.assertEqual(items[2][1], "1 this week, 2 given up");
    Test.assertEqual(items[3][1], "3 sessions");
    Test.assertEqual(items[4][1], "2 killed wakes and 1 save failure");
    Test.assertEqual(items[5][1], "31% of 128 KB");
    Test.assertEqual(items[6][1], "50% of 64 KB");
    Test.assertEqual(items[7][1], "Not measured yet");
    Test.assertEqual(items[8][0], "Version");
    Test.assertEqual(items[8][1], Build.shown());

    values[Health.H_KILLED] = 0;
    Test.assertEqual(HealthText.items(values, now, 0, 0, 0)[4][1], "1 save failure");
    Test.assertEqual(HealthText.ago(30), "Just now");
    Test.assertEqual(HealthText.ago(5 * 3600), "5 h ago");
    Test.assertEqual(HealthText.ago(3 * 86400), "3 days ago");
    return true;
}

//! The version is the HEALTH line's last column (#046), after every counter, with the build
//! (dev-channel).
(:test)
function health_lineEndsWithTheVersion(logger as Logger) as Boolean {
    Health._values = null;
    var line = Health.line();
    var commas = 0;
    var chars = line.toCharArray();
    for (var i = 0; i < chars.size(); i++) {
        if (chars[i] == ',') {
            commas++;
        }
    }
    var suffix = "," + Build.logged();
    var at = line.length() - suffix.length();
    Test.assertMessage(at > 0 && suffix.equals(line.substring(at, line.length())), "the line should end with the version");
    // HEALTH, the time, H_SIZE counters, then the version.
    Test.assertEqual(commas, Health.H_SIZE + 2);
    return true;
}

(:test)
function health_unknownThisWeekCountsOnlyThisWeeksPlusQuestion(logger as Logger) as Boolean {
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    var weekStart = 1800000000;
    // [start, duration, distance, sport, avg x10, samples, low, est, high, source, flags, at]
    var rows = [
        [weekStart + 3600, 2400, -1, -1, -1, 0, 0, 0, 200, Store.HR_NONE, 0, 0],       // counts
        [weekStart - 86400, 2400, -1, -1, -1, 0, 0, 0, 200, Store.HR_NONE, 0, 0],      // last week
        [weekStart + 7200, 0, -1, -1, -1, 0, 0, 0, 0, Store.HR_NONE, 0, 0],            // nothing to gain
        [weekStart + 9000, 2400, -1, -1, 1290, 40, 100, 100, 200, Store.HR_REBUILT, 1, 0]  // tentative, known
    ] as Array<Array<Number>>;
    Test.assertEqual(HealthText.unknownThisWeek(rows, weekStart, schema), 1);
    return true;
}

//! A repo build is dev (dev-channel): its log and Version row carry the commit, and its alerts
//! the dev name. The store's builds are made by Build-Store.cmd, never by a test run.
(:test)
function build_repoBuildIsMarkedDev(logger as Logger) as Boolean {
    Test.assertEqual(Build.CHANNEL, "dev");
    Test.assertEqual(Build.logged(), Version.VERSION + "+dev." + Build.COMMIT);
    // The Version row: the commit, with a dirty build's "-dirty" shortened to "*".
    var shown = Version.VERSION + " dev " + (Build.COMMIT.substring(0, 7) as String);
    Test.assertEqual(Build.shown().substring(0, shown.length()) as String, shown);
    Test.assertMessage(Build.shown().length() <= shown.length() + 1, "the Version row should stay short");
    Test.assertEqual(AppTraits.notifyTitle(), "Tally Dev");
    return true;
}
