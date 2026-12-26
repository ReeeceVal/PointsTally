import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! The first open asks once for the two goals and which alerts to show, before the week or the key
//! guide's code (weekly-app). As the glance app's own (first-open-prompt): each question replaces the
//! one before it, Back keeps what was picked and asks no more, and the settings change it all later.
module FirstOpen {

    //! Asks if it hasn't yet, over the screen on show. Marked first, so a crash or the watch closing
    //! the app can't bring the questions back. Returns whether it asks.
    function start(screen as WeekScreen) as Boolean {
        if (Data.number(Data.KEY_PROMPTED, 0) == 1 || !Data.put(Data.KEY_PROMPTED, 1)) {
            return false;
        }
        WatchUi.pushView(new GoalMenu(Goals.EXERCISE, Data.goal()), new FirstGoalInput(screen, Goals.EXERCISE), WatchUi.SLIDE_LEFT);
        return true;
    }

    //! Whether picking `value` changes `goal`. The list opens on the entry nearest to a goal typed on
    //! the phone, and leaving it there must not round that goal. None set is no goal to keep.
    function changes(which as Array<String or Number or Boolean>, goal as Number, value as Number) as Boolean {
        return goal == 0 || value != Goals.nearest(which, goal);
    }
}

class FirstGoalInput extends WatchUi.Menu2InputDelegate {

    private var _screen as WeekScreen;
    private var _which as Array<String or Number or Boolean>;

    public function initialize(screen as WeekScreen, which as Array<String or Number or Boolean>) {
        Menu2InputDelegate.initialize();
        _screen = screen;
        _which = which;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var points = _which[Goals.KEY].equals(Goals.EXERCISE[Goals.KEY]);
        var value = item.getId() as Number;
        if (FirstOpen.changes(_which, points ? Data.goal() : Data.sleepGoal(), value)) {
            Goals.save(_screen, _which[Goals.KEY] as String, value);
        }
        if (points) {
            WatchUi.switchToView(new GoalMenu(Goals.SLEEP, Data.sleepGoal()), new FirstGoalInput(_screen, Goals.SLEEP), WatchUi.SLIDE_LEFT);
        } else if (Alert.can()) {
            WatchUi.switchToView(new FirstAlertMenu(), new FirstAlertInput(), WatchUi.SLIDE_LEFT);
        } else {
            WatchUi.popView(WatchUi.SLIDE_LEFT);
        }
    }
}

//! The alert switches as in the settings. Without a sleep goal there are no sleep alerts to ask about.
class FirstAlertMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Alerts"});
        addItem(SettingsMenu.alertRow(Alert.EXERCISE));
        if (Data.sleepGoal() > 0) {
            addItem(SettingsMenu.alertRow(Alert.SLEEP));
        }
        addItem(new WatchUi.MenuItem("Done", null, :done, null));
    }
}

class FirstAlertInput extends WatchUi.Menu2InputDelegate {

    public function initialize() {
        Menu2InputDelegate.initialize();
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        if (item instanceof WatchUi.ToggleMenuItem) {
            SettingsMenu.flip(item);
        } else {
            WatchUi.popView(WatchUi.SLIDE_LEFT);
        }
    }
}
