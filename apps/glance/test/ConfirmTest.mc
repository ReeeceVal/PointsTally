import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// Settling tentative sessions with yes/no answers, and manual entries (ROADMAP #029). Max HR is
// 190 (rebuildSetup), so with the HR % rounded up (D-024) 113 bpm is the first at 60%, 132 the
// first at 70% and 151 the first at 80%. Sessions are put on yesterday, which can always still
// change (this week, or last week on a Saturday, well before it freezes), and steps come from
// Week.stepsForTest so the simulator's own counts can't move the day.

//! A clean app with no history, and `steps` on yesterday. Returns yesterday's start.
function confirmSetup(steps as Number) as Number {
    rebuildSetup(40);
    Rebuild.historyForTest = [] as Array<Array<Number>>;
    var yesterday = Time.today().value() - Week.DAY;
    Week.stepsForTest = [yesterday, steps] as Array<Number>;
    Storage.setValue(Store.KEY_STEPS, [yesterday, steps] as Array<Storage.ValueType>);
    return yesterday;
}

//! A rebuilt 45-minute walk at `hour` on `day`, as Rebuild.scoreRow would store it.
function walkRow(day as Number, hour as Number, avgX10 as Number, low as Number, high as Number,
                 source as Number, flags as Number) as Array<Number> {
    var start = day + hour * 3600;
    return [start, 2700, -1, Activity.SPORT_WALKING, avgX10, 45, low, low, high, source,
            high > low ? flags | Store.FLAG_TENTATIVE : flags, start] as Array<Number>;
}

function storeRows(rows as Array<Array<Number>>) as Void {
    Storage.setValue(Store.KEY_SESSIONS, rows as Array<Storage.ValueType>);
}

function rowAt(start as Number) as Array<Number> {
    var row = Store.sessionAt(Store.sessions(), start);
    Test.assertMessage(row != null, "no row at " + start);
    return row as Array<Number>;
}

function questionFor(start as Number) as Array<Number>? {
    var checks = new Checks();
    return checks.question(rowAt(start), false);
}

function expectLine(start as Number, bpm as Number, above as Number, label as String) as Void {
    var q = questionFor(start);
    Test.assertMessage(q != null, label + ": no question");
    var line = q as Array<Number>;
    Test.assertMessage(line[0] == bpm && line[2] == above,
        label + ": asked " + line[0] + " for " + line[2] + ", expected " + bpm + " for " + above);
}

function expectRow(start as Number, low as Number, high as Number, source as Number, label as String) as Void {
    var row = rowAt(start);
    Test.assertMessage(row[Store.S_LOW] == low && row[Store.S_HIGH] == high && row[Store.S_HR_SOURCE] == source,
        label + ": " + row[Store.S_LOW] + "-" + row[Store.S_HIGH] + " source " + row[Store.S_HR_SOURCE]
        + ", expected " + low + "-" + high + " source " + source);
    Test.assertMessage(((row[Store.S_FLAGS] & Store.FLAG_TENTATIVE) != 0) == (high > low),
        label + ": tentative flag is " + row[Store.S_FLAGS]);
}

//! Whether the stored journal has a line containing `text`.
function journalHas(text as String) as Boolean {
    for (var p = 0; p < Journal.PAGES; p++) {
        var entries = Journal.page(p);
        for (var i = 0; i < entries.size(); i++) {
            if (entries[i].find(text) != null) {
                return true;
            }
        }
    }
    return false;
}

