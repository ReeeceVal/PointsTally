import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.PersistedContent;
import Toybox.System;

//! The spike's question (api-watch-spike): can the background fetch a finished session's exact
//! average heart rate from the Personal API through the phone, within the background's memory?
//! It scores nothing. Each answer is journalled as an API line beside the rebuilt row's range,
//! for the PC to read:
//!
//!   API,<start>,<mode>,<code>,<avg|->,<low>,<high>,<items>,<mem before>,<mem after>,<min since end>,<offset>,<reply>
//!
//! mode is "json" (the list parsed into Dictionaries) or "text" (the raw body searched for the
//! two fields), tried when JSON fails, so both costs are measured. reply numbers the replies in
//! a wake: two lines with the same number are two sessions checked against one reply. Everything
//! here is journalled, never thrown, and the key is never journalled, printed or shown: only its
//! length.
//!
//! The sessions to ask about (due): every one with no answer in a week that hasn't frozen. It
//! asks only on wakes the app has anyway (hourly, and after a workout) and only when the phone is
//! connected. Garmin's list is newest first and is read one activity a request, from where the
//! session should be by the watch's own rows.
(:background)
module ApiFetch {

    const BASE = "https://personal.connectapi.garmin.com";
    const TOKEN_PATH = "/personalapitoken-service/personal-api/personal-api-key/token";
    const SEARCH_PATH = "/activitylist-service/activities/search/activities";
    const KEY_PROPERTY = "apiKey";
    //! tools/api_key.py pads the key to KEY_CHARS with this, so the settings file it patches
    //! keeps its length.
    const PAD = "~";
    const KEY_CHARS = 200;
    //! A session Garmin doesn't list is asked about again after RETRY_SEC (just under the hourly
    //! wake), and after QUICK_TRIES only every SLOW_SEC, so a deleted activity costs little.
    const RETRY_SEC = 50 * 60;
    const QUICK_TRIES = 3;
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

    //! One entry in Store.KEY_API_SEEN.
    enum {
        F_START,
        F_TRIED,      // when a reply last came for it
        F_AVG,        // the API's average HR (bpm), NO_ANSWER, or NO_HR when it lists none
        F_TRIES,      // replies without an answer
        F_SIZE
    }
    const NO_ANSWER = -1;
    const NO_HR = -2;

    //! The request under way, which keeps its callbacks alive until the wake ends.
    var request as ApiRequest? = null;
    //! The key as this process read it, and whether it was read. finish() forgets them.
    var _key as String? = null;
    var _keyRead as Boolean = false;

    //! The user's key without its padding, or null when there is none. Read once per process.
    function key() as String? {
        if (!_keyRead) {
            _key = readKey();
            _keyRead = true;
        }
        return _key;
    }

    function readKey() as String? {
        var value = null;
        try {
            value = Properties.getValue(KEY_PROPERTY);
        } catch (e) {
            return null;
        }
        return value instanceof String ? unpad(value) : null;
    }

    //! `value` without the trailing PAD, spaces or line ends, or null when nothing is left.
    function unpad(value as String) as String? {
        var end = value.length();
        while (end > 0) {
            var c = value.substring(end - 1, end) as String;
            if (!c.equals(PAD) && !c.equals(" ") && !c.equals("\n") && !c.equals("\r")) {
                break;
            }
            end--;
        }
        return end > 0 ? value.substring(0, end) : null;
    }

    function seen() as Array<Array<Number>> {
        var value = Store.get(Store.KEY_API_SEEN);
        return value != null ? value as Array<Array<Number>> : [] as Array<Array<Number>>;
    }

