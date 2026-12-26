import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.PersistedContent;
import Toybox.System;
import Toybox.Time;

//! Garmin's Personal API, through the phone, with the user's own key: a token (kept for a day),
//! the daily steps of this week and last in one request, then the activities, newest first, one
//! a request, since one is 2-4 KB of text and Garmin can't trim it.
//!
//! The app reads the whole list, which also drops an activity deleted from Garmin Connect. A
//! background wake stops at the first activity it already has, and after BACKGROUND_READS
//! leaves the rest for the next wake (Data.KEY_NEXT).
//!
//! Last, and only with a sleep goal set, the nights (Nights): the open app asks for a week at a
//! time, a background wake for one missing night at a time. They never hold up the points.
//!
//!   SLEEP,<app|wake>,<code>,<first day>,<last day>,<nights read>,<free bytes>
//!   SYNC,<app|wake>,<ok|step that failed>,<code>,<activities read>,<rows kept>,<free bytes>
(:background)
class Sync {

    const BASE = "https://personal.connectapi.garmin.com";
    const TOKEN_PATH = "/personalapitoken-service/personal-api/personal-api-key/token";
    const STEPS_PATH = "/usersummary-service/stats/steps/daily/";
    const LIST_PATH = "/activitylist-service/activities/search/activities";
    const SLEEP_PATH = "/sleep-service/sleep/dailySleepSummariesByDate";
    const BACKGROUND_NIGHTS = 3;
    //! The token lasts 24 h; renewed an hour early.
    const TOKEN_SEC = 23 * 3600;
    const BACKGROUND_READS = 4;
    const APP_READS = 100;
    //! Activities one sync steps over because their replies can't be read.
    const MOST_SKIPPED = 3;
    //! The system ends a background run at 30 s, and with it whatever wasn't saved.
    const BACKGROUND_MS = 14000;
    //! What a background read needs free: the largest reply (4.4 KB) and the work around it.
    const ROOM = 9000;
    //! A refused key is tried again by the background only this often.
    const REFUSED_SEC = 12 * 3600;

    //! Called as the sync ends, or null in the background, which exits instead.
    private var _done as Method?;
    private var _key as String = "";
    private var _token as String = "";
    private var _from as Number = 0;
    private var _today as Number = 0;
    private var _offset as Number = 0;
    private var _resumed as Boolean = false;
    private var _reads as Number = 0;
    private var _skipped as Number = 0;
    //! Whether Garmin answered the steps request without steps, not just a lost connection.
    private var _noSteps as Boolean = false;
    private var _began as Number = 0;
    //! Whether this sync has asked for a new token already.
    private var _renewed as Boolean = false;
    private var _rows as Array = [] as Array;
    private var _steps as Array = [] as Array;
    //! The nights: today, the next day to ask for, the days in the request that's out, how many
    //! days a request holds, and how many requests came back.
    private var _tonight as Number = 0;
    private var _night as Number = 0;
    private var _asked as Array<Number> = [0, 0] as Array<Number>;
    private var _span as Number = 7;
    private var _nightReads as Number = 0;

    public function initialize(done as Method?) {
        _done = done;
    }

    public function begin() as Void {
        var key = Data.key();
        var phone = System.getDeviceSettings().phoneConnected;
        if (key == null || !phone) {
            finish(key == null ? "nokey" : "nophone", 0);
            return;
        }
        if (_done == null && Data.refused()
                && Time.now().value() - (Data.list(Data.KEY_REFUSED)[1] as Number) < REFUSED_SEC) {
            finish("refused", 0);
            return;
        }
        _key = key;
        _began = System.getTimer();
        _today = Time.today().value();
        _from = Tally.weekStart(_today, Tally.schema()) - 7 * Tally.DAY;
        resume();
        var stored = Data.list(Data.KEY_TOKEN);
        if (stored.size() == 3 && stored[2] == key.hashCode() && (stored[1] as Number) > Time.now().value()) {
            _token = stored[0] as String;
            askSteps();
            return;
        }
        askToken();
    }

