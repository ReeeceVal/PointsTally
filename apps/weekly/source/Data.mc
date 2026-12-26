import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;

//! What the app keeps in Storage (weekly-app). Garmin's facts are stored, never points, so a new
//! max heart rate or rule scores everything again by itself.
(:background, :glance)
module Data {

    //! The activities of this week and last, as A_* rows, oldest first.
    const KEY_ACTS = "acts";
    //! [last week's start, then 14 days' steps], -1 where Garmin gave none.
    const KEY_STEPS = "steps";
    //! [day start, points] per manual entry, one a day.
    const KEY_MANUAL = "manual";
    //! The glance's figures, in G_*: it loads no rule code.
    const KEY_GLANCE = "glance";
    //! The glance's sleep figures: [the week's start as in G_WEEK, its estimated total].
    const KEY_SLEEP = "sleep";
    //! When both the activities and the steps last came.
    const KEY_SYNCED = "synced";
    //! [token, expiry, the key's hash].
    const KEY_TOKEN = "token";
    //! [the hash of a key Garmin refused, when].
    const KEY_REFUSED = "refused";
    //! Where the next background sync goes on in Garmin's list, when one stopped part way.
    const KEY_NEXT = "next";
    //! 1 when the last sync got no steps from Garmin.
    const KEY_NO_STEPS = "nosteps";
    //! The week the goal alert went out for.
    const KEY_GOAL_WEEK = "goalweek";
    //! The last lines for the log, printed when the app opens.
    const KEY_LOG = "log";
    const LOG_LINES = 40;
    //! The last ALERT lines, apart from the log: its half-hourly lines would push them out in a day.
    //! tools/alert_report.py reads them.
    const KEY_ALERT_LOG = "alertlog";
    //! Today's step points already told: [the day, points].
    const KEY_TOLD = "told";
    //! The day whose night was last told (Nights.today).
    const KEY_SLEPT = "slept";
    //! 1 once the first open has asked its questions (FirstOpen).
    const KEY_PROMPTED = "prompted";

    //! The Storage layout. Another one, from an older build, is cleared;
    //! settings, the key among them, stay.
    const KEY_LAYOUT = "layout";
    const LAYOUT = 1;

    enum {
        A_START,
        A_ELAPSED,    // seconds, pauses included
        A_TIMER,      // seconds the timer ran
        A_DISTANCE,   // metres
        A_SPORT,      // Activity.SPORT_* where a speed rule needs it, else -1
        A_AVG,        // Garmin's average heart rate, or -1
        A_NAME
    }

    enum {
        G_WEEK,
        G_TOTAL,
        G_TODAY,      // today's share of the total
        G_DAY,        // the day "today" was
        G_GUESS       // the part of the total that rests on estimates (Estimate)
    }

    const DEFAULT_GOAL = 600;

    //! Whether Storage had to be cleared of another layout.
    function prepare() as Boolean {
        if (number(KEY_LAYOUT, 0) == LAYOUT) {
            return false;
        }
        Storage.clearValues();
        put(KEY_LAYOUT, LAYOUT);
        return true;
    }

    //! Never throws: a full Storage must not end a sync or a screen.
    function put(key as String, value as Storage.ValueType) as Boolean {
        try {
            Storage.setValue(key, value);
            return true;
        } catch (e) {
            return false;
        }
    }

    function number(key as String, missing as Number) as Number {
        var value = Storage.getValue(key);
        return value instanceof Number ? value : missing;
    }

    function list(key as String) as Array {
        var value = Storage.getValue(key);
        return value instanceof Array ? value as Array : [] as Array;
    }

    function goal() as Number {
        var value = null;
        try {
            value = Properties.getValue("weeklyGoal");
        } catch (e) {
        }
        return value instanceof Number && value > 0 ? value : DEFAULT_GOAL;
    }

    //! The weekly sleep goal, 0 when sleep isn't used.
    function sleepGoal() as Number {
        var value = null;
        try {
            value = Properties.getValue("sleepGoal");
        } catch (e) {
        }
        return value instanceof Number && value > 0 ? value : 0;
    }

    //! The user's key, without spaces or line ends round it, or null. Never logged or shown.
    function key() as String? {
        var value = null;
        try {
            value = Properties.getValue("apiKey");
        } catch (e) {
        }
        if (!(value instanceof String)) {
            return null;
        }
        var from = 0;
        var to = value.length();
        while (from < to && blank(value.substring(from, from + 1) as String)) {
            from++;
        }
        while (to > from && blank(value.substring(to - 1, to) as String)) {
            to--;
        }
        return to > from ? value.substring(from, to) as String : null;
    }

