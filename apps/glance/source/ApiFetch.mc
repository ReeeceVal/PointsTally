import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.PersistedContent;
import Toybox.System;

//! Each session's exact average heart rate from the Personal API, through the phone
//! (api-heart-rate, after the api-watch-spike). Only with the user's own key, from the phone
//! settings; without one it asks nothing and the wake ends at once.
//!
//! It asks on the wakes the app has anyway (hourly, and after a workout) and once when the app
//! opens, only when the phone is connected; never on a timer of its own. Garmin's list is newest
//! first and is read one activity a request, from where the session should be by the watch's own
//! rows, **always as text**: the spike ran out of memory on a run's 4 KB reply parsed into a
//! Dictionary. A match is stored in KEY_API_SEEN and the row is scored with it at once
//! (ApiState.scored), so the glance moves without the app being opened.
//!
//!   API,<start>,text,<code>,<avg|-|none>,<low>,<high>,<items>,<mem before>,<mem after>,<min since end>,<offset>,<reply>
//!   APIHR,<now>,<start>,<avg>,<old_low>,<old_high>,<low>,<high>,<max_hr>
//!
//! Everything here is journalled, never thrown, and the key is never journalled, printed or
//! shown: only its length. The widget leaves this out (:glance_only): no key, no permission.
(:background, :glance_only)
module ApiFetch {

    const BASE = "https://personal.connectapi.garmin.com";
    const TOKEN_PATH = "/personalapitoken-service/personal-api/personal-api-key/token";
    const SEARCH_PATH = "/activitylist-service/activities/search/activities";
    //! A session Garmin doesn't list is asked about again after RETRY_SEC (just under the hourly
    //! wake), and after QUICK_TRIES only every SLOW_SEC, so a deleted activity costs little. A
    //! refused key is tried again after SLOW_SEC too, in case Garmin's refusal passes.
    const RETRY_SEC = 50 * 60;
    //! In a workout's first hour (ApiState.FAST_SEC) it's asked about again sooner, as the
    //! background wakes every 5 minutes then.
    const FAST_RETRY_SEC = 10 * 60;
    const QUICK_TRIES = ApiState.QUICK_TRIES;
    const SLOW_SEC = 12 * 3600;
    //! Garmin never had a workout yet when it was asked about within minutes of its end.
    const MIN_AGE_SEC = 5 * 60;
    //! Replies read per wake, and how long a wake may have run when it asks again: a background
    //! process gets 30 s.
    const MAX_REPLIES = 6;
    const MAX_MS = 15000;
    //! The token lasts 24 h (measured by the PC check, #107); it's renewed an hour early.
    const TOKEN_LIFE_SEC = 23 * 3600;
    //! As tools/check_sessions.py matches a FIT file to a session.
    const MATCH_SEC = 2;
    //! The newest sessions asked about and remembered: more than two weeks hold.
    const KEEP = 30;

    //! One entry in Store.KEY_API_SEEN (ApiState reads the same layout).
    enum {
        F_START,
        F_TRIED,      // when a reply last came for it
        F_AVG,        // Garmin's average HR (bpm), NO_ANSWER, or NO_HR when it lists none
        F_TRIES,      // replies without an answer
        F_SIZE
    }
    const NO_ANSWER = ApiState.NO_ANSWER;
    const NO_HR = -2;

    //! The request under way, which keeps its callbacks alive until it ends.
    var request as ApiRequest? = null;
    //! Set while the app's own fetch runs (startForeground): it ends by calling `_done`, never
    //! Background.exit.
    var _foreground as Boolean = false;
    var _done as Method? = null;

    function seen() as Array<Array<Number>> {
        return ApiState.seen();
    }

    function seenIn(all as Array<Array<Number>>, start as Number) as Array<Number>? {
        return ApiState.seenIn(all, start);
    }

