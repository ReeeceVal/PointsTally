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
        // Before the sync that this opening starts can answer.
        var used = Data.number(Data.KEY_SYNCED, 0) != 0;
        WatchUi.pushView(exercise(Data.goal()), new FirstGoalInput(screen, Goals.EXERCISE, Data.goal(), used), WatchUi.SLIDE_LEFT);
        return true;
    }

    //! Whether to save `value`, picked from a list that opened at `goal`, over the goal as it is `now`.
    //! Leaving the list where it opened must not round a goal typed on the phone, before or meanwhile.
    //! None set is no goal to keep.
    function changes(which as Array<String or Number or Boolean>, goal as Number, now as Number, value as Number) as Boolean {
        return value != Goals.nearest(which, goal) || (goal == 0 && now == 0);
    }

    //! The exercise list. Nothing before it says what the points are for, so each row does.
    function exercise(goal as Number) as GoalMenu {
        return new GoalMenu(Goals.EXERCISE, goal, "Weekly exercise goal");
    }

    //! The sleep list. An app already in use without a sleep goal has sleep off, so it opens there.
    function sleep(goal as Number, used as Boolean) as GoalMenu {
        var menu = new GoalMenu(Goals.SLEEP, goal, "Weekly sleep goal");
        if (goal == 0 && used) {
            menu.setFocus(0);
        }
        return menu;
    }
}

class FirstGoalInput extends WatchUi.Menu2InputDelegate {

    private var _screen as WeekScreen;
    private var _which as Array<String or Number or Boolean>;
    private var _goal as Number;
    private var _used as Boolean;

    //! `goal` is where the list opened, `used` whether Garmin's figures had come before the questions.
    public function initialize(screen as WeekScreen, which as Array<String or Number or Boolean>, goal as Number, used as Boolean) {
        Menu2InputDelegate.initialize();
        _screen = screen;
        _which = which;
        _goal = goal;
        _used = used;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var points = _which[Goals.KEY].equals(Goals.EXERCISE[Goals.KEY]);
        var value = item.getId() as Number;
        if (FirstOpen.changes(_which, _goal, points ? Data.goal() : Data.sleepGoal(), value)) {
            Goals.save(_screen, _which[Goals.KEY] as String, value);
        }
        if (points) {
            var goal = Data.sleepGoal();
            WatchUi.switchToView(FirstOpen.sleep(goal, _used), new FirstGoalInput(_screen, Goals.SLEEP, goal, _used), WatchUi.SLIDE_LEFT);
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
