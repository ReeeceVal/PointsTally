import Toybox.Application;
import Toybox.Lang;

//! The Personal API option's state (api-heart-rate), apart from ApiFetch so the code that every
//! build runs (questions, alerts, rows, the week) can ask about it without the web code: the
//! widget leaves ApiFetch out but compiles this, and with AppTraits.API_OPTION false it never
//! has a key, so nothing here changes anything there.
//!
//! A session **waits** for Garmin while a working key is set, Garmin hasn't answered for it,
//! hasn't replied QUICK_TRIES times without listing it, and it ended under WAIT_SEC ago. While it
//! waits it gets no heart-rate question (decided 5 Dec); after that the questions come back.
(:background)
module ApiState {

    const KEY_PROPERTY = "apiKey";
    //! tools/api_key.py pads the key to KEY_CHARS with this, so the settings file it patches
    //! keeps its length.
    const PAD = "~";
    const KEY_CHARS = 200;
    //! How long a session waits for Garmin before its questions come back (decided 5 Dec).
    const WAIT_SEC = 48 * 3600;
    //! Replies without an answer after which a session stops waiting (ApiFetch.QUICK_TRIES).
    const QUICK_TRIES = 3;
    //! The first hour after a workout ends (decided 7 Dec): the background wakes every 5
    //! minutes while one waits for Garmin, it's asked about again 10 minutes after "not listed",
    //! and those tries don't count towards QUICK_TRIES, since Garmin often hasn't had it yet.
    const FAST_SEC = 3600;

    //! KEY_API_STATE.
    enum {
        K_KEY,        // the key's fingerprint, 0 for none
        K_EXPIRED,    // when Garmin refused this key, or 0
        K_REPLIED,    // when Garmin last replied, or 0
        K_ALERTED,    // the fingerprint whose expiry was alerted, or 0
        K_SIZE
    }

    //! ApiFetch.F_* and its answer codes, here so this module needs nothing from ApiFetch.
    const F_START = 0;
    const F_AVG = 2;
    const F_TRIES = 3;
    const NO_ANSWER = -1;