    //! The first local midnight whose sessions can still change: this week's, or last week's
    //! until it freezes (Week.FREEZE_SEC), as Confirm.editableDays has it.
    function unfrozenFrom(today as Number, now as Number, schema as Schema) as Number {
        var start = Week.weekStart(today, schema);
        return now < start + Week.FREEZE_SEC ? start - 7 * Week.DAY : start;
    }

    //! The sessions to ask about now, newest first.
    function due(rows as Array<Array<Number>>, all as Array<Array<Number>>, from as Number, now as Number,
            schema as Schema) as Array<Array<Number>> {
        var found = [] as Array<Array<Number>>;
        for (var i = rows.size() - 1; i >= 0 && rows.size() - i <= KEEP; i--) {
            var row = rows[i];
            if (row[Store.S_DURATION] <= 0 || Week.sessionDay(row, schema) < from
                    || now - row[Store.S_START] - row[Store.S_DURATION] < MIN_AGE_SEC) {
                continue;
            }
            var entry = seenIn(all, row[Store.S_START]);
            if (entry == null || (entry[F_AVG] == NO_ANSWER && now - entry[F_TRIED] >= retryAfter(row, entry, now))) {
                found.add(row);
            }
        }
        return found;
    }

    //! How long after a reply without an answer the session is asked about again.
    function retryAfter(row as Array<Number>, entry as Array<Number>, now as Number) as Number {
        if (ApiState.fast(row, now)) {
            return FAST_RETRY_SEC;
        }
        return entry[F_TRIES] < QUICK_TRIES ? RETRY_SEC : SLOW_SEC;
    }

    //! Where Garmin's list should have the session: after every newer one the watch has.
    function offsetOf(rows as Array<Array<Number>>, start as Number) as Number {
        var newer = 0;
        for (var i = 0; i < rows.size(); i++) {
            if (rows[i][Store.S_START] > start) {
                newer++;
            }
        }
        return newer;
    }

    //! `all` with the entry for `start` set to [start, tried, avg, tries], at most KEEP, the
    //! oldest sessions dropped first. A reply without an answer counts as a try, unless
    //! `counts` is false (the workout's first hour, ApiState.FAST_SEC).
    function withEntry(all as Array<Array<Number>>, start as Number, tried as Number, avg as Number,
            counts as Boolean) as Array<Array<Number>> {
        var tries = avg == NO_ANSWER && counts ? 1 : 0;
        var kept = [] as Array<Array<Number>>;
        for (var i = 0; i < all.size(); i++) {
            if (all[i][F_START] == start) {
                tries += all[i][F_TRIES];
            } else {
                kept.add(all[i]);
            }
        }
        kept.add([start, tried, avg, tries] as Array<Number>);
        while (kept.size() > KEEP) {
            var oldest = kept[0];
            for (var i = 1; i < kept.size(); i++) {
                if (kept[i][F_START] < oldest[F_START]) {
                    oldest = kept[i];
                }
            }
            kept.remove(oldest);
        }
        return kept;
    }

    function putSeen(all as Array<Array<Number>>) as Void {
        if (!Store.put(Store.KEY_API_SEEN, all as Array<Storage.ValueType>)) {
            Journal.problem("STOREFAIL," + Clock.now().value() + ",apiseen");
        }
    }

    //! Whether a response code says Garmin replied, rather than that the phone or the network
    //! didn't carry the request: only a reply counts as a try. A server error (5xx) doesn't
    //! either: it says nothing about the sessions, and the next wake asks again (the 7 Dec 504).
    function replied(code as Number) as Boolean {
        return (code > 0 && code < 500) || (code <= -400 && code >= -403);
    }

    //! Whether the token request's code says the key itself was refused.
    function refused(code as Number) as Boolean {
        return code == 401 || code == 403;
    }

