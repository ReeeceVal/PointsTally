import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.PersistedContent;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! Each session's exact average heart rate from the Personal API, through the phone
//! (api-heart-rate, after the api-watch-spike). Only with the user's own key, from the phone
//! settings; without one it asks nothing and the wake ends at once.
//!
//! Two ends, sized by the 8 Dec probe (tools/apiprobe): a background wake has 60 KB, 49.8 KB of
//! it code, so it makes **one read**, for one unsure session, and only with ROOM free; the app has
//! hundreds of KB and reads every session due at once (ApiApp). Either way a session is looked
//! up by its day (startDate = endDate), one activity a request, **always as text**: the spike
//! ran out of memory on a 4 KB reply parsed into a Dictionary. An answer is saved at once in
//! KEY_API_SEEN; settle() scores it onto its row at the next wake's start or as the app's ask
//! ends, never after a read in the same wake. The wake after a background answer comes 5
//! minutes on, and so does every wake while an unsure session waits (ApiState.asksSoon).
//!
//!   API,<start>,<code>,<avg|-|none>,<offset>,<min since end>,<free>,<app|wake>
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
    //! Free memory a background read needs: the largest reply seen (4.1 KB) and the work around
    //! it. On 8 Dec one 2.7 KB read took 2.7 KB and left 6.1 KB of 8.9 KB.
    const ROOM = 8192;
    //! The token lasts 24 h (measured by the PC check, #107); it's renewed an hour early.
    const TOKEN_LIFE_SEC = 23 * 3600;
    //! As tools/check_sessions.py matches a FIT file to a session.
    const MATCH_SEC = 2;
    //! The newest sessions asked about and remembered: more than two weeks hold.
    const KEEP = 30;
    //! How far the app steps along a day's list when the watch's count of the day is off (an
    //! activity from another device, or one deleted).
    const MAX_STEP = 3;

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
    var call as ApiCall? = null;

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

    //! The sessions to ask about now, newest first: only the unsure ones when `unsureOnly` (the
    //! background), else the unsure ones first.
    function due(rows as Array<Array<Number>>, all as Array<Array<Number>>, from as Number, now as Number,
            schema as Schema, unsureOnly as Boolean) as Array<Array<Number>> {
        var unsure = [] as Array<Array<Number>>;
        var firm = [] as Array<Array<Number>>;
        for (var i = rows.size() - 1; i >= 0 && rows.size() - i <= KEEP; i--) {
            var row = rows[i];
            if (row[Store.S_DURATION] <= 0 || Week.sessionDay(row, schema) < from
                    || now - row[Store.S_START] - row[Store.S_DURATION] < MIN_AGE_SEC) {
                continue;
            }
            var entry = seenIn(all, row[Store.S_START]);
            if (entry == null || (entry[F_AVG] == NO_ANSWER && now - entry[F_TRIED] >= retryAfter(row, entry, now))) {
                if (ApiState.unsure(row)) {
                    unsure.add(row);
                } else if (!unsureOnly) {
                    firm.add(row);
                }
            }
        }
        return unsure.addAll(firm);
    }

    //! How long after a reply without an answer the session is asked about again.
    function retryAfter(row as Array<Number>, entry as Array<Number>, now as Number) as Number {
        if (ApiState.fast(row, now)) {
            return FAST_RETRY_SEC;
        }
        return entry[F_TRIES] < QUICK_TRIES ? RETRY_SEC : SLOW_SEC;
    }

    //! The session's local day, as Garmin's search takes it: "2026-12-05".
    function dayOf(start as Number) as String {
        var info = Gregorian.info(new Time.Moment(start), Time.FORMAT_SHORT);
        return info.year.format("%04d") + "-" + (info.month as Number).format("%02d") + "-" + info.day.format("%02d");
    }

    //! Where the session should be in its day's list, newest first: after the watch's newer
    //! sessions that day.
    function offsetIn(rows as Array<Array<Number>>, start as Number) as Number {
        var day = dayOf(start);
        var newer = 0;
        for (var i = 0; i < rows.size(); i++) {
            var other = rows[i][Store.S_START];
            if (other > start && other - start < Week.DAY && dayOf(other).equals(day)) {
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

    function free() as Number {
        return System.getSystemStats().freeMemory;
    }

    //! The background's end of a wake: one read for one unsure session, or the wake ends now.
    function start() as Void {
        try {
            var next = plan(Clock.now().value());
            if (next != null) {
                call = next;
                next.begin();
                return;
            }
        } catch (e) {
            Journal.problem("API_FAIL," + Clock.now().value() + ",start," + e.getErrorMessage());
        }
        close();
    }

    //! The background's read, or null when there's nothing unsure to ask, no key, a refused key,
    //! no phone to ask through, or too little memory. Apart from start(), so the rows are freed
    //! before the request.
    function plan(now as Number) as ApiCall? {
        var apiKey = ApiState.key();
        var state = ApiState.sync(apiKey);
        if (apiKey == null) {
            return null;
        }
        var asking = Store.get(Store.KEY_API_ASKING);
        if (asking instanceof Number) {
            // The last wake that asked was killed or threw, as it may again: a try for its
            // session, so it isn't repeated every wake.
            Journal.problem("API_UNFINISHED," + now + "," + asking);
            putSeen(withEntry(seen(), asking, now, NO_ANSWER, true));
            Store.remove(Store.KEY_API_ASKING);
            return null;
        }
        if (state[ApiState.K_EXPIRED] != 0 && now - state[ApiState.K_EXPIRED] < SLOW_SEC) {
            return null;
        }
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var rows = Store.sessions();
        var waiting = due(rows, seen(), unfrozenFrom(Clock.today().value(), now, schema), now, schema, true);
        if (waiting.size() == 0) {
            return null;
        }
        if (!System.getDeviceSettings().phoneConnected) {
            Journal.diag("API_NOPHONE," + now + "," + waiting.size());
            return null;
        }
        var row = waiting[0];
        var room = free();
        if (room < ROOM) {
            Journal.diag("API_NOROOM," + now + "," + room);
            return null;
        }
        Journal.diag("API_ASK," + now + "," + row[Store.S_START] + ",key," + apiKey.length() + ","
            + waiting.size() + "," + room + ",wake");
        Journal.flush();
        // The wake marked as running again and the ask marked, so a process killed while it waits
        // counts as KILLED and API_UNFINISHED at the next wake.
        Rebuild.setWaking(now);
        Store.put(Store.KEY_API_ASKING, row[Store.S_START]);
        return new ApiCall(apiKey, row, offsetIn(rows, row[Store.S_START]), null, now);
    }

    //! A session's answer, from either end: journalled, and saved at once (settle() scores it).
    //! "Not listed" in a workout's first hour isn't counted as a try (ApiState.FAST_SEC).
    function record(c as ApiCall, code as Number, avg as Number) as Void {
        var now = Clock.now().value();
        Journal.result("API," + c.start + "," + code + ","
            + (avg >= 0 ? avg.toString() : (avg == NO_HR ? "none" : "-")) + "," + c.offset + ","
            + (now - c.start - c.duration) / 60 + "," + free() + "," + (c.owner != null ? "app" : "wake"));
        if (replied(code) && !refused(code)) {
            putSeen(withEntry(seen(), c.start, c.asked, avg, c.asked - c.start - c.duration >= ApiState.FAST_SEC));
        }
    }

    //! The background read's end: the next wake comes 5 minutes on to score an answer.
    function backgroundDone(answered as Boolean) as Void {
        Store.remove(Store.KEY_API_ASKING);
        if (answered) {
            Rebuild.scheduleNext(true);
        }
        close();
    }

    //! Ends the background wake. The journal first: the spike's 2 Dec crash ran out of memory in
    //! the flush after the peak was saved.
    function close() as Void {
        call = null;
        try {
            Journal.flush();
            Health.atLeast(Health.H_BG_PEAK, System.getSystemStats().usedMemory);
            Health.save();
        } catch (e) {
            // The wake ends either way.
        }
        Rebuild.setWaking(null);
        Background.exit(null);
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

    //! Scores every saved average not yet on its row, in the weeks that can still change.
    //! Mirrors Confirm.answer: the answer is stored first (KEY_API_SEEN), then the row, then the
    //! journal; the caller runs Week.update. Returns how many rows changed.
    function settle(now as Number) as Number {
        if (ApiState.key() == null) {
            return 0;
        }
        var all = seen();
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var from = unfrozenFrom(Clock.today().value(), now, schema);
        var rows = Store.sessions();
        var changed = 0;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i];
            var avg = ApiState.averageIn(all, row[Store.S_START]);
            if (avg <= 0 || row[Store.S_HR_SOURCE] == Store.HR_API || Week.sessionDay(row, schema) < from) {
                continue;
            }
            var maxHr = Rebuild.resolveMaxHr(Week.sessionDay(row, schema));
            if (maxHr <= 0) {
                continue;
            }
            var scored = ApiState.scored(row, avg, maxHr, schema);
            scored[Store.S_AT] = now;
            if (!Store.upsertSession(scored)) {
                Rebuild.storeFail("sessions");
                continue;
            }
            changed++;
            Journal.result("APIHR," + now + "," + row[Store.S_START] + "," + avg + ","
                + row[Store.S_LOW] + "," + row[Store.S_HIGH] + "," + scored[Store.S_LOW] + ","
                + scored[Store.S_HIGH] + "," + maxHr);
        }
        return changed;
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

//! One session's lookup: the token if needed, then its day's list from `offset`, one activity a
//! request, always as text. The app's lookups (`owner` set) step along the day when the watch's
//! count is off; the background's never do, to keep to one read.
(:background, :glance_only)
class ApiCall {

    var apiKey as String;
    var start as Number;
    var duration as Number;
    var day as String;
    var offset as Number;
    var asked as Number;
    //! The app's: called with (code, avg) as the lookup ends. Null in the background.
    var owner as Method?;
    var token as String? = null;
    var steps as Number = 0;
    //! The way the app last stepped along the day: 1 to older, -1 to newer, 0 not yet.
    var direction as Number = 0;

    function initialize(key as String, row as Array<Number>, from as Number, done as Method?, now as Number) {
        apiKey = key;
        start = row[Store.S_START];
        duration = row[Store.S_DURATION];
        day = ApiFetch.dayOf(start);
        offset = from;
        asked = now;
        owner = done;
    }

    function begin() as Void {
        token = ApiFetch.token(asked);
        if (token != null) {
            search();
            return;
        }
        Communications.makeWebRequest(ApiFetch.BASE + ApiFetch.TOKEN_PATH, null, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {"Authorization" => "ApiKey " + apiKey, "Accept" => "*/*"},
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, method(:onToken));
    }

    function onToken(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        try {
            tokenCame(code, data instanceof String ? stripQuotes(data) : null);
        } catch (e) {
            failed("token", e);
        }
    }

    function tokenCame(code as Number, value as String?) as Void {
        var now = Clock.now().value();
        Journal.diag("API_TOKEN," + now + "," + code + "," + (value != null ? value.length() : -1));
        if (ApiFetch.refused(code)) {
            ApiFetch.keyRefused(apiKey, true, now);
        }
        if (code != 200 || value == null || value.length() == 0) {
            finish(code, ApiFetch.NO_ANSWER);
            return;
        }
        ApiFetch.keyRefused(apiKey, false, now);
        if (!Store.put(Store.KEY_API_TOKEN, [value, now + ApiFetch.TOKEN_LIFE_SEC] as Array<Storage.ValueType>)) {
            Journal.problem("STOREFAIL," + now + ",apitoken");
        }
        token = value;
        search();
    }

    function stripQuotes(value as String) as String {
        var size = value.length();
        if (size >= 2 && (value.substring(0, 1) as String).equals("\"")
                && (value.substring(size - 1, size) as String).equals("\"")) {
            return value.substring(1, size - 1) as String;
        }
        return value;
    }

    function search() as Void {
        if (owner == null && ApiFetch.free() < ApiFetch.ROOM) {
            // The token took the room the read needs: the next wake reads, with the token kept.
            Journal.diag("API_NOROOM," + Clock.now().value() + "," + ApiFetch.free());
            finish(0, ApiFetch.NO_ANSWER);
            return;
        }
        Communications.makeWebRequest(ApiFetch.BASE + ApiFetch.SEARCH_PATH,
            {"startDate" => day, "endDate" => day, "start" => offset, "limit" => 1}, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => {"Authorization" => "Bearer " + (token as String), "Accept" => "application/json"},
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, method(:onList));
    }

    function onList(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        try {
            var activity = code == 200 ? read(data as Object?) : [-1, ApiFetch.NO_ANSWER, -1] as Array<Number>;
            data = null;
            listCame(code, activity);
        } catch (e) {
            failed("list", e);
        }
    }

    //! A reply's activity ([start, average, items], start -1 when the day has none at `offset`).
    function listCame(code as Number, activity as Array<Number>) as Void {
        if (code == 200) {
            var state = ApiState.sync(apiKey);
            state[ApiState.K_REPLIED] = Clock.now().value();
            ApiState.putState(state);
        }
        if (code == 401) {
            // The token (or the key behind it) no longer works: the next ask makes a new one, and
            // a refused key shows there.
            Store.remove(Store.KEY_API_TOKEN);
        }
        if (code == 200 && activity[2] >= 0) {
            var at = activity[0];
            if (at >= 0 && (at - start).abs() <= ApiFetch.MATCH_SEC) {
                finish(code, activity[1]);
                return;
            }
            if (stepFor(at)) {
                search();
                return;
            }
        }
        finish(code, ApiFetch.NO_ANSWER);
    }

    //! Whether the app steps along the day after finding the activity at `at` (-1: none) where it
    //! looked, moving `offset` if so: another activity there, or the day ends sooner, when the
    //! watch's count of the day is off. One way only, and never in the background.
    function stepFor(at as Number) as Boolean {
        var way = at > start ? 1 : -1;
        if (owner == null || steps >= ApiFetch.MAX_STEP || direction == -way || offset + way < 0) {
            return false;
        }
        direction = way;
        offset += way;
        steps++;
        return true;
    }

    //! [start, average HR or NO_HR, items] of the listed activity, from the reply's text: start
    //! -1 and 0 items when the day has none there, items -1 when it can't be read.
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

    function failed(where as String, e as Exception) as Void {
        Journal.problem("API_FAIL," + Clock.now().value() + "," + where + "," + e.getErrorMessage());
        finish(-1, ApiFetch.NO_ANSWER);
    }

    function finish(code as Number, avg as Number) as Void {
        try {
            ApiFetch.record(self, code, avg);
        } catch (e) {
            Journal.problem("API_FAIL," + Clock.now().value() + ",record," + e.getErrorMessage());
        }
        if (owner != null) {
            (owner as Method).invoke(code, avg);
            return;
        }
        ApiFetch.backgroundDone(avg != ApiFetch.NO_ANSWER);
    }
}
