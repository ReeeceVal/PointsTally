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
    var maxHr = checks.maxHrFor(row);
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
function api_noKeyAsksNothing(logger as Logger) as Boolean {
    apiSetup([apiRow(7200, 100, 200)] as Array<Array<Number>>);
    Properties.setValue(ApiFetch.KEY_PROPERTY, "~~~~");
    ApiFetch.forgetKey();
    var request = ApiFetch.plan(Time.now().value());
    var asking = Store.get(Store.KEY_API_ASKING);
    apiTeardown();
    Test.assertMessage(request == null && asking == null, "it asked without a key");
    return true;
}

(:test)
function api_anUnfinishedAskCountsAsATry(logger as Logger) as Boolean {
    var row = apiRow(7200, 100, 200);
    apiSetup([row] as Array<Array<Number>>);
    Store.put(Store.KEY_API_ASKING, 1);
    var request = ApiFetch.plan(Time.now().value());
    var asking = Store.get(Store.KEY_API_ASKING);
    var entry = ApiFetch.seenIn(ApiFetch.seen(), row[Store.S_START]);
    apiTeardown();
    Test.assertMessage(request == null && asking == null, "it asked again at once");
    Test.assertMessage(entry != null && entry[ApiFetch.F_TRIES] == 1, "the try wasn't counted");
    return true;
}

//! The starts due() gives, newest first, joined with spaces, as seconds before `now`.
function dueAgo(rows as Array<Array<Number>>, all as Array<Array<Number>>, from as Number, now as Number) as String {
    var due = ApiFetch.due(rows, all, from, now, PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID));
    var text = "";
    for (var i = 0; i < due.size(); i++) {
        text += (i > 0 ? " " : "") + (now - due[i][Store.S_START]);
    }
    return text;
}

(:test)
function api_asksAboutUnansweredUnfrozenRows(logger as Logger) as Boolean {
    var now = Time.now().value();
    var frozen = apiRow(9 * 86400, 100, 200);
    var old = apiRow(3 * 86400, 100, 100);     // firm, but still asked about: every row is
    var recent = apiRow(7200, 100, 200);
    var fresh = apiRow(60, 100, 200);          // too soon after its end for Garmin to have it
    var rows = [frozen, old, recent, fresh] as Array<Array<Number>>;
    var all = [] as Array<Array<Number>>;
    var from = now - 5 * 86400;
    var both = (now - recent[Store.S_START]) + " " + (now - old[Store.S_START]);
    Test.assertEqual(dueAgo(rows, all, from, now), both);
    // Answered, with or without a heart rate: never again.
    all = ApiFetch.withEntry(all, old[Store.S_START], now - 86400, 131);
    all = ApiFetch.withEntry(all, recent[Store.S_START], now - 86400, ApiFetch.NO_HR);
    Test.assertEqual(dueAgo(rows, all, from, now), "");
    // Not listed: again after RETRY_SEC, and after QUICK_TRIES only every SLOW_SEC.
    all = [ApiFetch.seenIn(all, old[Store.S_START])] as Array<Array<Number>>;
    var one = (now - recent[Store.S_START]).toString();
    all = ApiFetch.withEntry(all, recent[Store.S_START], now - 60, ApiFetch.NO_ANSWER);
    Test.assertEqual(dueAgo(rows, all, from, now), "");
    all = ApiFetch.withEntry(all, recent[Store.S_START], now - ApiFetch.RETRY_SEC, ApiFetch.NO_ANSWER);
    Test.assertEqual(dueAgo(rows, all, from, now), one);
    all = ApiFetch.withEntry(all, recent[Store.S_START], now - ApiFetch.RETRY_SEC, ApiFetch.NO_ANSWER);
    Test.assertEqual(dueAgo(rows, all, from, now), "");
    all[all.size() - 1][ApiFetch.F_TRIED] = now - ApiFetch.SLOW_SEC;
    Test.assertEqual(dueAgo(rows, all, from, now), one);
    return true;
}

(:test)
function api_lastWeekCountsUntilItFreezes(logger as Logger) as Boolean {
    var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    var start = Week.weekStart(Time.today().value(), schema);
    var freeze = start + Week.FREEZE_SEC;
    Test.assertEqual(ApiFetch.unfrozenFrom(start + 4 * Week.DAY, freeze - 1, schema), start - 7 * Week.DAY);
    Test.assertEqual(ApiFetch.unfrozenFrom(start + 5 * Week.DAY, freeze, schema), start);
    return true;
}

(:test)
function api_seenKeepsTheNewest(logger as Logger) as Boolean {
    var all = [] as Array<Array<Number>>;
    // Asked about newest first: the oldest sessions still go first.
    for (var i = ApiFetch.KEEP + 2; i >= 0; i--) {
        all = ApiFetch.withEntry(all, 1000 + i, 0, ApiFetch.NO_ANSWER);
    }
    Test.assertEqual(all.size(), ApiFetch.KEEP);
    Test.assertMessage(ApiFetch.seenIn(all, 1002) == null, "an old session was kept");
    Test.assertMessage(ApiFetch.seenIn(all, 1003) != null, "a newer session was dropped");
    return true;
}

