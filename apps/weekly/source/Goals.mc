import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! The two weekly goals as lists on the watch, so neither needs the phone (#022). They write the
//! phone settings' own properties.
module Goals {

    //! [property, title, first, last, step, where the list opens with none set, whether it can be off].
    const EXERCISE = ["weeklyGoal", "Exercise goal", 50, 2100, 50, Data.DEFAULT_GOAL, false] as Array<String or Number or Boolean>;
    //! The programme moves the sleep goal by tens. Off leaves sleep out of the app.
    const SLEEP = ["sleepGoal", "Sleep goal", 100, 700, 10, 450, true] as Array<String or Number or Boolean>;

    enum {
        KEY,
        TITLE,
        FIRST,
        LAST,
        STEP,
        USUAL,
        CAN_BE_OFF
    }

    //! The entry nearest to `goal`, 0 for none set.
    function nearest(which as Array<String or Number or Boolean>, goal as Number) as Number {
        var first = which[FIRST] as Number;
        var last = which[LAST] as Number;
        var step = which[STEP] as Number;
        goal = goal == 0 ? which[USUAL] as Number : goal;
        goal = goal < first ? first : (goal > last ? last : goal);
        return first + (goal - first + step / 2) / step * step;
    }

    //! Its place in the list.
    function indexOf(which as Array<String or Number or Boolean>, goal as Number) as Number {
        return (nearest(which, goal) - (which[FIRST] as Number)) / (which[STEP] as Number) + ((which[CAN_BE_OFF] as Boolean) ? 1 : 0);
    }

    //! Saves a goal as one from the phone (WeeklyApp.onSettingsChanged): score, show it and ask Garmin.
    function save(screen as WeekScreen, key as String, value as Number) as Void {
        Application.Properties.setValue(key, value);
        // A goal this reaches is known already, so no alert for it later (ManualInput).
        var days = Tally.update();
        Alert.check(days, days, true);
        screen.load();
        screen.sync();
    }
}

class GoalMenu extends WatchUi.Menu2 {

    //! `label` goes under every entry: opened in the middle, the list has its title scrolled away.
    public function initialize(which as Array<String or Number or Boolean>, goal as Number, label as String?) {
        Menu2.initialize({:title => which[Goals.TITLE] as String});
        if (which[Goals.CAN_BE_OFF] as Boolean) {
            addItem(new WatchUi.MenuItem("Off", "No sleep score", 0, null));
        }
        for (var at = which[Goals.FIRST] as Number; at <= (which[Goals.LAST] as Number); at += which[Goals.STEP] as Number) {
            addItem(new WatchUi.MenuItem(at + " points", label, at, null));
        }
        setFocus(Goals.indexOf(which, goal));
    }
}

class GoalInput extends WatchUi.Menu2InputDelegate {

    private var _screen as WeekScreen;
    private var _key as String;
    private var _sleep as Boolean;

    //! `sleep` when the sleep page lies under the list.
    public function initialize(screen as WeekScreen, which as Array<String or Number or Boolean>, sleep as Boolean) {
        Menu2InputDelegate.initialize();
        _screen = screen;
        _key = which[Goals.KEY] as String;
        _sleep = sleep;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        Goals.save(_screen, _key, item.getId() as Number);
        if (_sleep && Data.sleepGoal() == 0) {
            // Without a goal there's no sleep page: back past it, the nights' list and Settings.
            for (var i = 0; i < 3; i++) {
                WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
            }
        }
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