    //! A background sync goes on where the last one stopped; the app reads the whole list.
    private function resume() as Void {
        _offset = _done == null ? Data.number(Data.KEY_NEXT, 0) : 0;
        _resumed = _offset > 0;
        _skipped = 0;
    }

    private function askToken() as Void {
        _renewed = true;
        Communications.makeWebRequest(BASE + TOKEN_PATH, null, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {"Authorization" => "ApiKey " + _key, "Accept" => "*/*"},
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, method(:onToken));
    }

    //! Whether the token request's answer blames the key. A replaced key got 404 on the watch
    //! (24 Dec), not 401. 408 and 429 pass by themselves.
    static function refuses(code as Number) as Boolean {
        return code >= 400 && code < 500 && code != 408 && code != 429;
    }

    public function onToken(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        if (refuses(code)) {
            Data.put(Data.KEY_REFUSED, [_key.hashCode(), Time.now().value()] as Array<Storage.ValueType>);
        }
        if (code != 200 || !(data instanceof String) || data.length() == 0) {
            finish("token", code);
            return;
        }
        var token = data;
        if ((token.substring(0, 1) as String).equals("\"")) {
            token = token.substring(1, token.length() - 1) as String;
        }
        _token = token;
        Application.Storage.deleteValue(Data.KEY_REFUSED);
        Data.put(Data.KEY_TOKEN, [token, Time.now().value() + TOKEN_SEC, _key.hashCode()] as Array<Storage.ValueType>);
        askSteps();
    }

    private function get(path as String, params as Dictionary?, callback as Method(code as Number,
            data as Dictionary or String or PersistedContent.Iterator or Null) as Void) as Void {
        Communications.makeWebRequest(BASE + path, params as Dictionary<Object, Object>?, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => {"Authorization" => "Bearer " + _token, "Accept" => "application/json"},
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, callback);
    }

    private function askSteps() as Void {
        get(STEPS_PATH + Tally.dayKey(_from) + "/" + Tally.dayKey(_today), null, method(:onSteps));
    }

    public function onSteps(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        // Steps that don't come mustn't cost the workouts, but the screens say so.
        if (code == 401) {
            usable(code, data, "steps");
            return;
        }
        try {
            if (code != 200 || !(data instanceof String)) {
                throw new Lang.InvalidValueException("" + code);
            }
            var days = [] as Array<String>;
            for (var i = 0; i < 14; i++) {
                days.add(Tally.dayKey(_from + i * Tally.DAY));
            }
            _steps = [_from] as Array;
            _steps.addAll(Reply.steps(data as String, days) as Array<Object?>);
        } catch (e) {
            _steps = [] as Array;
            _noSteps = code == 200 || refuses(code);
            var start = data instanceof String ? data.substring(0, data.length() < 80 ? data.length() : 80) : "";
            Data.log("STEPS," + e.getErrorMessage() + "," + start);
        }
        if (_steps.size() > 0 || _noSteps) {
            Data.put(Data.KEY_NO_STEPS, _noSteps ? 1 : 0);
        }
        askActivity();
    }

    private function askActivity() as Void {
        if (_done == null && _reads > 0 && (System.getSystemStats().freeMemory < ROOM
                || System.getTimer() - _began > BACKGROUND_MS)) {
            save(false);
            finish("later", 0);
            return;
        }
        // From the day before, for a workout that ran past the week's first midnight.
        get(LIST_PATH, {"startDate" => Tally.dayKey(_from - Tally.DAY), "endDate" => Tally.dayKey(_today),
            "start" => _offset, "limit" => 1}, method(:onActivity));
    }

    public function onActivity(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        if (_skipped < MOST_SKIPPED && tooLarge(code)) {
            skip("" + code);
            return;
        }
        if (!usable(code, data, "list")) {
            return;
        }
        var row = null as Array?;
        try {
            row = Reply.activity(data as String);
        } catch (e) {
            if (_skipped < MOST_SKIPPED) {
                skip(e.getErrorMessage());
                return;
            }
            save(false);
            finish("listread", code);
            return;
        }
        data = null;
        _reads++;
        var known = row != null && _done == null && !_resumed && holds(Data.list(Data.KEY_ACTS), row[Data.A_START] as Number);
        if (row != null) {
            _rows.add(row);
            _offset++;
        }
        if (row == null || known) {
            save(true);
            pointsDone();
        } else if (_done != null && _reads >= APP_READS) {
            // More than two weeks should hold: up to date as far as it goes.
            save(false);
            pointsDone();
        } else if (_done == null && _reads >= BACKGROUND_READS) {
            save(false);
            finish("more", code);
        } else {
            askActivity();
        }
    }

