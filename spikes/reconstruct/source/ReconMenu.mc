import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The spike's whole user interface: this week's points day by day, and the settings (weekly
//! goal, and the birth date / max HR the shared MaxHr needs). The debug items (manual catch-up,
//! probe, dump) went on 27 Sep 2026: everything they did happens on its own, and the manual
//! probe crashed the app with a watchdog error. #016 is the real app.
//!
//! Opening the app also catches up at once on any session not yet rebuilt, refreshes the week,
//! dumps the background log buffer, and stores the resolved max HR as the background's fallback.
class ReconMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Recon Spike"});
        addItem(new WatchUi.MenuItem("This week", "", "week", null));
        for (var i = 0; i < SPIKE_SETTING_KEYS.size(); i++) {
            addItem(new WatchUi.MenuItem(SPIKE_SETTING_TITLES[i], "", SPIKE_SETTING_KEYS[i], null));
        }
        onOpened();
        refresh();
    }

    //! Runs once per open. The dump is what makes a background-only log recoverable, and the
    //! stored max HR is the background's fallback if it can't read Properties itself.
    //! Nothing here may throw. On 19 Sep 2026 the watch crashed on exactly this path, out of
    //! Storage.setValue inside setMaxHr, which took the app down at launch — and the dump above
    //! is how a background-only log gets recovered at all, so losing it loses wear days (Q12).
    private function onOpened() as Void {
        try {
            SpikeLog.dump();
        } catch (e) {
            System.println("STOREFAIL," + Time.now().value() + ",dump");
        }
        try {
            // The same path as a background wake, so a session is counted as soon as the app
            // opens instead of at the next hourly wake. At most one bounded chunk.
            Reconstruct.wake(Reconstruct.TRIGGER_CATCHUP, false);
        } catch (e) {
            System.println("STOREFAIL," + Time.now().value() + ",catchup");
        }
        try {
            var maxHr = MaxHr.current(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID));
            if (maxHr > 0 && !SpikeStore.setMaxHr(maxHr)) {
                System.println("STOREFAIL," + Time.now().value() + ",maxhr");
            }
        } catch (e) {
            System.println("STOREFAIL," + Time.now().value() + ",maxhr_read");
        }
    }

    public function refresh() as Void {
        setSublabel("week", weekSublabel());
        for (var i = 0; i < SPIKE_SETTING_KEYS.size(); i++) {
            setSublabel(SPIKE_SETTING_KEYS[i], spikeSublabel(SPIKE_SETTING_KEYS[i]));
        }
        WatchUi.requestUpdate();
    }

    //! Menu2.findItemById returns the item's index, not the item.
    private function setSublabel(id as String, text as String) as Void {
        var index = findItemById(id);
        if (index < 0) {
            return;
        }
        var item = getItem(index);
        if (item != null) {
            item.setSubLabel(text);
        }
    }
}

class ReconMenuDelegate extends WatchUi.Menu2InputDelegate {

    private var _menu as ReconMenu;

    public function initialize(menu as ReconMenu) {
        Menu2InputDelegate.initialize();
        _menu = menu;
    }

    public function onSelect(item as MenuItem) as Void {
        var id = item.getId() as String;
        if (id.equals("week")) {
            WatchUi.pushView(new ReconWeekView(), new ReconWeekDelegate(), WatchUi.SLIDE_LEFT);
            return;
        }
        openSpikePicker(id, item.getLabel(), _menu);
    }
}

//! "150 / 600 pts" for the menu, from the same numbers the glance shows.
function weekSublabel() as String {
    var week = SpikeStore.week();
    var total = week != null ? week[SpikeStore.W_TOTAL] : 0;
    var goal = Properties.getValue("weeklyGoal") as Number?;
    return total.format("%d") + " / " + (goal != null ? goal : 600).format("%d") + " pts";
}

//! This week, one line per day so far: its points and what earned them — steps, or a rebuilt
//! workout (D-027: the better of the two counts, never both). A workout whose heart rate
//! couldn't be rebuilt shows "?", never 0.
class ReconWeekView extends WatchUi.View {

    public function initialize() {
        View.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var font = Graphics.FONT_XTINY;
        var lineHeight = dc.getFontHeight(font) + 2;
        var x = dc.getWidth() / 2;
        var y = dc.getHeight() / 6;
        var justify = Graphics.TEXT_JUSTIFY_CENTER;

        var week = SpikeStore.week();
        var days = SpikeStore.get("weekDays") as Array<Number>?;
        if (week == null || days == null || days.size() < 21) {
            dc.drawText(x, dc.getHeight() / 2, font, "Nothing yet - check back
in an hour",
                justify | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        dc.drawText(x, y, Graphics.FONT_SMALL, "This week  " + weekSublabel(), justify);
        y += dc.getFontHeight(Graphics.FONT_SMALL) + 4;

        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var weekStart = week[SpikeStore.W_WEEK_START];
        var today = Time.today().value();
        for (var i = 0; i < 7; i++) {
            var dayStart = weekStart + i * 86400;
            if (dayStart > today) {
                break;
            }
            var steps = days[i];
            if (dayStart == today) {
                var live = ActivityMonitor.getInfo().steps;
                if (live != null) {
                    steps = live;
                }
            }
            var workout = days[7 + i];
            var unknown = days[14 + i];
            var stepPoints = Classifier.stepPoints(steps, schema);
            var points = Classifier.dayPoints(stepPoints, workout);
            var why = workout > stepPoints ? "workout" : thousands(steps) + " steps";
            var name = Gregorian.info(new Time.Moment(dayStart), Time.FORMAT_MEDIUM).day_of_week as String;
            var line = name + "  " + points.format("%d") + (unknown > 0 ? "+?" : "") + "  " + why;
            dc.drawText(x, y, font, line, justify);
            y += lineHeight;
        }
    }
}

class ReconWeekDelegate extends WatchUi.BehaviorDelegate {

    public function initialize() {
        BehaviorDelegate.initialize();
    }

    public function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}

//! 41230 -> "41,230".
function thousands(n as Number) as String {
    if (n < 1000) {
        return n.format("%d");
    }
    return thousands(n / 1000) + "," + (n % 1000).format("%03d");
}
