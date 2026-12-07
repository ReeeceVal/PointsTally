import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// The Personal API option (api-heart-rate): which sessions it asks about, reading Garmin's reply
// as text, scoring a row with Garmin's average on every path that writes one, the questions and
// alerts while a session waits, and the key's state. The web requests themselves are checked on
// the watch (the simulator can't reach the host). Max HR is 190 and rows are walkRow's 45-minute
// walks (ConfirmTest): 113 bpm earns 100, 132 earns 200, 151 earns 300.

//! A rebuilt walk that ended `endedAgo` seconds ago, 45 minutes long, scored `low`-`high`.
function apiRow(endedAgo as Number, low as Number, high as Number) as Array<Number> {
    var start = Time.now().value() - endedAgo - 2700;
    return [start, 2700, -1, Activity.SPORT_WALKING, 1290, 45, low, low, high, Store.HR_REBUILT,
            high > low ? Store.FLAG_TENTATIVE : 0, start] as Array<Number>;
}

//! A clean app with max HR 190, a key, and `rows`.
function apiSetup(rows as Array<Array<Number>>) as Void {
    rebuildSetup(30);
    Rebuild.historyForTest = [] as Array<Array<Number>>;
    storeRows(rows);
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123~~~~");
}

function apiTeardown() as Void {
    Properties.setValue(ApiState.KEY_PROPERTY, "");
    rebuildTeardown();
}

//! Garmin's answer for `start`, as a reply would store it.
function apiAnswer(start as Number, avg as Number) as Void {
    ApiFetch.putSeen(ApiFetch.withEntry(ApiFetch.seen(), start, Time.now().value(), avg, true));
}