(:test)
function confirm_linesComeFromProbingClassifier(logger as Logger) as Boolean {
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    var walk = new SessionSummary(0, 2700, 2700, 129, null, Activity.SPORT_WALKING);
    var lines = Confirm.hrLines(walk, 190, 125, 133, schema);
    Test.assertMessage(lines.size() == 1 && lines[0][0] == 132 && lines[0][1] == 100 && lines[0][2] == 200,
        "the band 125-133 holds one line, 132 for 200: " + lines);
    lines = Confirm.hrLines(walk, 190, 118, 126, schema);
    Test.assertMessage(lines.size() == 0, "118-126 is all 60-69%: " + lines);
    walk.avgHr = null;
    lines = Confirm.hrLines(walk, 190, 40, Confirm.CEILING_BPM, schema);
    Test.assertMessage(lines.size() == 3 && lines[0][0] == 113 && lines[1][0] == 132 && lines[2][0] == 151,
        "an unknown 45 minutes has a line at each tier: " + lines);
    // A run fast enough for 100 on speed: the 60% line pays nothing more, so it isn't a line.
    var run = new SessionSummary(0, 2100, 2100, 129, 4083.0, Activity.SPORT_RUNNING);
    lines = Confirm.hrLines(run, 190, 110, 133, schema);
    Test.assertMessage(lines.size() == 1 && lines[0][0] == 132, "the speed floor hides 113: " + lines);
    Test.assertMessage(run.avgHr == 129, "avgHr changed to " + run.avgHr);
    return true;
}

(:test)
function confirm_asksOnlyWhenTheDayChanges(logger as Logger) as Boolean {
    var day = confirmSetup(12000);  // 100 from steps
    // 0-100 on a day with 100 from steps can't change it (D-033's example).
    var low = walkRow(day, 9, 1150, 0, 100, Store.HR_REBUILT, 0);
    // 100-200 on the same day can.
    var mid = walkRow(day, 17, 1290, 100, 200, Store.HR_REBUILT, 0);
    storeRows([low, mid] as Array<Array<Number>>);
    var noQuestion = questionFor(low[Store.S_START]);
    expectLine(mid[Store.S_START], 132, 200, "100-200 on a 100 day");
    var pending = new Checks().pending().size();
    rebuildTeardown();
    Test.assertMessage(noQuestion == null, "0-100 on a 100 day was asked about");
    Test.assertEqual(pending, 1);
    return true;
}

(:test)
function confirm_oneYesSettlesBothSessionsOfADay(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var first = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var second = walkRow(day, 17, 1300, 100, 200, Store.HR_REBUILT, 0);
    storeRows([first, second] as Array<Array<Number>>);
    var before = new Checks().pending().size();
    var saved = Confirm.answer(first[Store.S_START], true, 132, false);
    var after = new Checks().pending().size();
    var secondQuestion = questionFor(second[Store.S_START]);
    rebuildTeardown();
    Test.assertEqual(before, 2);
    Test.assertMessage(saved, "the answer wasn't saved");
    Test.assertEqual(after, 0);
    Test.assertMessage(secondQuestion == null, "the second session can't beat 200 any more");
    return true;
}

(:test)
function confirm_yesNoAndClear(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);

    Confirm.answer(start, true, 132, false);
    expectRow(start, 200, 200, Store.HR_CONFIRMED, "yes, 132 or more");
    var answer = Confirm.answerIn(Confirm.answers(), start) as Array<Number>;
    Test.assertMessage(answer[Store.A_FROM] == 132 && answer[Store.A_TO] == 133, "window " + answer);
    Test.assertMessage(journalHas(",yes,132,132,133,1290,100,200,200,200,190"), "no CONFIRM yes line");

    Confirm.clear(start);
    var cleared = rowAt(start);
    var answers = Confirm.answers();
    for (var i = Store.S_LOW; i <= Store.S_FLAGS; i++) {
        Test.assertMessage(cleared[i] == walk[i], "clear left field " + i + " at " + cleared[i] + ", was " + walk[i]);
    }
    Test.assertEqual(answers.size(), 0);
    Test.assertMessage(journalHas(",clear,"), "no CONFIRM clear line");

    Confirm.answer(start, false, 132, false);
    expectRow(start, 100, 100, Store.HR_CONFIRMED, "no, under 132");
    answer = Confirm.answerIn(Confirm.answers(), start) as Array<Number>;
    Test.assertMessage(answer[Store.A_FROM] == 125 && answer[Store.A_TO] == 131, "window " + answer);
    rebuildTeardown();
    return true;
}