    //! A stored token with more than an hour left, or null.
    function token(now as Number) as String? {
        var value = Store.get(Store.KEY_API_TOKEN);
        if (!(value instanceof Array) || value.size() != 2) {
            return null;
        }
        var stored = value as Array;
        var expiry = stored[1];
        return expiry instanceof Number && expiry > now && stored[0] instanceof String
            ? stored[0] as String : null;
    }

    //! The background's end of a wake: asks about the sessions due, or ends it now.
    function start() as Void {
        _foreground = false;
        try {
            request = plan(Clock.now().value());
            if (request != null) {
                (request as ApiRequest).begin();
                return;
            }
        } catch (e) {
            failed("start", e);
            return;
        }
        Background.exit(null);
    }

    //! The app's own ask as it opens or a key is pasted (decided 5 Dec): the same requests, which
    //! end by calling `done` (it refreshes the screens), not Background.exit. Never throws, and
    //! never starts a second ask while one is under way.
    function startForeground(done as Method) as Void {
        if (request != null) {
            return;
        }
        _foreground = true;
        _done = done;
        try {
            request = plan(Clock.now().value());
            if (request != null) {
                (request as ApiRequest).begin();
                return;
            }
        } catch (e) {
            failed("start", e);
            return;
        }
        _foreground = false;
        _done = null;
    }

    //! The requests to make, or null when there's nothing to ask, no key, a refused key, or no
    //! phone to ask through. Apart from start(), so the rows and the schema are freed before the
    //! first request is measured.
    function plan(now as Number) as ApiRequest? {
        var apiKey = ApiState.key();
        var state = ApiState.sync(apiKey);
        if (apiKey == null) {
            return null;
        }
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var rows = Store.sessions();
        var waiting = due(rows, seen(), unfrozenFrom(Clock.today().value(), now, schema), now, schema);
        if (!_foreground && Store.get(Store.KEY_API_ASKING) != null) {
            // The last wake that asked was killed or threw, as it may again: a try for all, so it
            // isn't repeated every hour.
            Journal.problem("API_UNFINISHED," + now + "," + waiting.size());
            triedAll(waiting, 0, now);
            Store.remove(Store.KEY_API_ASKING);
            Journal.flush();
            return null;
        }
        if (waiting.size() == 0) {
            return null;
        }
        if (state[ApiState.K_EXPIRED] != 0 && now - state[ApiState.K_EXPIRED] < SLOW_SEC) {
            return null;
        }
        if (!System.getDeviceSettings().phoneConnected) {
            Journal.diag("API_NOPHONE," + now + "," + waiting.size());
            Journal.flush();
            return null;
        }
        Journal.diag("API_ASK," + now + "," + waiting[0][Store.S_START] + ",key," + apiKey.length()
            + "," + waiting.size() + "," + (_foreground ? "app" : "wake"));
        Journal.flush();
        if (!_foreground) {
            // The wake marked as running again and the ask marked, so a process killed while it
            // waits counts as KILLED and API_UNFINISHED at the next wake.
            Rebuild.setWaking(now);
            Store.put(Store.KEY_API_ASKING, now);
        }
        return new ApiRequest(apiKey, waiting, offsetOf(rows, waiting[0][Store.S_START]), now);
    }

    //! Counts a reply without an answer for every session from `from` on.
    function triedAll(rows as Array<Array<Number>>, from as Number, now as Number) as Void {
        var all = seen();
        for (var i = from; i < rows.size(); i++) {
            all = withEntry(all, rows[i][Store.S_START], now, NO_ANSWER, !ApiState.fast(rows[i], now));
        }
        putSeen(all);
    }

    //! Records Garmin's refusal of the key (the glance, Settings and an alert say so, and the
    //! questions come back), or that it took the key again.
    function keyRefused(apiKey as String, refusedNow as Boolean, now as Number) as Void {
        var state = ApiState.sync(apiKey);
        var was = state[ApiState.K_EXPIRED] != 0;
        if (refusedNow == was && !refusedNow) {
            return;
        }
        state[ApiState.K_EXPIRED] = refusedNow ? now : 0;
        ApiState.putState(state);
        if (refusedNow != was) {
            Journal.result("APIKEY," + now + "," + (refusedNow ? "refused" : "taken"));
            Week.update();
        }
    }

