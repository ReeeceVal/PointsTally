import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// The API build's own code (api-watch-spike): no questions, the key's padding, which session
// it asks about, and reading the list's text. The web requests themselves are checked in the
// simulator and on the watch, not here. Everything shared is tested in the glance app's build.

//! A rebuilt walk that ended `endedAgo` seconds ago, 45 minutes long, scored `low`-`high`.
function apiRow(endedAgo as Number, low as Number, high as Number) as Array<Number> {
    var start = Time.now().value() - endedAgo - 2700;
    return [start, 2700, -1, Activity.SPORT_WALKING, 1290, 45, low, low, high, Store.HR_REBUILT,
            high > low ? Store.FLAG_TENTATIVE : 0, start] as Array<Number>;
}

function apiSetup(rows as Array<Array<Number>>) as Void {
    Storage.clearValues();
    Journal._pending = [] as Array<String>;
    Storage.setValue(Store.KEY_SESSIONS, rows as Array<Storage.ValueType>);
    Properties.setValue("maxHrOverrideOn", true);
    Properties.setValue("maxHrOverrideBpm", 190);
    Properties.setValue(ApiFetch.KEY_PROPERTY, "abc-123~~~~");
    ApiFetch.forgetKey();
}

function apiTeardown() as Void {
    Storage.clearValues();
    Properties.setValue("maxHrOverrideOn", false);
    Properties.setValue(ApiFetch.KEY_PROPERTY, "");
    ApiFetch.forgetKey();
}

(:test)
function api_asksNoQuestions(logger as Logger) as Boolean {
    // A 100-200 walk on its own day: the glance app asks about it (confirm_asksOnlyWhenTheDayChanges).
    var row = apiRow(3600, 100, 200);
    apiSetup([row] as Array<Array<Number>>);
    var checks = new Checks();
    var maxHr = checks.maxHr;
    var question = checks.question(row, false);
    var pending = checks.pending().size();
    apiTeardown();
    // With a max HR, only HR_QUESTIONS stands between this row and a question.
    Test.assertEqual(maxHr, 190);
    Test.assertMessage(question == null, "the API build asked a question");
    Test.assertEqual(pending, 0);
    return true;
}

function expectUnpad(value as String, expected as String?) as Void {
    var got = ApiFetch.unpad(value);
    Test.assertMessage(expected == null ? got == null : got != null && got.equals(expected),
        "unpad(" + value + ") gave " + got);
}

//! The start of the row next() picks, or -1 for none.
function nextStart(rows as Array<Array<Number>>, all as Array<Array<Number>>, now as Number) as Number {
    var row = ApiFetch.next(rows, all, now);
    return row != null ? row[Store.S_START] : -1;
}

(:test)
function api_keyLosesItsPadding(logger as Logger) as Boolean {
    expectUnpad("abc-123~~~~", "abc-123");
    expectUnpad("abc+._-9 \r\n", "abc+._-9");
    expectUnpad("~~~~", null);
    expectUnpad("", null);
    // A tilde inside the key stays: only the padding at the end goes.
    expectUnpad("a~b~", "a~b");
    return true;
}

(:test)
function api_noKeyNoWaiting(logger as Logger) as Boolean {
    apiSetup([apiRow(600, 100, 200)] as Array<Array<Number>>);
    var withKey = ApiFetch.waiting(Time.now().value());
    Properties.setValue(ApiFetch.KEY_PROPERTY, "~~~~");
    ApiFetch.forgetKey();
    var without = ApiFetch.waiting(Time.now().value());
    apiTeardown();
    Test.assertMessage(withKey, "a recent session with a key should wait");
    Test.assertMessage(!without, "no key, so nothing waits");
    return true;
}