    function seenIn(all as Array<Array<Number>>, start as Number) as Array<Number>? {
        for (var i = 0; i < all.size(); i++) {
            if (all[i][F_START] == start) {
                return all[i];
            }
        }
        return null;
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
            if (entry == null || (entry[F_AVG] == NO_ANSWER
                    && now - entry[F_TRIED] >= (entry[F_TRIES] < QUICK_TRIES ? RETRY_SEC : SLOW_SEC))) {
                found.add(row);
            }
        }
        return found;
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
    //! oldest sessions dropped first. A reply without an answer counts as a try.
    function withEntry(all as Array<Array<Number>>, start as Number, tried as Number, avg as Number)
            as Array<Array<Number>> {
        var tries = avg == NO_ANSWER ? 1 : 0;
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
    //! didn't carry the request: only a reply counts as a try.
    function replied(code as Number) as Boolean {
        return code > 0 || unparsed(code);
    }

    //! A reply that came but couldn't be parsed or held.
    function unparsed(code as Number) as Boolean {
        return code <= -400 && code >= -403;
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
        end();
    }

    //! The wake's requests, or null when there's nothing to ask or no phone to ask through. Apart
    //! from start(), so the rows and the schema are freed before the first request is measured.
    function plan(now as Number) as ApiRequest? {
        var apiKey = key();
        if (apiKey == null) {
            return null;
        }
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var rows = Store.sessions();
        var waiting = due(rows, seen(), unfrozenFrom(Clock.today().value(), now, schema), now, schema);
        if (Store.get(Store.KEY_API_ASKING) != null) {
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
        if (!System.getDeviceSettings().phoneConnected) {
            Journal.diag("API_NOPHONE," + now + "," + waiting.size());
            Journal.flush();
            return null;
        }
        Journal.diag("API_ASK," + now + "," + waiting[0][Store.S_START] + ",key," + apiKey.length()
            + "," + waiting.size());
        // On Storage before the request, and the wake marked as running again, so a process
        // killed while it waits leaves the line and counts as KILLED at the next wake.
        Journal.flush();
        Rebuild.setWaking(now);
        Store.put(Store.KEY_API_ASKING, now);
        return new ApiRequest(apiKey, waiting, offsetOf(rows, waiting[0][Store.S_START]), now);
    }

    //! Counts a reply without an answer for every session from `from` on.
    function triedAll(rows as Array<Array<Number>>, from as Number, now as Number) as Void {
        var all = seen();
        for (var i = from; i < rows.size(); i++) {
            all = withEntry(all, rows[i][Store.S_START], now, NO_ANSWER);
        }
        putSeen(all);
    }

    //! Ends a wake that asked nothing.
    function end() as Void {
        forgetKey();
        Background.exit(null);
    }

    //! Ends a wake that asked, normally: nothing is left for the next one to count.
    function finish() as Void {
        Store.remove(Store.KEY_API_ASKING);
        close();
    }

    //! Ends the wake: the journal and the peak memory first, which the wake saved before the
    //! request began.
    function close() as Void {
        try {
            Health.atLeast(Health.H_BG_PEAK, System.getSystemStats().usedMemory);
            Health.save();
            Journal.flush();
        } catch (e) {
            // The wake ends either way.
        }
        Rebuild.setWaking(null);
        request = null;
        forgetKey();
        Background.exit(null);
    }

    //! The next key() reads the setting again: at a wake's end, and in tests that change it.
    function forgetKey() as Void {
        _key = null;
        _keyRead = false;
    }

    //! A step that threw: journalled, and the wake ends with KEY_API_ASKING left for plan().
    function failed(where as String, e as Exception) as Void {
        Journal.problem("API_FAIL," + Clock.now().value() + "," + where + "," + e.getErrorMessage());
        close();
    }

    //! The number after "<field>": in a JSON text, rounded half up to a whole number as whole()
    //! rounds a JSON float, or null.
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

    //! A JSON number as a whole number, or null.
    function whole(value as Object?) as Long? {
        if (value instanceof Number || value instanceof Long) {
            return value.toLong();
        }
        if (value instanceof Float || value instanceof Double) {
            return (value + 0.5).toLong();
        }
        return null;
    }
}

//! One wake's requests: the token if needed, then the activity list, one activity a request,
//! JSON first and text when JSON fails. Its callbacks end the wake.
(:background)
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
    var text as Boolean = false;
    var replies as Number = 0;
    var memBefore as Number = 0;
    var startedMs as Number;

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
        if (code != 200 || token == null || token.length() == 0) {
            if (ApiFetch.replied(code)) {
                ApiFetch.triedAll(rows, index, asked);
            }
            ApiFetch.finish();
            return;
        }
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
            :responseType => text ? Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
                                  : Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onList));
    }

    function onList(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        var memAfter = System.getSystemStats().usedMemory;
        try {
            var found = code == 200 ? read(data as Object?) : [-1, ApiFetch.NO_ANSWER, -1] as Array<Number>;
            data = null;
            listCame(code, found, memAfter);
        } catch (e) {
            ApiFetch.failed("list", e);
        }
    }

    function listCame(code as Number, found as Array<Number>, memAfter as Number) as Void {
        replies++;
        if (code == 200 && found[2] >= 0) {
            if (check(found, memAfter) && again()) {
                return;
            }
        } else {
            journal(code, ApiFetch.NO_ANSWER, found[2], memAfter);
            if (code == 401) {
                // The token (or the key behind it) no longer works: the next wake makes a new one.
                Store.remove(Store.KEY_API_TOKEN);
            }
            if (!text && (ApiFetch.unparsed(code) || code == 200)) {
                // JSON couldn't be parsed, held or read as a list: try the raw text, which costs
                // only its length.
                text = true;
                if (again()) {
                    return;
                }
            } else if (ApiFetch.replied(code)) {
                // It says nothing about any session (a refused key, an error).
                ApiFetch.triedAll(rows, index, asked);
            }
        }
        ApiFetch.finish();
    }

    //! Checks the listed activity ([start, average, items], start -1 past the list's end)
    //! against the sessions due, recording each one settled. Returns whether another activity
    //! is needed, with offset set to it.
    function check(found as Array<Number>, memAfter as Number) as Boolean {
        var at = found[0];
        var all = ApiFetch.seen();
        var settled = false;
        var more = false;
        while (index < rows.size() && !more) {
            var start = rows[index][Store.S_START];
            var match = at >= 0 && (at - start).abs() <= ApiFetch.MATCH_SEC;
            var way = at > start ? 1 : -1;
            journal(200, match ? found[1] : ApiFetch.NO_ANSWER, found[2], memAfter);
            if (!match && direction != -way && (way == 1 || offset > 0)) {
                direction = way;
                offset += way;
                more = true;
            } else {
                // Found, or the activities either side of it are listed and it isn't.
                all = ApiFetch.withEntry(all, start, asked, match ? found[1] : ApiFetch.NO_ANSWER);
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

    //! Asks again if this wake may. One that stops before settling any session counts a try for
    //! the first, so a session that can't be reached never holds up the others.
    function again() as Boolean {
        var token = ApiFetch.token(Clock.now().value());
        if (token != null && replies < ApiFetch.MAX_REPLIES && System.getTimer() - startedMs < ApiFetch.MAX_MS) {
            Journal.flush();
            search(token);
            return true;
        }
        if (index == 0) {
            ApiFetch.putSeen(ApiFetch.withEntry(ApiFetch.seen(), rows[0][Store.S_START], asked, ApiFetch.NO_ANSWER));
        }
        return false;
    }

    function journal(code as Number, avg as Number, items as Number, memAfter as Number) as Void {
        var row = rows[index];
        Journal.result("API," + row[Store.S_START] + "," + (text ? "text" : "json") + "," + code + ","
            + (avg >= 0 ? avg.toString() : (avg == ApiFetch.NO_HR ? "none" : "-")) + ","
            + row[Store.S_LOW] + "," + row[Store.S_HIGH] + "," + items + "," + memBefore + "," + memAfter + ","
            + (Clock.now().value() - row[Store.S_START] - row[Store.S_DURATION]) / 60 + "," + offset + "," + replies);
    }

    //! [start, average HR or NO_HR, items] of the listed activity: start -1 and 0 items past the
    //! list's end, items -1 when it can't be read.
    function read(data as Object?) as Array<Number> {
        if (data instanceof String) {
            var begin = ApiFetch.numberAfter(data, "beginTimestamp");
            if (begin == null) {
                return [-1, ApiFetch.NO_ANSWER, data.find("{") == null ? 0 : -1] as Array<Number>;
            }
            return activity(begin, ApiFetch.numberAfter(data, "averageHR"), 1);
        }
        var items = null;
        if (data instanceof Array) {
            items = data;
        } else if (data instanceof Dictionary) {
            // Some services wrap the list; take the first array value.
            var values = data.values();
            for (var i = 0; i < values.size() && items == null; i++) {
                if (values[i] instanceof Array) {
                    items = values[i] as Array;
                }
            }
        }
        if (items == null) {
            return [-1, ApiFetch.NO_ANSWER, -1] as Array<Number>;
        }
        if (items.size() == 0) {
            return [-1, ApiFetch.NO_ANSWER, 0] as Array<Number>;
        }
        var item = items[0] as Object?;
        if (item instanceof Dictionary) {
            var fields = item as Dictionary;
            var begin = ApiFetch.whole(fields["beginTimestamp"] as Object?);
            if (begin != null) {
                return activity(begin, ApiFetch.whole(fields["averageHR"] as Object?), items.size());
            }
        }
        return [-1, ApiFetch.NO_ANSWER, -1] as Array<Number>;
    }

    function activity(beginMs as Long, avg as Long?, items as Number) as Array<Number> {
        return [(beginMs / 1000).toNumber(), avg != null ? avg.toNumber() : ApiFetch.NO_HR, items] as Array<Number>;
    }
}