    //! Scores each session Garmin answered (`found`: [start, avg] pairs) in the weeks that can
    //! still change, then the week once. Mirrors Confirm.answer: the answer is stored first
    //! (KEY_API_SEEN, by the caller), then the row, then Week.update and the journal.
    function settle(found as Array<Array<Number>>, now as Number) as Void {
        if (found.size() == 0) {
            return;
        }
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var from = unfrozenFrom(Clock.today().value(), now, schema);
        var rows = Store.sessions();
        var changed = 0;
        for (var i = 0; i < found.size(); i++) {
            var row = Store.sessionAt(rows, found[i][0]);
            if (row == null || Week.sessionDay(row, schema) < from) {
                continue;
            }
            var maxHr = Rebuild.resolveMaxHr(Week.sessionDay(row, schema));
            if (maxHr <= 0) {
                continue;
            }
            var scored = ApiState.scored(row, found[i][1], maxHr, schema);
            scored[Store.S_AT] = now;
            if (!Store.upsertSession(scored)) {
                Rebuild.storeFail("sessions");
                continue;
            }
            rows = Store.sessions();
            changed++;
            Journal.result("APIHR," + now + "," + row[Store.S_START] + "," + found[i][1] + ","
                + row[Store.S_LOW] + "," + row[Store.S_HIGH] + "," + scored[Store.S_LOW] + ","
                + scored[Store.S_HIGH] + "," + maxHr);
        }
        if (changed > 0) {
            Week.update();
        }
    }

    //! Ends an ask normally: nothing is left for the next wake to count.
    function finish() as Void {
        if (!_foreground) {
            Store.remove(Store.KEY_API_ASKING);
        }
        close();
    }

    //! Ends the ask. The journal first: the spike's 2 Dec crash ran out of memory in the flush
    //! after the peak was saved, losing the run's API line (api-heart-rate, Verification).
    function close() as Void {
        var foreground = _foreground;
        var done = _done;
        request = null;
        _foreground = false;
        _done = null;
        try {
            Journal.flush();
            if (!foreground) {
                Health.atLeast(Health.H_BG_PEAK, System.getSystemStats().usedMemory);
                Health.save();
            }
        } catch (e) {
            // The ask ends either way.
        }
        if (foreground) {
            if (done != null) {
                done.invoke();
            }
            return;
        }
        Rebuild.setWaking(null);
        Background.exit(null);
    }

    //! A step that threw: journalled, and a background wake ends with KEY_API_ASKING left for
    //! plan().
    function failed(where as String, e as Exception) as Void {
        Journal.problem("API_FAIL," + Clock.now().value() + "," + where + "," + e.getErrorMessage());
        close();
    }

    //! The number after "<field>": in a JSON text, rounded half up to a whole number, or null.
    function numberAfter(text as String, field as String) as Long? {
        var at = text.find("\"" + field + "\":");
        if (at == null) {
            return null;
        }
        var from = at + field.length() + 3;
        var size = text.length();
        while (from < size && (text.substring(from, from + 1) as String).equals(" ")) {
            from++;
        }
        var to = from;
        while (to < size && "0123456789".find(text.substring(to, to + 1) as String) != null) {
            to++;
        }
        if (to == from) {
            return null;
        }
        var value = (text.substring(from, to) as String).toLong() as Long;
        if (to + 1 < size && (text.substring(to, to + 1) as String).equals(".")
                && "56789".find(text.substring(to + 1, to + 2) as String) != null) {
            value += 1;
        }
        return value;
    }
}

//! One ask's requests: the token if needed, then the activity list, one activity a request,
//! always as text. Its callbacks end the ask.
(:background, :glance_only)
class ApiRequest {

