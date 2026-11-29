import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.PersistedContent;
import Toybox.System;

//! The spike's question (api-watch-spike): can the background fetch a finished session's exact
//! average heart rate from the Personal API through the phone, within the background's memory,
//! soon enough after a save? It scores nothing. Each answer is journalled as an API line beside
//! the rebuilt row's range, for the PC to read:
//!
//!   API,<start>,<mode>,<code>,<avg|->,<low>,<high>,<items>,<mem before>,<mem after>,<min since end>,<offset>
//!
//! mode is "json" (the list parsed into Dictionaries) or "text" (the raw body searched for the
//! two fields), tried when JSON fails, so both costs are measured. Everything here is journalled,
//! never thrown, and the key is never journalled, printed or shown: only its length.
//!
//! The row to ask about: the newest one that ended within WINDOW_SEC with no answer yet, at
//! most one request chain per wake and one per row per RETRY_SEC. While one waits, wakeSoon
//! asks for 5-minute wakes, so arrival is measured to about 5 minutes.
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
    //! Sessions ending longer ago than this are given up on, as "no arrival in 6 h".
    const WINDOW_SEC = 6 * 3600;
    const RETRY_SEC = 10 * 60;
    //! The token lasts 24 h (measured by the PC check, #107); it's renewed an hour early.
    const TOKEN_LIFE_SEC = 23 * 3600;
    //! As tools/check_sessions.py matches a FIT file to a session.
    const MATCH_SEC = 2;
    const KEEP = 10;
    //! How many activities to list when the newest isn't the session (another came after it).
    const WIDER_LIMIT = 3;

    //! One entry in Store.KEY_API_SEEN.
    enum {
        F_START,
        F_TRIED,      // when it was last asked about
        F_AVG,        // the API's average HR (bpm), NO_ANSWER, or NO_HR when it lists none
        F_TRIES,
        F_SIZE
    }
    const NO_ANSWER = -1;
    const NO_HR = -2;

    //! The request under way, which keeps its callbacks alive until the wake ends.
    var request as ApiRequest? = null;
    //! The key as this process read it (wakeSoon, then start, in the same wake), and whether it
    //! was read. finish() forgets them.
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

    function recent(row as Array<Number>, now as Number) as Boolean {
        return row[Store.S_START] + row[Store.S_DURATION] >= now - WINDOW_SEC
            && row[Store.S_DURATION] > 0;
    }

    //! Whether a recent session still has no answer (and there's a key to ask with). Its rows
    //! are dropped when it returns, so start() loading them again never holds two copies.
    function waiting(now as Number) as Boolean {
        if (key() == null) {
            return false;
        }
        var rows = Store.sessions();
        var all = seen();
        for (var i = 0; i < rows.size(); i++) {
            var entry = seenIn(all, rows[i][Store.S_START]);
            if (recent(rows[i], now) && (entry == null || entry[F_AVG] == NO_ANSWER)) {
                return true;
            }
        }
        return false;
    }

    //! The newest recent row with no answer that wasn't asked about within RETRY_SEC.
    function next(rows as Array<Array<Number>>, all as Array<Array<Number>>, now as Number) as Array<Number>? {
        for (var i = rows.size() - 1; i >= 0; i--) {
            var row = rows[i];
            var entry = seenIn(all, row[Store.S_START]);
            if (recent(row, now) && (entry == null
                    || (entry[F_AVG] == NO_ANSWER && now - entry[F_TRIED] >= RETRY_SEC))) {
                return row;
            }
        }
        return null;
    }

    //! `all` with the entry for `start` set to [start, tried, avg, tries + 1], newest last, at
    //! most KEEP. A try adds one; an answer (avg) keeps the count.
    function withEntry(all as Array<Array<Number>>, start as Number, tried as Number, avg as Number,
            countTry as Boolean) as Array<Array<Number>> {
        var tries = 0;
        var kept = [] as Array<Array<Number>>;
        for (var i = 0; i < all.size(); i++) {
            if (all[i][F_START] == start) {
                tries = all[i][F_TRIES];
            } else {
                kept.add(all[i]);
            }
        }
        kept.add([start, tried, avg, countTry ? tries + 1 : tries] as Array<Number>);
        while (kept.size() > KEEP) {
            kept.remove(kept[0]);
        }
        return kept;
    }

    function record(start as Number, tried as Number, avg as Number, countTry as Boolean) as Void {
        if (!Store.put(Store.KEY_API_SEEN, withEntry(seen(), start, tried, avg, countTry) as Array<Storage.ValueType>)) {
            Journal.problem("STOREFAIL," + Clock.now().value() + ",apiseen");
        }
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

    //! The background's end of a wake: asks about the next row, or ends it now.
    function start() as Void {
        var now = Clock.now().value();
        var apiKey = key();
        var row = apiKey != null ? next(Store.sessions(), seen(), now) : null;
        if (row == null || apiKey == null) {
            Background.exit(null);
            return;
        }
        try {
            record(row[Store.S_START], now, NO_ANSWER, true);
            Journal.diag("API_ASK," + now + "," + row[Store.S_START] + ",key," + apiKey.length());
            // On Storage before the request, and the wake marked as running again, so a process
            // killed while it waits leaves the line and counts as KILLED at the next wake.
            Journal.flush();
            Rebuild.setWaking(now);
            request = new ApiRequest(apiKey, row, now);
            (request as ApiRequest).begin();
        } catch (e) {
            failed("start", e);
        }
    }

    //! Ends the wake: the journal and the peak memory first, which the wake saved before the
    //! request began.
    function finish() as Void {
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

    //! A step that threw: journalled, and the wake ends.
    function failed(where as String, e as Exception) as Void {
        Journal.problem("API_FAIL," + Clock.now().value() + "," + where + "," + e.getErrorMessage());
        finish();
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

//! One request chain: the token if needed, then the activity list, JSON first and text when JSON
//! fails. Its callbacks end the wake.
(:background)
class ApiRequest {

    var apiKey as String;
    var row as Array<Number>;
    var asked as Number;
    var limit as Number = 1;
    //! The list's index to start from: text mode reads one activity a request, so it looks past
    //! a newer one by asking for the next.
    var offset as Number = 0;
    var text as Boolean = false;
    var memBefore as Number = 0;

    function initialize(key as String, session as Array<Number>, now as Number) {
        apiKey = key;
        row = session;
        asked = now;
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
        Communications.makeWebRequest(ApiFetch.BASE + ApiFetch.SEARCH_PATH, {"start" => offset, "limit" => limit}, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => {"Authorization" => "Bearer " + token, "Accept" => "application/json"},
            :responseType => text ? Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
                                  : Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onList));
    }

    function onList(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        var memAfter = System.getSystemStats().usedMemory;
        try {
            listCame(code, data as Object?, memAfter);
        } catch (e) {
            ApiFetch.failed("list", e);
        }
    }

    function listCame(code as Number, data as Object?, memAfter as Number) as Void {
        var now = Clock.now().value();
        var start = row[Store.S_START];
        // [average or NO_ANSWER / NO_HR, items, newest start] from whichever form came back.
        var found = code == 200 ? read(data, start) : [ApiFetch.NO_ANSWER, -1, -1] as Array<Number>;
        data = null;
        Journal.result("API," + start + "," + (text ? "text" : "json") + "," + code + ","
            + (found[0] >= 0 ? found[0].toString() : (found[0] == ApiFetch.NO_HR ? "none" : "-")) + ","
            + row[Store.S_LOW] + "," + row[Store.S_HIGH] + "," + found[1] + "," + memBefore + "," + memAfter + ","
            + (now - start - row[Store.S_DURATION]) / 60 + "," + offset);

        if (code == 401) {
            // The token (or the key behind it) no longer works: the next try makes a new one.
            Store.remove(Store.KEY_API_TOKEN);
        }
        if (found[0] != ApiFetch.NO_ANSWER) {
            ApiFetch.record(start, asked, found[0], false);
        } else if (code == 200 && found[2] > start + ApiFetch.MATCH_SEC) {
            // A newer activity is listed first: look a little further back. JSON asks for
            // WIDER_LIMIT at once; text reads one at a time, as far.
            if (!text && limit == 1) {
                limit = ApiFetch.WIDER_LIMIT;
                if (retry()) {
                    return;
                }
            } else if (text && offset + 1 < ApiFetch.WIDER_LIMIT) {
                offset++;
                if (retry()) {
                    return;
                }
            }
        } else if (!text && ((code <= -400 && code >= -403) || (code == 200 && found[1] < 0))) {
            // JSON couldn't be parsed, held or read as a list: try the raw text, which costs
            // only its length.
            text = true;
            limit = 1;
            offset = 0;
            if (retry()) {
                return;
            }
        }
        ApiFetch.finish();
    }

    function retry() as Boolean {
        var token = ApiFetch.token(Clock.now().value());
        if (token == null) {
            return false;
        }
        Journal.flush();
        search(token);
        return true;
    }

    //! [average HR, items listed, newest start] for the session at `start`. Text mode reads
    //! only the first activity (limit 1), whose fields can come in any order.
    function read(data as Object?, start as Number) as Array<Number> {
        if (data instanceof String) {
            var begin = ApiFetch.numberAfter(data, "beginTimestamp");
            var newest = begin != null ? (begin / 1000).toNumber() : -1;
            if (begin == null || (newest - start).abs() > ApiFetch.MATCH_SEC) {
                return [ApiFetch.NO_ANSWER, begin != null ? 1 : 0, newest] as Array<Number>;
            }
            var avg = ApiFetch.numberAfter(data, "averageHR");
            return [avg != null ? avg.toNumber() : ApiFetch.NO_HR, 1, newest] as Array<Number>;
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
            return [ApiFetch.NO_ANSWER, -1, -1] as Array<Number>;
        }
        var newest = -1;
        for (var i = 0; i < items.size(); i++) {
            var item = items[i] as Object?;
            if (!(item instanceof Dictionary)) {
                continue;
            }
            var activity = item as Dictionary;
            var begin = ApiFetch.whole(activity["beginTimestamp"] as Object?);
            if (begin == null) {
                continue;
            }
            var at = (begin / 1000).toNumber();
            if (at > newest) {
                newest = at;
            }
            if ((at - start).abs() <= ApiFetch.MATCH_SEC) {
                var avg = ApiFetch.whole(activity["averageHR"] as Object?);
                return [avg != null ? avg.toNumber() : ApiFetch.NO_HR, items.size(), newest] as Array<Number>;
            }
        }
        return [ApiFetch.NO_ANSWER, items.size(), newest] as Array<Number>;
    }
}
