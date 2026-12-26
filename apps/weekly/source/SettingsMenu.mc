import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! What can be set on the watch: the goals, the alerts, the key guide's code and the version
//! (weekly-app). The last row of both the days' and the nights' lists opens it.
class SettingsMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Settings"});
        addItem(new WatchUi.MenuItem("Exercise goal", points(), :points, null));
        addItem(new WatchUi.MenuItem("Sleep goal", sleep(), :sleep, null));
        // Not on a watch that can't show any (#022).
        if (Alert.can()) {
            addItem(alertRow(Alert.EXERCISE));
            addItem(alertRow(Alert.SLEEP));
        }
        addItem(new WatchUi.MenuItem("Key guide", "Show the QR code", :guide, null));
        addItem(new WatchUi.MenuItem("Version", Build.shown(), :version, null));
    }

    //! The switch of `which` alerts, the phone settings' own (flip()).
    static function alertRow(which as String) as WatchUi.ToggleMenuItem {
        return new WatchUi.ToggleMenuItem(which.equals(Alert.SLEEP) ? "Sleep alerts" : "Exercise alerts",
            {:enabled => "On", :disabled => "Off"}, which, Alert.on(which), null);
    }

    //! Saves a switch the user has just turned. Off, each alert is still marked as told, so turning
    //! them on again brings no old ones (Alert.tell).
    static function flip(item as WatchUi.ToggleMenuItem) as Void {
        Application.Properties.setValue(item.getId() as String, item.isEnabled());
    }

    //! The row that opens it.
    static function row() as WatchUi.MenuItem {
        return new WatchUi.MenuItem("Settings", Alert.can() ? "Goals, alerts" : "Goals", :settings, null);
    }

    //! `sleep` when the nights' list opens it, which goes away with the sleep goal.
    static function open(screen as WeekScreen, sleep as Boolean) as Void {
        WatchUi.pushView(new SettingsMenu(), new SettingsInput(screen, sleep), WatchUi.SLIDE_LEFT);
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
    private var _sleep as Boolean;

    public function initialize(screen as WeekScreen, sleep as Boolean) {
        Menu2InputDelegate.initialize();
        _screen = screen;
        _sleep = sleep;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :sleep) {
            WatchUi.pushView(new GoalMenu(Goals.SLEEP, Data.sleepGoal(), null), new GoalInput(_screen, Goals.SLEEP, _sleep), WatchUi.SLIDE_LEFT);
        } else if (id == :points) {
            WatchUi.pushView(new GoalMenu(Goals.EXERCISE, Data.goal(), null), new GoalInput(_screen, Goals.EXERCISE, false), WatchUi.SLIDE_LEFT);
        } else if (item instanceof WatchUi.ToggleMenuItem) {
            SettingsMenu.flip(item);
        } else if (id == :guide) {
            var code = new KeyScreen(null);
            WatchUi.pushView(code, new KeyInput(code), WatchUi.SLIDE_LEFT);
        }
    }
}