    var apiKey as String;
    //! The sessions due, newest first, and the one being looked for.
    var rows as Array<Array<Number>>;
    var index as Number = 0;
    var asked as Number;
    //! The list's index to read, and the way the search for this session last moved along it:
    //! 1 to older activities, -1 to newer, 0 not yet. Turning round means it isn't listed.
    var offset as Number;
    var direction as Number = 0;
    var replies as Number = 0;
    var memBefore as Number = 0;
    var startedMs as Number;
    //! [start, average] for each session Garmin answered, scored as the ask ends.
    var found as Array<Array<Number>> = [] as Array<Array<Number>>;

    function initialize(key as String, due as Array<Array<Number>>, from as Number, now as Number) {
        apiKey = key;
        rows = due;
        offset = from;
        asked = now;
        startedMs = System.getTimer();
    }

    function begin() as Void {
        var token = ApiFetch.token(asked);
        if (token != null) {
            search(token);
        } else {
            requestToken();
        }
    }

    function requestToken() as Void {
        Communications.makeWebRequest(ApiFetch.BASE + ApiFetch.TOKEN_PATH, null, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {"Authorization" => "ApiKey " + apiKey, "Accept" => "*/*"},
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, method(:onToken));
    }

    function onToken(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        try {
            tokenCame(code, data as Object?);
        } catch (e) {
            ApiFetch.failed("token", e);
        }
    }

    function tokenCame(code as Number, data as Object?) as Void {
        var now = Clock.now().value();
        var token = data instanceof String ? stripQuotes(data) : null;
        Journal.diag("API_TOKEN," + now + "," + code + "," + (token != null ? token.length() : -1));
        if (ApiFetch.refused(code)) {
            ApiFetch.keyRefused(apiKey, true, now);
        }
        if (code != 200 || token == null || token.length() == 0) {
            if (ApiFetch.replied(code) && !ApiFetch.refused(code)) {
                ApiFetch.triedAll(rows, index, asked);
            }
            ApiFetch.finish();
            return;
        }
        ApiFetch.keyRefused(apiKey, false, now);
        if (!Store.put(Store.KEY_API_TOKEN, [token, now + ApiFetch.TOKEN_LIFE_SEC] as Array<Storage.ValueType>)) {
            Journal.problem("STOREFAIL," + now + ",apitoken");
        }
        search(token);
    }

    function stripQuotes(value as String) as String {
        var size = value.length();
        if (size >= 2 && (value.substring(0, 1) as String).equals("\"")
                && (value.substring(size - 1, size) as String).equals("\"")) {
            return value.substring(1, size - 1) as String;
        }
        return value;
    }

    function search(token as String) as Void {
        memBefore = System.getSystemStats().usedMemory;
        Communications.makeWebRequest(ApiFetch.BASE + ApiFetch.SEARCH_PATH, {"start" => offset, "limit" => 1}, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => {"Authorization" => "Bearer " + token, "Accept" => "application/json"},
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, method(:onList));
    }

    function onList(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        var memAfter = System.getSystemStats().usedMemory;
        try {
            var activity = code == 200 ? read(data as Object?) : [-1, ApiFetch.NO_ANSWER, -1] as Array<Number>;
            data = null;
            listCame(code, activity, memAfter);
        } catch (e) {
            ApiFetch.failed("list", e);
        }
    }

    function listCame(code as Number, activity as Array<Number>, memAfter as Number) as Void {
        replies++;
        if (code == 200) {
            var state = ApiState.sync(apiKey);
            state[ApiState.K_REPLIED] = Clock.now().value();
            ApiState.putState(state);
        }
        if (code == 200 && activity[2] >= 0) {
            if (check(activity, memAfter) && again()) {
                return;
            }
        } else {
            journal(code, ApiFetch.NO_ANSWER, activity[2], memAfter);
            if (code == 401) {
                // The token (or the key behind it) no longer works: the next ask makes a new one,
                // and a refused key shows there.
                Store.remove(Store.KEY_API_TOKEN);
            }
            if (ApiFetch.replied(code)) {
                // It says nothing about any session (a refused token, an error, an unreadable reply).
                ApiFetch.triedAll(rows, index, asked);
            }
        }
        ApiFetch.settle(found, Clock.now().value());
        ApiFetch.finish();
    }

