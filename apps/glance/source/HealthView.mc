import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! Settings → Health (ROADMAP #032 part B): whether the app is keeping up, in plain words, for
//! the people who have no logs and no PC. Read-only, drawn from the health counters (Journal.mc)
//! and the session rows; it never reads the activity history itself.
module HealthText {

    //! As tools/quality_report.py, for the VA5.
    const GLANCE_LIMIT = 65536;
    const BACKGROUND_LIMIT = 65536;
    const TRIGGERS = ["activity", "scheduled", "app opened", "steps"] as Array<String>;

    //! [label, sublabel] pairs for the screen. `appLimit` is the app's own memory limit, 0 when
    //! unknown.
    function items(values as Array<Number>, now as Number, unknownWeek as Number, toCheck as Number,
                   appLimit as Number) as Array<Array<String>> {
        var killed = values[Health.H_KILLED];
        var fails = values[Health.H_STORE_FAILS];
        var problems = killed > 0 ? count(killed, "killed wake", "killed wakes") : "";
        if (fails > 0) {
            problems += (killed > 0 ? " and " : "") + count(fails, "save failure", "save failures");
        }
        if (values[Health.H_HISTORY] > Rebuild.MAX_HISTORY_WALK) {
            // The walk stopped before the newest activities (history-walk-cap).
            problems += (problems.length() > 0 ? " and " : "") + "history too long";
        }
        if (problems.length() == 0) {
            problems = "None";
        }
        return [
            ["Updated", updated(values, now)],
            ["Waiting", values[Health.H_WAITING] > 0 ? count(values[Health.H_WAITING], "activity", "activities") : "None"],
            ["Unknown", unknownWeek.format("%d") + " this week, " + values[Health.H_ABANDONS].format("%d") + " given up"],
            ["To check", toCheck > 0 ? count(toCheck, "session", "sessions") : "None"],
            ["Problems", problems],
            ["App memory", memory(values[Health.H_APP_PEAK], appLimit)],
            ["Glance memory", memory(values[Health.H_GLANCE_PEAK], GLANCE_LIMIT)],
            ["Background memory", memory(values[Health.H_BG_PEAK], BACKGROUND_LIMIT)],
            // Last, so whatever is read out from the screen says which build it was (#046).
            ["Version", Version.VERSION]
        ] as Array<Array<String>>;
    }

    //! "12 min ago (activity)": when the last rebuild wake ran, and what woke it.
    function updated(values as Array<Number>, now as Number) as String {
        var last = values[Health.H_LAST_WAKE];
        if (last <= 0) {
            return "Never";
        }
        var trigger = values[Health.H_TRIGGER];
        return ago(now - last) + (trigger >= 0 && trigger < TRIGGERS.size() ? " (" + TRIGGERS[trigger] + ")" : "");
    }

    function ago(seconds as Number) as String {
        if (seconds < 60) {
            return "Just now";
        }
        if (seconds < 3600) {
            return (seconds / 60).format("%d") + " min ago";
        }
        if (seconds < 2 * 86400) {
            return (seconds / 3600).format("%d") + " h ago";
        }
        return (seconds / 86400).format("%d") + " days ago";
    }

    //! "45% of 64 KB", or "Not measured yet".
    function memory(bytes as Number, limit as Number) as String {
        if (bytes <= 0) {
            return "Not measured yet";
        }
        if (limit <= 0) {
            return (bytes / 1024).format("%d") + " KB";
        }
        return (bytes * 100 / limit).format("%d") + "% of " + (limit / 1024).format("%d") + " KB";
    }

    function count(n as Number, one as String, many as String) as String {
        return n.format("%d") + " " + (n == 1 ? one : many);
    }

    //! Sessions this week with no heart rate that could raise their day: the ones shown as "+?".
    function unknownThisWeek(rows as Array<Array<Number>>, weekStart as Number, schema as Schema) as Number {
        var n = 0;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i];
            if (row[Store.S_HR_SOURCE] == Store.HR_NONE && row[Store.S_HIGH] > row[Store.S_LOW]
                    && Week.sessionDay(row, schema) >= weekStart) {
                n++;
            }
        }
        return n;
    }
}

//! The app's peak memory, for the health counters, recorded as its heavier screens open. The
//! counters are reloaded first: a background wake may have saved newer ones since this process
//! read them, and saving a stale copy would undo them.
function recordAppPeak() as Void {
    try {
        Health._values = null;
        if (Health.atLeast(Health.H_APP_PEAK, System.getSystemStats().usedMemory)) {
            Health.save();
        }
    } catch (e) {
        // A missed peak is only a missed reading.
    }
}

class HealthMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Health"});
        Health._values = null;
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var weekStart = Week.weekStart(Clock.today().value(), schema);
        var toCheck = 0;
        try {
            toCheck = new Checks().pending().size();
        } catch (e) {
            toCheck = 0;
        }
        var items = HealthText.items(Health.values(), Clock.now().value(),
            HealthText.unknownThisWeek(Store.sessions(), weekStart, schema), toCheck,
            System.getSystemStats().totalMemory);
        for (var i = 0; i < items.size(); i++) {
            addItem(new WatchUi.MenuItem(items[i][0], items[i][1], i, null));
        }
    }
}

//! Nothing on the screen does anything when picked.
class HealthDelegate extends WatchUi.Menu2InputDelegate {

    public function initialize() {
        Menu2InputDelegate.initialize();
    }

    public function onSelect(item as MenuItem) as Void {
    }
}