(:test)
function api_asksAboutTheNewestRecentRow(logger as Logger) as Boolean {
    var now = Time.now().value();
    var old = apiRow(7 * 3600, 100, 200);     // past the 6 h window
    var earlier = apiRow(3 * 3600, 100, 100); // firm, but still asked about: every recent row is
    var newest = apiRow(600, 100, 200);
    var rows = [old, earlier, newest] as Array<Array<Number>>;
    var all = [] as Array<Array<Number>>;
    Test.assertEqual(nextStart(rows, all, now), newest[Store.S_START]);
    // Just asked: the newest waits RETRY_SEC, so the earlier one is next.
    all = ApiFetch.withEntry(all, newest[Store.S_START], now, ApiFetch.NO_ANSWER, true);
    Test.assertEqual(nextStart(rows, all, now), earlier[Store.S_START]);
    // Answered: never again, even after RETRY_SEC.
    all = ApiFetch.withEntry(all, earlier[Store.S_START], now, 131, false);
    Test.assertEqual(nextStart(rows, all, now + ApiFetch.RETRY_SEC), newest[Store.S_START]);
    all = ApiFetch.withEntry(all, newest[Store.S_START], now, ApiFetch.NO_HR, false);
    Test.assertEqual(nextStart(rows, all, now + ApiFetch.RETRY_SEC), -1);
    // The tries are counted, and an answer keeps the count.
    var entry = ApiFetch.seenIn(all, newest[Store.S_START]) as Array<Number>;
    Test.assertEqual(entry[ApiFetch.F_TRIES], 1);
    Test.assertEqual(entry[ApiFetch.F_AVG], ApiFetch.NO_HR);
    return true;
}

(:test)
function api_seenKeepsTheNewest(logger as Logger) as Boolean {
    var all = [] as Array<Array<Number>>;
    for (var i = 0; i < ApiFetch.KEEP + 3; i++) {
        all = ApiFetch.withEntry(all, 1000 + i, 0, ApiFetch.NO_ANSWER, true);
    }
    Test.assertEqual(all.size(), ApiFetch.KEEP);
    Test.assertEqual(all[0][ApiFetch.F_START], 1003);
    return true;
}

(:test)
function api_readsTheListAsText(logger as Logger) as Boolean {
    // The fields as the PC check found them (#107), in either order, with a decimal average.
    var request = new ApiRequest("k", apiRow(600, 100, 200), 0);
    var start = request.row[Store.S_START];
    var text = "[{\"activityId\":1,\"averageHR\":131.0,\"beginTimestamp\":" + start + "000,\"duration\":2700.0}]";
    var found = request.read(text, start);
    Test.assertEqual(found[0], 131);
    Test.assertEqual(found[2], start);
    text = "[{\"beginTimestamp\": " + (start + 600) + "000,\"averageHR\":99}]";
    found = request.read(text, start);
    Test.assertEqual(found[0], ApiFetch.NO_ANSWER);
    Test.assertEqual(found[2], start + 600);
    found = request.read("[{\"beginTimestamp\":" + start + "000}]", start);
    Test.assertEqual(found[0], ApiFetch.NO_HR);
    // A fraction rounds half up, as a JSON float does.
    Test.assertEqual(ApiFetch.numberAfter("{\"averageHR\":130.6}", "averageHR") as Long, 131l);
    Test.assertEqual(ApiFetch.numberAfter("{\"averageHR\":130.4}", "averageHR") as Long, 130l);
    Test.assertEqual(ApiFetch.numberAfter("{\"averageHR\": 130}", "averageHR") as Long, 130l);
    Test.assertMessage(ApiFetch.numberAfter("{\"averageHR\":null}", "averageHR") == null, "null is no number");
    return true;
}

(:test)
function api_readsTheListAsJson(logger as Logger) as Boolean {
    var request = new ApiRequest("k", apiRow(600, 100, 200), 0);
    var start = request.row[Store.S_START];
    var newer = {"beginTimestamp" => (start + 900).toLong() * 1000, "averageHR" => 101.0};
    var mine = {"beginTimestamp" => start.toLong() * 1000 + 1500, "averageHR" => 130.6};
    var found = request.read([newer, mine] as Array<Dictionary>, start);
    Test.assertEqual(found[0], 131);
    Test.assertEqual(found[1], 2);
    Test.assertEqual(found[2], start + 900);
    found = request.read([newer] as Array<Dictionary>, start);
    Test.assertEqual(found[0], ApiFetch.NO_ANSWER);
    found = request.read(null, start);
    Test.assertEqual(found[1], -1);
    return true;
}