    static function tooLarge(code as Number) as Boolean {
        return code == Communications.NETWORK_RESPONSE_TOO_LARGE || code == Communications.NETWORK_RESPONSE_OUT_OF_MEMORY;
    }

    //! Steps over one activity that can't be read, so it doesn't hold back those behind it.
    private function skip(why as String?) as Void {
        Data.log("SKIP," + _offset + "," + why);
        _skipped++;
        _offset++;
        askActivity();
    }

    //! The points are stored and up to date; now the nights.
    private function pointsDone() as Void {
        Data.put(Data.KEY_SYNCED, Time.now().value());
        _rows = [] as Array;
        _steps = [] as Array;
        var done = _done;
        if (done != null) {
            done.invoke("points");
        }
        beginNights();
    }

    //! Whether a reply can be read; if not the sync ends, keeping what came before it.
    private function usable(code as Number, data as Object?, step as String) as Boolean {
        if (code == 200 && data instanceof String) {
            return true;
        }
        if (renews(code)) {
            return false;
        }
        save(false);
        finish(step, code);
        return false;
    }

    //! Whether the sync starts over with a new token. The old one stopped working, as when its key
    //! is replaced or deleted; asking at once, a key that no longer works says so in this same sync.
    private function renews(code as Number) as Boolean {
        if (code != 401) {
            return false;
        }
        Application.Storage.deleteValue(Data.KEY_TOKEN);
        if (_renewed) {
            return false;
        }
        _rows = [] as Array;
        _noSteps = false;
        resume();
        askToken();
        return true;
    }

    private function beginNights() as Void {
        if (Data.sleepGoal() == 0) {
            finish("ok", 200);
            return;
        }
        _tonight = Nights.today();
        Nights.keepGoals(_tonight);
        _night = _done != null ? Nights.askFrom(Data.list(Nights.KEY_COVER), _tonight) : 0;
        askNights();
    }

    private function askNights() as Void {
        SleepScore.update();
        var first = null as Number?;
        if (_done != null) {
            first = _night <= _tonight ? _night : null;
        } else {
            first = Nights.nextMissing(Data.list(Nights.KEY_ROWS), Data.list(Nights.KEY_COVER), _night, _tonight,
                System.getClockTime().hour < Nights.REVISED_UNTIL);
        }
        if (first == null) {
            if (Data.list(Nights.KEY_COVER).size() == 2) {
                Data.put(Nights.KEY_ASKED, Time.now().value());
            }
            Alert.night(_done != null);
            finish("ok", 200);
            return;
        }
        if (_done == null && (_nightReads >= BACKGROUND_NIGHTS || System.getSystemStats().freeMemory < ROOM
                || System.getTimer() - _began > BACKGROUND_MS)) {
            finish("ok", 200);
            return;
        }
        var last = _done != null ? first + _span - 1 : first;
        _asked = [first, last < _tonight ? last : _tonight] as Array<Number>;
        get(SLEEP_PATH, {"startDate" => Nights.key(_asked[0]), "endDate" => Nights.key(_asked[1])}, method(:onNights));
    }

    public function onNights(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        if (renews(code)) {
            return;
        }
        if (tooLarge(code) && _asked[1] > _asked[0]) {
            _span = _span > 2 ? 2 : 1;
            askNights();
            return;
        }
        var nights = null as Array?;
        try {
            nights = code == 200 && data instanceof String ? Reply.nights(data) : null;
        } catch (e) {
            Data.log("SLEEPREAD," + (data as String).length() + "," + e.getErrorMessage());
        }
        data = null;
        if (nights == null) {
            finish("sleep", code);
            return;
        }
        var changed = Nights.save(nights, _asked[0], _asked[1], _tonight);
        if (_done != null || changed) {
            Data.log("SLEEP," + (_done != null ? "app" : "wake") + "," + code + "," + Nights.key(_asked[0]) + ","
                + Nights.key(_asked[1]) + "," + nights.size() + "," + System.getSystemStats().freeMemory);
        }
        _nightReads++;
        _night = _asked[1] + 1;
        askNights();
    }

