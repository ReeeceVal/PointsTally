import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The spike's whole user interface: the last few reconstructed results, the manual probes, and
//! the settings the shared MaxHr needs. Deliberately plain — the spike is a measuring
//! instrument, not a product (#016 is the real glance app).
//!
//! Opening the app also does two jobs that only the foreground can: it dumps the background log
//! buffer (in case println from the background never reached the log file) and it stores the
//! resolved max HR as the background's fallback.
class ReconMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Recon Spike"});
        addItem(new WatchUi.MenuItem("Results", "", "results", null));
        addItem(new WatchUi.MenuItem("Run catch-up now", "reconstruct any new activity", "catchup", null));
        addItem(new WatchUi.MenuItem("Probe HR + steps", "log HRPROBE and STEPS", "probe", null));
        addItem(new WatchUi.MenuItem("Dump log buffer", "", "dump", null));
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
            WeekTally.update();
        } catch (e) {
            System.println("STOREFAIL," + Time.now().value() + ",week");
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
        setSublabel("results", SpikeStore.resultList().size() + " stored");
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
        if (id.equals("results")) {
            WatchUi.pushView(new ReconResultsView(), new ReconResultsDelegate(), WatchUi.SLIDE_LEFT);
            return;
        }
        if (id.equals("catchup")) {
            // The same code path the hourly wake uses, so a manual run and a real wake agree.
            Reconstruct.wake(Reconstruct.TRIGGER_CATCHUP, false);
            _menu.refresh();
            return;
        }
        if (id.equals("probe")) {
            HrHistory.logProbe(HrHistory.SOURCE_SENSOR, Reconstruct.PROBE_SEC);
            HrHistory.logProbe(HrHistory.SOURCE_MONITOR, Reconstruct.PROBE_SEC);
            Steps.log();
            _menu.refresh();
            return;
        }
        if (id.equals("dump")) {
            SpikeLog.dump();
            return;
        }
        openSpikePicker(id, item.getLabel(), _menu);
    }
}

//! The stored results, newest first: what the watch itself thinks each session was worth. The
//! verdict is never read off this screen — it is taken on the PC from all four estimators.
class ReconResultsView extends WatchUi.View {

    public function initialize() {
        View.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var results = SpikeStore.resultList();
        var font = Graphics.FONT_XTINY;
        var lineHeight = dc.getFontHeight(font);
        var x = dc.getWidth() / 2;
        if (results.size() == 0) {
            dc.drawText(x, dc.getHeight() / 2, font, "no sessions yet",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        var y = lineHeight;
        for (var i = results.size() - 1; i >= 0 && y < dc.getHeight() - lineHeight; i--) {
            var row = results[i];
            var when = Gregorian.info(new Time.Moment(row[SpikeStore.R_START] as Number), Time.FORMAT_SHORT);
            var points = row[SpikeStore.R_POINTS] as Number;
            var text = when.day.format("%d") + " " + when.hour.format("%02d") + ":" + when.min.format("%02d") + "  "
                + (points < 0 ? "?" : points.format("%d")) + " pts  "
                + ((row[SpikeStore.R_AVG_HR_X10] as Number) / 10) + " bpm  n="
                + (row[SpikeStore.R_SAMPLES] as Number);
            dc.drawText(x, y, font, text, Graphics.TEXT_JUSTIFY_CENTER);
            y += lineHeight;
        }
    }
}

class ReconResultsDelegate extends WatchUi.BehaviorDelegate {

    public function initialize() {
        BehaviorDelegate.initialize();
    }

    public function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