(:test)
function confirm_unknownTakesALineAtATime(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, -1, 0, 300, Store.HR_NONE, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);
    expectLine(start, 113, 100, "unknown, first question");
    Confirm.answer(start, true, 113, false);
    // Still open, and still unknown above 100, so it keeps its "+?".
    expectRow(start, 100, 300, Store.HR_NONE, "yes, 113 or more");
    expectLine(start, 132, 200, "unknown, second question");
    Confirm.answer(start, false, 132, false);
    expectRow(start, 100, 100, Store.HR_CONFIRMED, "then no, under 132");

    // A no to the lowest line settles it at once.
    Confirm.clear(start);
    Confirm.answer(start, false, 113, false);
    expectRow(start, 0, 0, Store.HR_CONFIRMED, "no, under 113");
    // Answer again starts from the rebuilt window, not the narrowed one.
    var again = new Checks().question(rowAt(start), true);
    rebuildTeardown();
    Test.assertMessage(again != null && (again as Array<Number>)[0] == 113, "answer again asks 113 first: " + again);
    return true;
}

(:test)
function confirm_sparseWindowReachesBelowTheBand(logger as Logger) as Boolean {
    // 45 minutes at ~122 with few samples: 0 (no HR) to 100. Its window starts at 40 bpm, so
    // the question is the 60% line even though the band (118-126) is all above it.
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1220, 0, 100, Store.HR_REBUILT, Store.FLAG_SPARSE);
    storeRows([walk] as Array<Array<Number>>);
    expectLine(walk[Store.S_START], 113, 100, "sparse");
    rebuildTeardown();
    return true;
}

(:test)
function confirm_closedWeeksAreNeverAsked(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    // 15 days ago is always in a week that has frozen.
    var old = walkRow(day - 14 * Week.DAY, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    storeRows([old] as Array<Array<Number>>);
    var checks = new Checks();
    var editable = checks.editable(old);
    var pending = checks.pending().size();
    var added = Manual.add(day - 14 * Week.DAY, 100, 0);
    var answered = Confirm.answer(old[Store.S_START], true, 132, false);
    var row = rowAt(old[Store.S_START]);
    var answers = Confirm.answers().size();
    rebuildTeardown();
    Test.assertMessage(!editable, "a frozen week's session is editable");
    Test.assertEqual(pending, 0);
    Test.assertMessage(!added, "a manual entry went into a frozen week");
    Test.assertMessage(!answered && answers == 0 && row[Store.S_LOW] == 100, "a frozen week's session took an answer");
    return true;
}

(:test)
function confirm_reapplyMendsAKilledAnswer(logger as Logger) as Boolean {
    for (var k = 0; k < 10; k++) {
        var day = confirmSetup(0);
        var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
        var start = walk[Store.S_START];
        storeRows([walk] as Array<Array<Number>>);
        Store.killAfter = k;
        try {
            Confirm.answer(start, true, 132, false);
        } catch (e instanceof KilledForTest) {
            Journal._pending = [] as Array<String>;  // the process died with them
        }
        Store.killAfter = -1;
        Confirm.reapply();
        var answered = Confirm.answerIn(Confirm.answers(), start) != null;
        var row = rowAt(start);
        rebuildTeardown();
        if (answered) {
            Test.assertMessage(row[Store.S_LOW] == 200 && row[Store.S_HR_SOURCE] == Store.HR_CONFIRMED,
                "kill after " + k + " writes: the answer is stored but the row says " + row[Store.S_LOW]);
        } else {
            Test.assertMessage(row[Store.S_LOW] == 100 && row[Store.S_HIGH] == 200,
                "kill after " + k + " writes: no answer, but the row changed");
        }
    }
    return true;
}

(:test)
function confirm_reapplyUndoesABackgroundOverwrite(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);
    Confirm.answer(start, true, 132, false);
    // A rebuild wake that read the rows before the answer writes them back as they were.
    storeRows([walk] as Array<Array<Number>>);
    var mended = Confirm.reapply();
    var again = Confirm.reapply();
    var healed = journalHas(",heal,");
    expectRow(start, 200, 200, Store.HR_CONFIRMED, "after reapply");
    rebuildTeardown();
    Test.assertEqual(mended, 1);
    Test.assertEqual(again, 0);
    Test.assertMessage(healed, "no CONFIRM heal line");
    return true;
}