function expectUnpad(value as String, expected as String?) as Void {
    var got = ApiState.unpad(value);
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

//! A server error is Garmin failing, not an answer, so it never counts as a try (7 Dec, a 504
//! from the token request on the watch).
(:test)
function api_serverErrorIsNotATry(logger as Logger) as Boolean {
    Test.assert(ApiFetch.replied(200));
    Test.assert(ApiFetch.replied(404));
    Test.assert(ApiFetch.replied(401));
    Test.assert(ApiFetch.replied(-402));
    Test.assert(!ApiFetch.replied(500));
    Test.assert(!ApiFetch.replied(504));
    Test.assert(!ApiFetch.replied(-104));
    return true;
}

(:test)
function api_noKeyAsksNothing(logger as Logger) as Boolean {
    apiSetup([apiRow(7200, 100, 200)] as Array<Array<Number>>);
    Properties.setValue(ApiState.KEY_PROPERTY, "~~~~");
    var request = ApiFetch.plan(Time.now().value());
    var asking = Store.get(Store.KEY_API_ASKING);
    var working = ApiState.working();
    apiTeardown();
    Test.assertMessage(request == null && asking == null, "it asked without a key");
    Test.assertMessage(!working, "no key, yet working");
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
    all = ApiFetch.withEntry(all, old[Store.S_START], now - 86400, 131, true);
    all = ApiFetch.withEntry(all, recent[Store.S_START], now - 86400, ApiFetch.NO_HR, true);
    Test.assertEqual(dueAgo(rows, all, from, now), "");
    // Not listed: again after RETRY_SEC, and after QUICK_TRIES only every SLOW_SEC.
    all = [ApiFetch.seenIn(all, old[Store.S_START])] as Array<Array<Number>>;
    var one = (now - recent[Store.S_START]).toString();
    all = ApiFetch.withEntry(all, recent[Store.S_START], now - 60, ApiFetch.NO_ANSWER, true);
    Test.assertEqual(dueAgo(rows, all, from, now), "");
    all = ApiFetch.withEntry(all, recent[Store.S_START], now - ApiFetch.RETRY_SEC, ApiFetch.NO_ANSWER, true);
    Test.assertEqual(dueAgo(rows, all, from, now), one);
    all = ApiFetch.withEntry(all, recent[Store.S_START], now - ApiFetch.RETRY_SEC, ApiFetch.NO_ANSWER, true);
    Test.assertEqual(dueAgo(rows, all, from, now), "");
    all[all.size() - 1][ApiFetch.F_TRIED] = now - ApiFetch.SLOW_SEC;
    Test.assertEqual(dueAgo(rows, all, from, now), one);
    return true;
}

//! In a workout's first hour it's asked about again after 10 minutes, and those tries don't
//! count, so the quick tries are left for after it (decided 7 Dec).
(:test)
function api_firstHourAsksSoonerAndFree(logger as Logger) as Boolean {
    var now = Time.now().value();
    var row = apiRow(20 * 60, 100, 200);
    var rows = [row] as Array<Array<Number>>;
    var from = now - 5 * 86400;
    var start = row[Store.S_START];
    var all = ApiFetch.withEntry([] as Array<Array<Number>>, start, now - 5 * 60, ApiFetch.NO_ANSWER,
        !ApiState.fast(row, now - 5 * 60));
    Test.assertMessage(all[0][ApiFetch.F_TRIES] == 0, "a first-hour try was counted");
    Test.assertEqual(dueAgo(rows, all, from, now), "");
    all[0][ApiFetch.F_TRIED] = now - ApiFetch.FAST_RETRY_SEC;
    Test.assertEqual(dueAgo(rows, all, from, now), (now - start).toString());
    // After the first hour: RETRY_SEC again, and tries count.
    var later = now + ApiState.FAST_SEC;
    all[0][ApiFetch.F_TRIED] = later - ApiFetch.FAST_RETRY_SEC;
    Test.assertEqual(dueAgo(rows, all, from, later), "");
    all = ApiFetch.withEntry(all, start, later, ApiFetch.NO_ANSWER, !ApiState.fast(row, later));
    Test.assertEqual(all[0][ApiFetch.F_TRIES], 1);
    return true;
}

//! The background wakes every 5 minutes only while a workout in its first hour waits for
//! Garmin, with a working key.
(:test)
function api_wakesFastOnlyWhileWaiting(logger as Logger) as Boolean {
    var now = Time.now().value();
    var row = apiRow(20 * 60, 100, 200);
    apiSetup([row] as Array<Array<Number>>);
    var rows = [row] as Array<Array<Number>>;
    var waiting = ApiState.fastPending(rows, now);
    var later = ApiState.fastPending(rows, now + ApiState.FAST_SEC);
    apiAnswer(row[Store.S_START], 131);
    var answered = ApiState.fastPending(rows, now);
    Store.remove(Store.KEY_API_SEEN);
    Properties.setValue(ApiState.KEY_PROPERTY, "");
    var noKey = ApiState.fastPending(rows, now);
    apiTeardown();
    Test.assertMessage(waiting, "a waiting workout didn't wake it fast");
    Test.assertMessage(!later && !answered && !noKey, "it woke fast with nothing to ask");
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
        all = ApiFetch.withEntry(all, 1000 + i, 0, ApiFetch.NO_ANSWER, true);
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
function api_readsTextOnly(logger as Logger) as Boolean {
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
    // Anything but text is unreadable: replies are never parsed into Dictionaries.
    Test.assertEqual(request.read({"beginTimestamp" => 1} as Dictionary)[2], -1);
    Test.assertEqual(request.read(null)[2], -1);
    // A fraction rounds half up, as a JSON float does.
    Test.assertEqual(ApiFetch.numberAfter("{\"averageHR\":130.6}", "averageHR") as Long, 131l);
    Test.assertEqual(ApiFetch.numberAfter("{\"averageHR\":130.4}", "averageHR") as Long, 130l);
    Test.assertEqual(ApiFetch.numberAfter("{\"averageHR\": 130}", "averageHR") as Long, 130l);
    Test.assertMessage(ApiFetch.numberAfter("{\"averageHR\":null}", "averageHR") == null, "null is no number");
    return true;
}

(:test)
function api_averageScoresTheRow(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    storeRows([walk] as Array<Array<Number>>);
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    var start = walk[Store.S_START];
    apiAnswer(start, 140);
    ApiFetch.settle([[start, 140]] as Array<Array<Number>>, Time.now().value());
    expectRow(start, 200, 200, Store.HR_API, "Garmin's 140");
    Journal.flush();
    var line = journalHas("APIHR,") && journalHas("," + start + ",140,100,200,200,200,190");
    apiTeardown();
    Test.assertMessage(line, "no APIHR line");
    return true;
}

(:test)
function api_beatsHandAnswer(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);
    // Answered "no, under 132" by hand: 100. Garmin then says 133: 200.
    Confirm.answer(start, false, 132, false);
    expectRow(start, 100, 100, Store.HR_CONFIRMED, "answered no");
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    apiAnswer(start, 133);
    var mended = Confirm.reapply();
    expectRow(start, 200, 200, Store.HR_API, "Garmin's 133 over the answer");
    // No answering over it, and no "Answer again" (decided 5 Dec).
    var answered = Confirm.answer(start, true, 132, false);
    var cleared = Confirm.clear(start);
    expectRow(start, 200, 200, Store.HR_API, "after trying to answer");
    apiTeardown();
    Test.assertEqual(mended, 1);
    Test.assertMessage(!answered && !cleared, "a Garmin row took a hand answer or a clear");
    return true;
}

(:test)
function api_reappliedOnOpen(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    // Garmin answered, but the row was written back without it (a kill, a stale write).
    apiAnswer(start, 115);
    var mended = Confirm.reapply();
    expectRow(start, 100, 100, Store.HR_API, "healed to Garmin's 115");
    var again = Confirm.reapply();
    apiTeardown();
    Test.assertEqual(mended, 1);
    Test.assertEqual(again, 0);
    return true;
}

(:test)
function api_survivesRescore(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    apiAnswer(start, 133);
    Confirm.reapply();
    // A lower max HR (160): Garmin's 133 is 84%, which earns 300 there; the rebuilt band would not.
    Properties.setValue("maxHrOverride", 160);
    Rescore.run();
    var row = rowAt(start);
    apiTeardown();
    Test.assertMessage(row[Store.S_HR_SOURCE] == Store.HR_API && row[Store.S_LOW] == row[Store.S_HIGH],
        "rescore dropped Garmin's average: " + row);
    return true;
}

(:test)
function api_survivesRebuild(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var start = walk[Store.S_START];
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    apiAnswer(start, 152);
    Rebuild.writeRow(walk);
    expectRow(start, 300, 300, Store.HR_API, "written with Garmin's 152");
    apiTeardown();
    return true;
}

(:test)
function api_questionsHiddenWhileWaiting(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);
    var without = questionFor(start);
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    var waiting = questionFor(start);
    // Garmin listed it without a heart rate: the questions are back.
    apiAnswer(start, ApiFetch.NO_HR);
    var noHr = questionFor(start);
    apiTeardown();
    Test.assertMessage(without != null, "no question without a key");
    Test.assertMessage(waiting == null, "a question while it waits for Garmin");
    Test.assertMessage(noHr != null, "no question once Garmin had no heart rate");
    return true;
}

