import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.PersistedContent;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! The Personal API probe (api-heart-rate, 8 Dec): measurements for the robust fetch, run on the
//! watch from a sideloaded build only (tools/apiprobe/apiprobe.jungle), never shipped.
//!   T1 speed: 30 list reads back to back in the app: time, code and size each, any 429.
//!   T2 background: one real wake, then reads until FLOOR bytes are free or MAX_MS passes, the
//!      free memory logged at every step, so the safe reads per wake can be set from it.
//!   T3 date: reads limited to one day (startDate/endDate), to see whether one read finds a
//!      known workout without walking the list.
//! Lines start PROBE1/2/3. The app prints them; the background journals them, printed when the
//! app next opens.
(:background, :glance_only)
module Probe {

    //! Storage: set by the app to make the next temporal wake run T2.
    const KEY_PENDING = "probe2";
    const FLOOR = 8192;
    const MAX_MS = 25000;
    const T1_READS = 30;
    const T2_MAX_READS = 20;
    //! T3's days and list offsets: the 5 Dec run, the day's second entry, today's walk, 3 Dec.
    const T3_DAYS = ["2026-12-05", "2026-12-05", "2026-12-08", "2026-12-03"] as Array<String>;
    const T3_STARTS = [0, 1, 0, 0] as Array<Number>;

    var run as ProbeRun? = null;
    var status as String = "Pick a test";

    function free() as Number {
        return System.getSystemStats().freeMemory;
    }

    function used() as Number {
        return System.getSystemStats().usedMemory;
    }

    //! Starts test `test` (1, 2 or 3); `background` for T2 in the service.
    function start(test as Number, background as Boolean) as Void {
        if (run != null) {
            return;
        }
        var key = ApiState.key();
        if (key == null) {
            log(background, "PROBE" + test + ",nokey");
            finish(background);
            return;
        }
        run = new ProbeRun(test, key, background);
        (run as ProbeRun).begin();
    }

    function log(background as Boolean, line as String) as Void {
        if (background) {
            Journal.diag(line);
        } else {
            System.println(line);
        }
    }

    function finish(background as Boolean) as Void {
        run = null;
        if (background) {
            Store.remove(KEY_PENDING);
            Journal.flush();
            Background.exit(null);
        } else {
            requestUpdate();
        }
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    function requestUpdate() as Void {
        WatchUi.requestUpdate();
    }
}

(:background, :glance_only)
class ProbeRun {

    var test as Number;
    var key as String;
    var background as Boolean;
    var token as String? = null;
    var index as Number = 0;
    var startedMs as Number;
    var sentMs as Number = 0;
    var freeBefore as Number = 0;

    function initialize(t as Number, k as String, bg as Boolean) {
        test = t;
        key = k;
        background = bg;
        startedMs = System.getTimer();
    }

    function log(line as String) as Void {
        Probe.log(background, line);
    }

    function say(text as String) as Void {
        Probe.status = text;
        if (!background) {
            Probe.requestUpdate();
        }
    }

    function begin() as Void {
        var now = Time.now().value();
        log("PROBE" + test + ",begin," + now + "," + Probe.free() + "," + Probe.used()
            + "," + System.getSystemStats().totalMemory + "," + System.getDeviceSettings().phoneConnected);
        token = ApiFetch.token(now);
        if (token != null) {
            next();
            return;
        }
        say("Getting a token");
        sentMs = System.getTimer();
        freeBefore = Probe.free();
        Communications.makeWebRequest(ApiFetch.BASE + ApiFetch.TOKEN_PATH, null, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {"Authorization" => "ApiKey " + key, "Accept" => "*/*"},
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, method(:onToken));
    }

    function onToken(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        var ms = System.getTimer() - sentMs;
        var text = data instanceof String ? data as String : null;
        log("PROBE" + test + ",token," + code + "," + ms + "," + (text != null ? text.length() : -1)
            + "," + freeBefore + "," + Probe.free());
        if (code != 200 || text == null) {
            end("token failed " + code);
            return;
        }
        var value = text;
        if (value.length() >= 2 && (value.substring(0, 1) as String).equals("\"")) {
            value = value.substring(1, value.length() - 1) as String;
        }
        token = value;
        Store.put(Store.KEY_API_TOKEN, [value, Time.now().value() + ApiFetch.TOKEN_LIFE_SEC] as Array<Storage.ValueType>);
        data = null;
        text = null;
        next();
    }

    //! The next read, or the end.
    function next() as Void {
        var elapsed = System.getTimer() - startedMs;
        var free = Probe.free();
        var params = null;
        if (test == 1) {
            if (index >= Probe.T1_READS) {
                end("T1 done: " + index + " reads in " + elapsed / 1000 + " s");
                return;
            }
            params = {"start" => index, "limit" => 1};
        } else if (test == 2) {
            if (index >= Probe.T2_MAX_READS || free < Probe.FLOOR || elapsed > Probe.MAX_MS) {
                log("PROBE2,stop," + index + "," + elapsed + "," + free);
                end("T2 done");
                return;
            }
            params = {"start" => index, "limit" => 1};
        } else {
            if (index >= Probe.T3_DAYS.size()) {
                end("T3 done");
                return;
            }
            params = {"start" => Probe.T3_STARTS[index], "limit" => 1,
                "startDate" => Probe.T3_DAYS[index], "endDate" => Probe.T3_DAYS[index]};
        }
        say("T" + test + ": read " + (index + 1));
        freeBefore = free;
        sentMs = System.getTimer();
        Communications.makeWebRequest(ApiFetch.BASE + ApiFetch.SEARCH_PATH, params, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => {"Authorization" => "Bearer " + (token as String), "Accept" => "application/json"},
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, method(:onList));
    }

    function onList(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        var ms = System.getTimer() - sentMs;
        var held = Probe.free();
        var size = -1;
        var begin = null;
        var avg = null;
        if (data instanceof String) {
            size = data.length();
            begin = ApiFetch.numberAfter(data, "beginTimestamp");
            avg = ApiFetch.numberAfter(data, "averageHR");
        }
        data = null;
        var line = "PROBE" + test + "," + index + "," + code + "," + ms + "," + size + ","
            + (begin != null ? (begin / 1000).toString() : "-") + "," + (avg != null ? avg.toString() : "-")
            + "," + freeBefore + "," + held + "," + Probe.free() + "," + (System.getTimer() - startedMs);
        if (test == 3) {
            line += "," + Probe.T3_DAYS[index] + "," + Probe.T3_STARTS[index];
        }
        log(line);
        index++;
        if (code == 429) {
            end("rate limited at read " + index);
            return;
        }
        if (code != 200 && test != 3) {
            end("stopped: code " + code);
            return;
        }
        next();
    }

    function end(text as String) as Void {
        log("PROBE" + test + ",end," + text + "," + Probe.free());
        say(text);
        Probe.finish(background);
    }
}
