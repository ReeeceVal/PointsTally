import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;
import Toybox.Time.Gregorian;

// Scoring stored sessions again when the max HR changes (ROADMAP #036). The 1 Dec 2026 workout
// is the real one: 2,149 s at ~127.5 bpm, scored at max HR 158 by mistake, then 196.

//! confirmSetup with the max HR settings as a new install has them, then this override.
function rescoreSetup(maxHr as Number) as Number {
    var day = confirmSetup(0);
    switchesReset();
    Switches.set("maxHrOverride", maxHr);
    return day;
}

function rescoreTeardown() as Void {
    rebuildTeardown();
    switchesReset();
    Properties.setValue("birthMonth", 0);
    Properties.setValue("birthDay", 0);
    Storage.deleteValue(Store.KEY_MAX_HR);
}

function decemberRow(day as Number, low as Number, high as Number) as Array<Number> {
    return [day + 17 * 3600, 2149, 0, Activity.SPORT_TRAINING, 1275, 36, low, low, high, Store.HR_REBUILT,
            high > low ? Store.FLAG_TENTATIVE : 0, day + 18 * 3600] as Array<Number>;
}

(:test)
function rescore_oldMaxHrLeavesNothingStuck(logger as Logger) as Boolean {
    var day = rescoreSetup(196);
    var row = decemberRow(day, 200, 300);
    var start = row[Store.S_START];
    storeRows([row] as Array<Array<Number>>);
    var changed = Rescore.run();
    expectRow(start, 100, 100, Store.HR_REBUILT, "158 to 196");
    var pending = new Checks().pending().size();
    var journalled = journalHas(",200,300,100,100,196");
    var again = Rescore.run();

    // Back again: a range, with its question (125 is 80% of 158, rounded up).
    Switches.set("maxHrOverride", 158);
    Rescore.run();
    expectRow(start, 200, 300, Store.HR_REBUILT, "196 to 158");
    expectLine(start, 125, 300, "196 to 158");
    rescoreTeardown();
    Test.assertEqual(changed, 1);
    Test.assertEqual(pending, 0);
    Test.assertMessage(journalled, "no RESCORE line");
    Test.assertEqual(again, 0);
    return true;
}

(:test)
function rescore_firmRowAndWeekFollow(logger as Logger) as Boolean {
    // The 29 Nov run: 300 at 150, 200 at 196.
    var day = rescoreSetup(196);
    var row = walkRow(day, 9, 1478, 300, 300, Store.HR_REBUILT, 0);
    storeRows([row] as Array<Array<Number>>);
    Week.update();
    Rescore.run();
    expectRow(row[Store.S_START], 200, 200, Store.HR_REBUILT, "150 to 196");
    // Yesterday is in this week's summary, or on a Saturday in last week's record.
    var summary = Store.week() as Array<Number>;
    var weeks = Store.weeks();
    var total = summary[Store.W_PREV_LOW] + (weeks.size() > 0 ? weeks[0][Store.P_LOW] : 0);
    rescoreTeardown();
    Test.assertEqual(total, 200);
    return true;
}

(:test)
function rescore_keepsAnswersAndWhatClearRestores(logger as Logger) as Boolean {
    var day = rescoreSetup(190);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);
    Confirm.answer(start, true, 132, false);
    Switches.set("maxHrOverride", 158);
    Rescore.run();
    expectRow(start, 300, 300, Store.HR_CONFIRMED, "answered, at 158");
    var answer = Confirm.answerIn(Confirm.answers(), start) as Array<Number>;
    Test.assertMessage(answer[Store.A_FROM] == 132 && answer[Store.A_TO] == 133, "window " + answer);
    // 125-133 is all 80% or more of 158, so as rebuilt it's a firm 300, not the old 100-200.
    Confirm.clear(start);
    expectRow(start, 300, 300, Store.HR_REBUILT, "cleared, at 158");
    rescoreTeardown();
    return true;
}

(:test)
function rescore_unknownAnswerHasNoOldCeiling(logger as Logger) as Boolean {
    var day = rescoreSetup(150);
    var walk = walkRow(day, 9, -1, 0, 300, Store.HR_NONE, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);
    Confirm.answer(start, true, 105, false);  // 70% of 150
    Switches.set("maxHrOverride", 196);
    Rescore.run();
    // 105 is 54% of 196; with the window capped at 150 (77%) it could never reach 300.
    expectRow(start, 0, 300, Store.HR_NONE, "unknown, 150 to 196");
    rescoreTeardown();
    return true;
}