(:test)
function api_questionsBackWhenNotListed(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    for (var i = 0; i < ApiState.QUICK_TRIES - 1; i++) {
        apiAnswer(start, ApiFetch.NO_ANSWER);
    }
    var stillWaiting = questionFor(start);
    apiAnswer(start, ApiFetch.NO_ANSWER);
    var back = questionFor(start);
    apiTeardown();
    Test.assertMessage(stillWaiting == null, "back before QUICK_TRIES replies");
    Test.assertMessage(back != null, "not back after QUICK_TRIES replies");
    return true;
}

(:test)
function api_questionsBackAfter48h(logger as Logger) as Boolean {
    var now = Time.now().value();
    var row = apiRow(ApiState.WAIT_SEC, 100, 200);
    var young = apiRow(ApiState.WAIT_SEC - 60, 100, 200);
    var none = [] as Array<Array<Number>>;
    Test.assertMessage(!ApiState.waits(row, none, true, now), "still waiting after 48 h");
    Test.assertMessage(ApiState.waits(young, none, true, now), "not waiting before 48 h");
    Test.assertMessage(!ApiState.waits(young, none, false, now), "waiting with no working key");
    return true;
}

(:test)
function api_questionsBackWhenExpired(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var walk = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var start = walk[Store.S_START];
    storeRows([walk] as Array<Array<Number>>);
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    ApiFetch.keyRefused("abc-123", true, Time.now().value());
    var back = questionFor(start);
    var expired = ApiState.expired();
    var glance = Store.get(Store.KEY_API_GLANCE) as Array<Number>?;
    apiTeardown();
    Test.assertMessage(expired, "the refusal wasn't kept");
    Test.assertMessage(back != null, "no question with a refused key");
    Test.assertMessage(glance != null && glance[1] == 1, "the glance doesn't say expired: " + glance);
    return true;
}