    //! The user's key without its padding, or null when there is none or the app has no option.
    function key() as String? {
        if (!AppTraits.API_OPTION) {
            return null;
        }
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

    //! A number that changes when the key does, never 0, and says nothing useful about the key.
    function fingerprint(key as String) as Number {
        var chars = key.toCharArray();
        var hash = chars.size();
        for (var i = 0; i < chars.size(); i++) {
            hash = (hash * 31 + chars[i].toNumber()) & 0x3FFFFFFF;
        }
        return hash == 0 ? 1 : hash;
    }

    function state() as Array<Number> {
        var value = Store.get(Store.KEY_API_STATE);
        if (value instanceof Array && value.size() == K_SIZE) {
            return value as Array<Number>;
        }
        return [0, 0, 0, 0] as Array<Number>;
    }

    function putState(value as Array<Number>) as Void {
        if (!Store.put(Store.KEY_API_STATE, value as Array<Storage.ValueType>)) {
            Journal.problem("STOREFAIL," + Clock.now().value() + ",apistate");
        }
    }

    //! The state for `key` (null: no key): a new key starts clean, so a pasted key is tried at once
    //! and its expiry can be alerted again. Returns the state, written only when it changed.
    function sync(key as String?) as Array<Number> {
        var now = state();
        var fp = key != null ? fingerprint(key) : 0;
        if (now[K_KEY] == fp) {
            return now;
        }
        var fresh = [fp, 0, 0, now[K_ALERTED]] as Array<Number>;
        putState(fresh);
        if (key == null || now[K_KEY] != 0) {
            // Another key's token is no use; none is needed without a key.
            Store.remove(Store.KEY_API_TOKEN);
        }
        return fresh;
    }

    //! Whether a key is set and Garmin hasn't refused it.
    function working() as Boolean {
        var k = key();
        return k != null && sync(k)[K_EXPIRED] == 0;
    }

    //! Whether a key is set and Garmin refused it.
    function expired() as Boolean {
        var k = key();
        return k != null && sync(k)[K_EXPIRED] != 0;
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

    //! Garmin's average for the session, or -1 when there is none.
    function averageIn(all as Array<Array<Number>>, start as Number) as Number {
        var entry = seenIn(all, start);
        return entry != null && entry[F_AVG] > 0 ? entry[F_AVG] : -1;
    }

    //! Whether the row still waits for Garmin (see the module's comment). `working` is
    //! ApiState.working(), read once by the caller.
    function waits(row as Array<Number>, all as Array<Array<Number>>, working as Boolean, now as Number) as Boolean {
        if (!working || now - row[Store.S_START] - row[Store.S_DURATION] >= WAIT_SEC) {
            return false;
        }
        var entry = seenIn(all, row[Store.S_START]);
        return entry == null || (entry[F_AVG] == NO_ANSWER && entry[F_TRIES] < QUICK_TRIES);
    }

    //! Whether `now` is in the first hour after the row's workout ended (FAST_SEC).
    function fast(row as Array<Number>, now as Number) as Boolean {
        return now - row[Store.S_START] - row[Store.S_DURATION] < FAST_SEC;
    }

    //! Whether an unsure workout waits for Garmin and the background can ask about it soon: with
    //! a working key and the phone connected, one never asked about, or in its first hour (decided
    //! 7 and 8 Dec). The background then wakes every 5 minutes (Rebuild.scheduleNext), one read a
    //! wake, so a backlog drains at the watch's pace; later retries ride the hourly wake.
    function asksSoon(rows as Array<Array<Number>>, now as Number, phone as Boolean) as Boolean {
        if (!phone || !working()) {
            return false;
        }
        var all = seen();
        for (var i = rows.size() - 1; i >= 0; i--) {
            var row = rows[i];
            if (row[Store.S_DURATION] > 0 && unsure(row) && waits(row, all, true, now)
                    && (seenIn(all, row[Store.S_START]) == null || fast(row, now))) {
                return true;
            }
        }
        return false;
    }

    //! The row scored with Garmin's exact average: the window [avg, avg], as an answer's window
    //! is scored (Confirm.applied), never by tier arithmetic.
    function scored(row as Array<Number>, avg as Number, maxHr as Number, schema as Schema) as Array<Number> {
        var result = row.slice(0, null);
        var range = Classifier.hrRangeIn(session(row), maxHr, avg, avg, schema);
        result[Store.S_LOW] = range[0];
        result[Store.S_EST] = range[0];
        result[Store.S_HIGH] = range[1];
        result[Store.S_HR_SOURCE] = Store.HR_API;
        result[Store.S_FLAGS] = row[Store.S_FLAGS] & ~Store.FLAG_TENTATIVE;
        return result;
    }

    //! `row` with Garmin's average applied, if there is one: the last step of every path that
    //! writes a row (decided 5 Dec: it beats a hand answer).
    function apply(row as Array<Number>, all as Array<Array<Number>>, maxHr as Number, schema as Schema) as Array<Number> {
        var avg = averageIn(all, row[Store.S_START]);
        return avg > 0 && maxHr > 0 ? scored(row, avg, maxHr, schema) : row;
    }

    //! The row's session as Classifier takes it, with no heart rate set.
    function session(row as Array<Number>) as SessionSummary {
        var duration = row[Store.S_DURATION];
        var distance = row[Store.S_DISTANCE];
        var sport = row[Store.S_SPORT];
        return new SessionSummary(row[Store.S_START], duration, duration, null,
            distance >= 0 ? distance.toFloat() : null, sport >= 0 ? sport : null);
    }

    //! Whether the row could still change: a band across a tier line, or no heart rate at all.
    function unsure(row as Array<Number>) as Boolean {
        return (row[Store.S_FLAGS] & Store.FLAG_TENTATIVE) != 0 || row[Store.S_HR_SOURCE] == Store.HR_NONE;
    }

    //! KEY_API_GLANCE from the rows: how many unsure sessions wait, and whether the key expired.
    //! Removed without a key, so the glance draws as before.
    function updateGlance(rows as Array<Array<Number>>) as Void {
        var k = key();
        if (k == null) {
            if (Store.get(Store.KEY_API_GLANCE) != null) {
                Store.remove(Store.KEY_API_GLANCE);
            }
            return;
        }
        var expiredNow = sync(k)[K_EXPIRED] != 0;
        var all = seen();
        var now = Clock.now().value();
        var count = 0;
        for (var i = 0; i < rows.size(); i++) {
            if (unsure(rows[i]) && waits(rows[i], all, !expiredNow, now)) {
                count++;
            }
        }
        Store.put(Store.KEY_API_GLANCE, [count, expiredNow ? 1 : 0] as Array<Storage.ValueType>);
    }
}