//! Looks for `due` in Garmin's `list` (starts, newest first; the average is the index + 100) from
//! `offset`, and returns the replies it took. The answers are in ApiFetch.seen().
function searchList(due as Array<Array<Number>>, list as Array<Number>, offset as Number) as Number {
    var request = new ApiRequest("k", due, offset, Time.now().value());
    var replies = 0;
    var more = true;
    while (more && replies < 20) {
        replies++;
        var at = request.offset;
        more = request.check(at < list.size()
            ? [list[at], 100 + at, 1] as Array<Number>
            : [-1, ApiFetch.NO_ANSWER, 0] as Array<Number>, 0);
    }
    return replies;
}

function answerFor(row as Array<Number>) as Number {
    var entry = ApiFetch.seenIn(ApiFetch.seen(), row[Store.S_START]);
    return entry != null ? entry[ApiFetch.F_AVG] : -99;
}

(:test)
function api_findsEachSessionInTheList(logger as Logger) as Boolean {
    var a = apiRow(1 * 86400, 100, 200);
    var b = apiRow(2 * 86400, 100, 200);
    var c = apiRow(3 * 86400, 100, 200);
    var due = [a, b, c] as Array<Array<Number>>;
    var sa = a[Store.S_START];
    var sb = b[Store.S_START];
    var sc = c[Store.S_START];
    var none = [] as Array<Array<Number>>;

    // One reply each when the list is as the watch has it.
    apiSetup(none);
    var replies = searchList(due, [sa, sb + 1, sc] as Array<Number>, 0);
    var got = answerFor(a) + " " + answerFor(b) + " " + answerFor(c);
    Test.assertEqual(got, "100 101 102");
    Test.assertEqual(replies, 3);

    // The newest hasn't synced: the other two are still found.
    apiSetup(none);
    searchList(due, [sb, sc] as Array<Number>, 0);
    got = answerFor(a) + " " + answerFor(b) + " " + answerFor(c);
    Test.assertEqual(got, "-1 100 101");

    // One from another device comes first, and the middle one was deleted.
    apiSetup(none);
    searchList(due, [sa + 9000, sa, sc] as Array<Number>, 0);
    got = answerFor(a) + " " + answerFor(b) + " " + answerFor(c);
    Test.assertEqual(got, "101 -1 102");

    // The guess is past it, even past the list's end: it walks back.
    apiSetup(none);
    searchList([b] as Array<Array<Number>>, [sa, sb] as Array<Number>, 4);
    Test.assertEqual(answerFor(b), 101);

    // Nothing listed at all.
    apiSetup(none);
    searchList(due, [] as Array<Number>, 0);
    got = answerFor(a) + " " + answerFor(b) + " " + answerFor(c);
    apiTeardown();
    Test.assertEqual(got, "-1 -1 -1");
    return true;
}

(:test)
function api_readsTheListAsText(logger as Logger) as Boolean {
    // The fields as the PC check found them (#107), in either order, with a decimal average.
    var row = apiRow(600, 100, 200);
    var request = new ApiRequest("k", [row] as Array<Array<Number>>, 0, 0);
    var start = row[Store.S_START];
    var found = request.read("[{\"activityId\":1,\"averageHR\":131.0,\"beginTimestamp\":" + start
        + "000,\"duration\":2700.0}]");
    Test.assertEqual(found[0], start);
    Test.assertEqual(found[1], 131);
    found = request.read("[{\"beginTimestamp\":" + start + "000}]");
    Test.assertEqual(found[1], ApiFetch.NO_HR);
    Test.assertEqual(request.read("[]")[2], 0);
    Test.assertEqual(request.read("{\"error\":1}")[2], -1);
    // A fraction rounds half up, as a JSON float does.
    Test.assertEqual(ApiFetch.numberAfter("{\"averageHR\":130.6}", "averageHR") as Long, 131l);
    Test.assertEqual(ApiFetch.numberAfter("{\"averageHR\":130.4}", "averageHR") as Long, 130l);
    Test.assertEqual(ApiFetch.numberAfter("{\"averageHR\": 130}", "averageHR") as Long, 130l);
    Test.assertMessage(ApiFetch.numberAfter("{\"averageHR\":null}", "averageHR") == null, "null is no number");
    return true;
}

(:test)
function api_readsTheListAsJson(logger as Logger) as Boolean {
    var row = apiRow(600, 100, 200);
    var request = new ApiRequest("k", [row] as Array<Array<Number>>, 0, 0);
    var start = row[Store.S_START];
    var mine = {"beginTimestamp" => start.toLong() * 1000 + 1500, "averageHR" => 130.6};
    var found = request.read([mine] as Array<Dictionary>);
    Test.assertEqual(found[0], start + 1);
    Test.assertEqual(found[1], 131);
    Test.assertEqual(found[2], 1);
    Test.assertEqual(request.read([] as Array<Dictionary>)[2], 0);
    Test.assertEqual(request.read(null)[2], -1);
    return true;
}