(:test)
function api_newKeyStartsClean(logger as Logger) as Boolean {
    apiSetup([] as Array<Array<Number>>);
    Store.put(Store.KEY_API_TOKEN, ["t", Time.now().value() + 3600] as Array<Storage.ValueType>);
    ApiFetch.keyRefused("abc-123", true, Time.now().value());
    Properties.setValue(ApiState.KEY_PROPERTY, "new-key");
    var working = ApiState.working();
    var token = Store.get(Store.KEY_API_TOKEN);
    var state = ApiState.state();
    apiTeardown();
    Test.assertMessage(working, "a new key is still refused");
    Test.assertMessage(token == null, "the old key's token was kept");
    Test.assertEqual(state[ApiState.K_KEY], ApiState.fingerprint("new-key"));
    Test.assertMessage(ApiState.fingerprint("new-key") != ApiState.fingerprint("abc-123"), "same fingerprint");
    return true;
}

(:test)
function api_glanceCountsWaiting(logger as Logger) as Boolean {
    var day = confirmSetup(0);
    var tentative = walkRow(day, 9, 1290, 100, 200, Store.HR_REBUILT, 0);
    var firm = walkRow(day, 17, 1500, 200, 200, Store.HR_REBUILT, 0);
    storeRows([tentative, firm] as Array<Array<Number>>);
    Week.update();
    var withoutKey = Store.get(Store.KEY_API_GLANCE);
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    Week.update();
    var waiting = Store.get(Store.KEY_API_GLANCE) as Array<Number>?;
    apiTeardown();
    Test.assertMessage(withoutKey == null, "the glance shows API state without a key");
    // Only the session whose points could change counts.
    Test.assertMessage(waiting != null && waiting[0] == 1 && waiting[1] == 0, "waiting " + waiting);
    return true;
}

(:test)
function api_pendingAlertShowsTheRange(logger as Logger) as Boolean {
    var today = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    storeRows([walkRow(today, 1, 1290, 100, 200, Store.HR_REBUILT, 0)] as Array<Array<Number>>);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent,
        ["+100 or +200?\nPoints pending\nphone sync", StepAlert.ICON_NUDGE] as Array<String or Number>);
    Properties.setValue(ApiState.KEY_PROPERTY, "");
    alertsTeardown();
    return ok;
}

(:test)
function api_expiredKeyAlertsOnce(logger as Logger) as Boolean {
    var today = alertsSetup(0, 0);
    var sent = StepAlert.sentForTest as Array<String or Number>;
    Properties.setValue(ApiState.KEY_PROPERTY, "abc-123");
    ApiFetch.keyRefused("abc-123", true, Time.now().value());
    Alerts.check(false);
    Alerts.check(false);
    var ok = stepAlertExpect(logger, sent,
        ["API key expired\nPaste a new one in\nphone settings", StepAlert.ICON_NUDGE] as Array<String or Number>);
    Properties.setValue(ApiState.KEY_PROPERTY, "");
    alertsTeardown();
    return ok;
}