    static function holds(rows as Array, start as Number) as Boolean {
        for (var i = 0; i < rows.size(); i++) {
            if ((rows[i] as Array)[Data.A_START] == start) {
                return true;
            }
        }
        return false;
    }

    //! `old` with `fresh` in place of rows with the same start, in start order, none from before
    //! `from`. With `whole`, `fresh` is Garmin's full list, so a row it lacks was deleted.
    static function merged(old as Array, fresh as Array, from as Number, whole as Boolean) as Array {
        var out = [] as Array;
        for (var pass = 0; pass < 2; pass++) {
            var rows = pass == 0 ? fresh : old;
            for (var i = 0; i < rows.size() && !(pass == 1 && whole); i++) {
                var row = rows[i] as Array;
                var start = row[Data.A_START] as Number;
                if (start < from || holds(out, start)) {
                    continue;
                }
                var at = out.size();
                out.add(row);
                while (at > 0 && ((out[at - 1] as Array)[Data.A_START] as Number) > start) {
                    out[at] = out[at - 1];
                    at--;
                }
                out[at] = row;
            }
        }
        return out;
    }

    //! Stores what came and alerts about points it earned. `complete`: the list was read to its
    //! end, or to an activity the app already had.
    private function save(complete as Boolean) as Void {
        var first = Data.number(Data.KEY_SYNCED, 0) == 0;
        var before = Tally.week(_from + 7 * Tally.DAY);
        var whole = complete && _done != null && _skipped == 0;
        if (_steps.size() > 0) {
            Data.put(Data.KEY_STEPS, _steps as Array<Storage.ValueType>);
        }
        if (_rows.size() > 0 || whole) {
            var rows = merged(Data.list(Data.KEY_ACTS), _rows, _from - Tally.DAY, whole);
            Data.put(Data.KEY_ACTS, rows as Array<Storage.ValueType>);
        }
        // Only a list read from its top with nothing stepped over shows that a workout is gone.
        Estimate.settle(Data.list(Data.KEY_ACTS), complete && _skipped == 0 && !_resumed, Time.now().value());
        if (complete) {
            Data.put(Data.KEY_NEXT, 0);
        } else if (_done == null && _rows.size() > 0) {
            Data.put(Data.KEY_NEXT, _offset);
        }
        var after = Tally.update();
        logWeek(before, after);
        Alert.check(before, after, first || _done != null);
    }

    //! The week's points, then each day's steps, points and what earned them (Tally.C_*), when
    //! any of it changed: every wake's would push out the lines that say something.
    private function logWeek(before as Array<Array<Number> >, after as Array<Array<Number> >) as Void {
        var changed = false;
        var line = "WEEK," + Tally.total(after);
        for (var i = 0; i < after.size(); i++) {
            var day = after[i];
            changed = changed || day[Tally.D_STEPS] != before[i][Tally.D_STEPS]
                || day[Tally.D_POINTS] != before[i][Tally.D_POINTS] || day[Tally.D_WHAT] != before[i][Tally.D_WHAT];
            line += "," + day[Tally.D_STEPS] + ":" + day[Tally.D_POINTS] + ":" + day[Tally.D_WHAT];
        }
        if (changed || _done != null) {
            Data.log(line);
        }
    }

    private function finish(what as String, code as Number) as Void {
        Data.log("SYNC," + (_done != null ? "app" : "wake") + "," + what + "," + code + "," + _reads + ","
                + Data.list(Data.KEY_ACTS).size() + "," + System.getSystemStats().freeMemory);
        var done = _done;
        if (done != null) {
            done.invoke(what);
        } else {
            Background.exit(null);
        }
    }
}