    //! Checks the listed activity ([start, average, items], start -1 past the list's end)
    //! against the sessions due, recording each one settled. Returns whether another activity
    //! is needed, with offset set to it.
    function check(activity as Array<Number>, memAfter as Number) as Boolean {
        var at = activity[0];
        var all = ApiFetch.seen();
        var settled = false;
        var more = false;
        while (index < rows.size() && !more) {
            var start = rows[index][Store.S_START];
            var match = at >= 0 && (at - start).abs() <= ApiFetch.MATCH_SEC;
            var way = at > start ? 1 : -1;
            journal(200, match ? activity[1] : ApiFetch.NO_ANSWER, activity[2], memAfter);
            if (!match && direction != -way && (way == 1 || offset > 0)) {
                direction = way;
                offset += way;
                more = true;
            } else {
                // Found, or the activities either side of it are listed and it isn't.
                all = ApiFetch.withEntry(all, start, asked, match ? activity[1] : ApiFetch.NO_ANSWER,
                    !ApiState.fast(rows[index], asked));
                if (match && activity[1] > 0) {
                    found.add([start, activity[1]] as Array<Number>);
                }
                settled = true;
                index++;
                direction = 0;
            }
        }
        if (settled) {
            ApiFetch.putSeen(all);
        }
        return more;
    }

    //! Asks again if this ask may. One that stops before settling any session counts a try for
    //! the first, so a session that can't be reached never holds up the others.
    function again() as Boolean {
        var token = ApiFetch.token(Clock.now().value());
        if (token != null && replies < ApiFetch.MAX_REPLIES && System.getTimer() - startedMs < ApiFetch.MAX_MS) {
            Journal.flush();
            search(token);
            return true;
        }
        if (index == 0) {
            ApiFetch.putSeen(ApiFetch.withEntry(ApiFetch.seen(), rows[0][Store.S_START], asked, ApiFetch.NO_ANSWER,
                !ApiState.fast(rows[0], asked)));
        }
        return false;
    }

    function journal(code as Number, avg as Number, items as Number, memAfter as Number) as Void {
        var row = rows[index < rows.size() ? index : rows.size() - 1];
        Journal.result("API," + row[Store.S_START] + ",text," + code + ","
            + (avg >= 0 ? avg.toString() : (avg == ApiFetch.NO_HR ? "none" : "-")) + ","
            + row[Store.S_LOW] + "," + row[Store.S_HIGH] + "," + items + "," + memBefore + "," + memAfter + ","
            + (Clock.now().value() - row[Store.S_START] - row[Store.S_DURATION]) / 60 + "," + offset + "," + replies);
    }

    //! [start, average HR or NO_HR, items] of the listed activity, from the reply's text: start
    //! -1 and 0 items past the list's end, items -1 when it can't be read.
    function read(data as Object?) as Array<Number> {
        if (!(data instanceof String)) {
            return [-1, ApiFetch.NO_ANSWER, -1] as Array<Number>;
        }
        var begin = ApiFetch.numberAfter(data, "beginTimestamp");
        if (begin == null) {
            return [-1, ApiFetch.NO_ANSWER, data.find("{") == null ? 0 : -1] as Array<Number>;
        }
        var avg = ApiFetch.numberAfter(data, "averageHR");
        return [(begin / 1000).toNumber(), avg != null ? avg.toNumber() : ApiFetch.NO_HR, 1] as Array<Number>;
    }
}
