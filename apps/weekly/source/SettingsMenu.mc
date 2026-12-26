import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! What can be set on the watch: the goals, the alerts, the key guide's code and the version
//! (weekly-app). The last row of both the days' and the nights' lists opens it.
class SettingsMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Settings"});
        addItem(new WatchUi.MenuItem("Points goal", points(), :points, null));
        addItem(new WatchUi.MenuItem("Sleep goal", sleep(), :sleep, null));
        // Not on a watch that can't show any (#022).
        if (Alert.can()) {
            addItem(new WatchUi.ToggleMenuItem("Alerts", {:enabled => "On", :disabled => "Off"}, :alerts, Alert.on(), null));
        }
        addItem(new WatchUi.MenuItem("Key guide", "Show the QR code", :guide, null));
        addItem(new WatchUi.MenuItem("Version", Build.shown(), :version, null));
    }

    //! The row that opens it.
    static function row() as WatchUi.MenuItem {
        return new WatchUi.MenuItem("Settings", Alert.can() ? "Goals, alerts" : "Goals", :settings, null);
    }

    static function open(screen as WeekScreen) as Void {
        WatchUi.pushView(new SettingsMenu(), new SettingsInput(screen), WatchUi.SLIDE_LEFT);
    }

    //! Back from a goal: the rows as they are now.
    public function onShow() as Void {
        var item = getItem(findItemById(:points));
        if (item != null) {
            item.setSubLabel(points());
        }
        item = getItem(findItemById(:sleep));
        if (item != null) {
            item.setSubLabel(sleep());
        }
    }

    private function points() as String {
        return Data.goal() + " points";
    }

    private function sleep() as String {
        var goal = Data.sleepGoal();
        return goal > 0 ? goal + " points" : "Off";
    }
}

class SettingsInput extends WatchUi.Menu2InputDelegate {

    private var _screen as WeekScreen;

    public function initialize(screen as WeekScreen) {
        Menu2InputDelegate.initialize();
        _screen = screen;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :sleep) {
            WatchUi.pushView(new GoalMenu(Goals.SLEEP, Data.sleepGoal()), new GoalInput(_screen, Goals.SLEEP), WatchUi.SLIDE_LEFT);
        } else if (id == :points) {
            WatchUi.pushView(new GoalMenu(Goals.POINTS, Data.goal()), new GoalInput(_screen, Goals.POINTS), WatchUi.SLIDE_LEFT);
        } else if (id == :alerts) {
            // The phone settings' own switch. Off, each alert is still marked as told, so turning
            // them on again brings no old ones (Alert.tell).
            Application.Properties.setValue(Alert.SWITCH, (item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (id == :guide) {
            var code = new KeyScreen(null);
            WatchUi.pushView(code, new KeyInput(code), WatchUi.SLIDE_LEFT);
        }
    }
}