(:test)
function confirm_killedClearStaysConsistent(logger as Logger) as Boolean {
    for (var k = 0; k < 8; k++) {
        var day = confirmSetup(0);
        var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
        var start = walk[Store.S_START];
        storeRows([walk] as Array<Array<Number>>);
        Confirm.answer(start, true, 132, false);
        Store.killAfter = k;
        try {
            Confirm.clear(start);
        } catch (e instanceof KilledForTest) {
            Journal._pending = [] as Array<String>;
        }
        Store.killAfter = -1;
        Confirm.reapply();
        var answered = Confirm.answerIn(Confirm.answers(), start) != null;
        var row = rowAt(start);
        rebuildTeardown();
        // Either the clear took, or the answer still stands and the row shows it.
        var expected = answered ? 200 : 100;
        Test.assertMessage(row[Store.S_LOW] == expected,
            "kill after " + k + " writes: answered " + answered + " but the row's low is " + row[Store.S_LOW]);
    }
    return true;
}

(:test)
function manual_addEditDelete(logger as Logger) as Boolean {
    var day = confirmSetup(6000);  // 50 from steps
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    var none = [] as Array<Array<Number>>;
    var added = Manual.add(day, 100, 0);
    var entries = Store.manual();
    var id = Manual.idOf(entries[0]);
    var model = Week.day(day, none, 6000, Store.manual(), schema);
    Test.assertMessage(added && entries.size() == 1, "not added");
    Test.assertEqual(model[Week.D_LOW], 100);
    Test.assertEqual(model[Week.D_CODE], Week.C_MANUAL);
    Test.assertMessage(journalHas(",add," + day + ",100,0"), "no MANUAL add line");

    Manual.edit(id, day, 200, 1);
    entries = Store.manual();
    Test.assertMessage(entries.size() == 1 && Manual.idOf(entries[0]) == id, "the edit lost the id");
    Test.assertEqual(entries[0][Store.M_POINTS], 200);
    Test.assertEqual(Manual.label(entries[0]), "Class");
    // Several on one day: only the best counts (D-034).
    Manual.add(day, 50, 2);
    model = Week.day(day, none, 6000, Store.manual(), schema);
    Test.assertEqual(model[Week.D_LOW], 200);

    Manual.remove(id);
    model = Week.day(day, none, 6000, Store.manual(), schema);
    Test.assertEqual(Store.manual().size(), 1);
    Test.assertEqual(model[Week.D_LOW], 50);
    Test.assertMessage(journalHas(",delete,"), "no MANUAL delete line");
    rebuildTeardown();
    return true;
}

(:test)
function manual_capsTheEntries(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var all = true;
    for (var i = 0; i < Manual.MAX_ENTRIES; i++) {
        all = all && Manual.add(day, 50, 3);
    }
    var extra = Manual.add(day, 50, 3);
    var count = Store.manual().size();
    rebuildTeardown();
    Test.assertMessage(all, "an entry under the cap was refused");
    Test.assertMessage(!extra, "an entry over the cap was taken");
    Test.assertEqual(count, Manual.MAX_ENTRIES);
    return true;
}

(:test)
function manual_weekSaysHowMuchIsManual(logger as Logger) as Boolean {
    confirmSetup(0);
    var today = Time.today().value();
    Week.stepsForTest = [today, 0] as Array<Number>;
    Manual.add(today, 300, 0);
    var data = new WeekData(0);
    rebuildTeardown();
    Test.assertEqual(data.manual, 300);
    return true;
}