(:test)
function rescore_specialCasesAsRebuilt(logger as Logger) as Boolean {
    var day = rescoreSetup(196);
    // Few samples: the low end is the score without heart rate.
    var sparse = walkRow(day, 7, 1300, 0, 300, Store.HR_REBUILT, Store.FLAG_SPARSE);
    sparse[Store.S_SAMPLES] = 5;
    // No heart rate, abandoned: unchanged, whatever the max HR.
    var none = walkRow(day, 9, -1, 0, 300, Store.HR_NONE, Store.FLAG_ABANDONED);
    // A fast run keeps its 100 on speed where heart rate no longer pays.
    var run = [day + 12 * 3600, 2100, 4083, Activity.SPORT_RUNNING, 1000, 35, 200, 200, 200, Store.HR_REBUILT, 0,
               day] as Array<Number>;
    // Rebuilt before any max HR was known: its average counts now.
    var late = walkRow(day, 15, 1280, 0, 300, Store.HR_NONE, 0);
    storeRows([sparse, none, run, late] as Array<Array<Number>>);
    Rescore.run();
    // 126-134 of 196 is 65-69%: 100 at most.
    expectRow(sparse[Store.S_START], 0, 100, Store.HR_REBUILT, "sparse");
    var sparseFlags = rowAt(sparse[Store.S_START])[Store.S_FLAGS];
    expectRow(none[Store.S_START], 0, 300, Store.HR_NONE, "no heart rate");
    var noneFlags = rowAt(none[Store.S_START])[Store.S_FLAGS];
    expectRow(run[Store.S_START], 100, 100, Store.HR_REBUILT, "speed");
    expectRow(late[Store.S_START], 100, 100, Store.HR_REBUILT, "max HR known later");
    rescoreTeardown();
    Test.assert((sparseFlags & Store.FLAG_SPARSE) != 0);
    Test.assert((noneFlags & Store.FLAG_ABANDONED) != 0);
    return true;
}

(:test)
function rescore_closedWeekStays(logger as Logger) as Boolean {
    var day = rescoreSetup(196);
    var old = decemberRow(day - 14 * Week.DAY, 200, 300);
    var answered = walkRow(day - 14 * Week.DAY, 9, 1290, 200, 200, Store.HR_CONFIRMED, 0);
    storeRows([answered, old] as Array<Array<Number>>);
    Storage.setValue(Store.KEY_ANSWERS, [[answered[Store.S_START], 132, 133, 100, 100, 200, Store.FLAG_TENTATIVE,
        Store.HR_REBUILT, day]] as Array<Storage.ValueType>);
    var changed = Rescore.run();
    var mended = Confirm.reapply();
    expectRow(old[Store.S_START], 200, 300, Store.HR_REBUILT, "closed week");
    expectRow(answered[Store.S_START], 200, 200, Store.HR_CONFIRMED, "closed week, answered");
    rescoreTeardown();
    Test.assertEqual(changed, 0);
    Test.assertEqual(mended, 0);
    return true;
}

(:test)
function rescore_everyWayIn(logger as Logger) as Boolean {
    for (var way = 0; way < 3; way++) {
        var day = rescoreSetup(158);
        var row = decemberRow(day, 200, 300);
        storeRows([row] as Array<Array<Number>>);
        if (way == 0) {
            saveSetting("maxHrOverride", 196);  // the watch menu and the first-open questions
        } else {
            Switches.set("maxHrOverride", 196);  // the phone
            if (way == 1) {
                Lifecycle.settingsChanged();
            } else {
                Lifecycle.opened();
            }
        }
        expectRow(row[Store.S_START], 100, 100, Store.HR_REBUILT, "way " + way);
        rescoreTeardown();
    }
    return true;
}

(:test)
function rescore_usesTheAgeOnTheDay(logger as Logger) as Boolean {
    var day = rescoreSetup(0);
    // Born 30 years ago today: 29 yesterday.
    var today = Gregorian.info(Clock.now(), Time.FORMAT_SHORT);
    Switches.set("birthYear", (today.year as Number) - 30);
    Switches.set("birthMonth", today.month as Number);
    Switches.set("birthDay", today.day);
    var checks = new Checks();
    var yesterday = checks.maxHrFor(walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0));
    var now = MaxHr.current(checks.schema);
    rescoreTeardown();
    Test.assertEqual(now, 190);
    Test.assertEqual(yesterday, 191);
    return true;
}

(:test)
function settings_ignoredBirthDateSaysNotUsed(logger as Logger) as Boolean {
    switchesReset();
    var profile = [settingUnused("birthYear"), settingUnused("birthMonth"), settingUnused("birthDay")];
    Properties.setValue("birthMonth", 0);
    Switches.set("birthYear", 1990);
    var noMonth = !settingUnused("birthMonth") && settingUnused("birthDay");
    Properties.setValue("birthMonth", 6);
    var own = [settingUnused("birthYear"), settingUnused("birthMonth"), settingUnused("birthDay")];
    Switches.set("maxHrOverride", 190);
    var override = [settingUnused("birthYear"), settingUnused("birthMonth"), settingUnused("birthDay")];
    var label = settingSublabel("birthYear");
    var others = settingUnused("maxHrOverride") || settingUnused("weeklyGoal");
    switchesReset();
    Properties.setValue("birthMonth", 0);
    Test.assertMessage(noMonth, "a day without a month counts for nothing");
    Test.assertMessage(!profile[0] && profile[1] && profile[2], "Garmin profile year: " + profile);
    Test.assertMessage(!own[0] && !own[1] && !own[2], "own birth year: " + own);
    Test.assertMessage(override[0] && override[1] && override[2], "override on: " + override);
    Test.assertEqual(label, "Not used");
    Test.assert(!others);
    return true;
}