    function blank(c as String) as Boolean {
        return c.equals(" ") || c.equals("\n") || c.equals("\r") || c.equals("\t");
    }

    //! Whether Garmin refused the key set now. A new key starts clean.
    function refused() as Boolean {
        var k = key();
        var value = list(KEY_REFUSED);
        return k != null && value.size() == 2 && k.hashCode() == (value[0] as Number);
    }

    //! What the glance and the week screen say under the points: what's wrong and needs the
    //! user, else how old the figures are.
    function status() as String {
        if (key() != null && !refused() && number(KEY_SYNCED, 0) != 0 && number(KEY_NO_STEPS, 0) == 1) {
            return "No steps received";
        }
        return statusOf(number(KEY_SYNCED, 0));
    }

    //! What the user has to fix before the figures can be right, in words, or null.
    function problem() as String? {
        return key() == null || refused() || number(KEY_SYNCED, 0) == 0 || number(KEY_NO_STEPS, 0) == 1 ? status() : null;
    }

    //! status() for figures that last came at `synced`, 0 for never.
    function statusOf(synced as Number) as String {
        if (key() == null) {
            return "No Garmin key";
        }
        if (refused()) {
            return "Key not accepted";
        }
        var phone = System.getDeviceSettings().phoneConnected;
        if (synced == 0) {
            return phone ? "Not updated yet" : "Connect your phone";
        }
        var age = Time.now().value() - synced;
        return (!phone && age >= 3600 ? "No phone, " : "Updated ") + ago(age);
    }

    //! Whether status() needs something of the user, so it's drawn as a warning.
    function needsUser() as Boolean {
        return number(KEY_NO_STEPS, 0) == 1 || needsKeyOrPhone(number(KEY_SYNCED, 0));
    }

    //! needsUser() for figures that last came at `synced`.
    function needsKeyOrPhone(synced as Number) as Boolean {
        var age = Time.now().value() - synced;
        return key() == null || refused() || age >= 86400 || (!System.getDeviceSettings().phoneConnected && age >= 3600);
    }

    function ago(seconds as Number) as String {
        if (seconds < 60) {
            return "just now";
        }
        if (seconds < 3600) {
            return (seconds / 60).format("%d") + " min ago";
        }
        if (seconds < 86400) {
            return (seconds / 3600).format("%d") + " h ago";
        }
        return (seconds / 86400).format("%d") + " d ago";
    }

    //! Keeps the last LOG_LINES lines. A wake that ends as the one before did says nothing new,
    //! so a day without the phone doesn't push the rest out.
    function log(line as String) as Void {
        put(KEY_LOG, logged(list(KEY_LOG), Time.now().value(), line) as Array<Storage.ValueType>);
    }

    //! Keeps an ALERT line: what an alert said, an estimate, or Garmin's answer to one.
    //!
    //!   ALERT,workout,<start>,<timer s>,<metres>,<sport>,<samples>,<their sum>,<bpm used>,<points>
    //!   ALERT,workout,<none|known>,<start>
    //!   ALERT,garmin,<start>,<Garmin's bpm>,<elapsed s>,<points>,<bpm estimated>,<points estimated>
    //!   ALERT,gone,<start>
    //!   ALERT,steps,<steps>,<tier's points>
    //!   ALERT,<sent|off|open|fail>,<goal|steps|points|less|sleep>,<points, or the sleep goal>,<free bytes>
    function alert(line as String) as Void {
        var lines = list(KEY_ALERT_LOG);
        lines.add(Time.now().value() + ",ALERT," + line);
        put(KEY_ALERT_LOG, (lines.size() > LOG_LINES ? lines.slice(lines.size() - LOG_LINES, null) : lines) as Array<Storage.ValueType>);
    }

    function logged(lines as Array, now as Number, line as String) as Array {
        if (lines.size() > 0 && line.find("SYNC,wake,no") == 0) {
            var last = lines[lines.size() - 1] as String;
            var comma = last.find(",") as Number;
            // Up to the outcome: the figures after it differ each time.
            if ((last.substring(comma + 1, last.length()) as String).find(line.substring(0, 17) as String) == 0) {
                return lines;
            }
        }
        lines.add(now + "," + line);
        return lines.size() > LOG_LINES ? lines.slice(lines.size() - LOG_LINES, null) as Array : lines;
    }
}
