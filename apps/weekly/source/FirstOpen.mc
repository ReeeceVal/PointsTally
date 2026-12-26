import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! The first open asks once for the two goals and which alerts to show, before the week or the key
//! guide's code (weekly-app). As the glance app's own (first-open-prompt): each question replaces the
//! one before it, Back keeps what was picked and asks no more, and the settings change it all later.
//! The goals have a screen each, not the settings' lists: a list that opens in the middle has its title
//! scrolled away, and here nothing before it says which goal it is.
module FirstOpen {

    //! Where a goal's arrows and Next are, in per cent of the screen's height.
    const UP = 34;
    const DOWN = 66;
    const NEXT = 84;

    //! Asks if it hasn't yet, over the screen on show. Marked first, so a crash or the watch closing
    //! the app can't bring the questions back. Returns whether it asks.
    function start(screen as WeekScreen) as Boolean {
        if (Data.number(Data.KEY_PROMPTED, 0) == 1 || !Data.put(Data.KEY_PROMPTED, 1)) {
            return false;
        }
        var input = new FirstGoalInput(screen, Goals.EXERCISE, Data.goal());
        WatchUi.pushView(input.view(), input, WatchUi.SLIDE_LEFT);
        return true;
    }

    //! On to the sleep goal.
    function askSleepGoal(screen as WeekScreen) as Void {
        var input = new FirstGoalInput(screen, Goals.SLEEP, Data.sleepGoal());
        WatchUi.switchToView(input.view(), input, WatchUi.SLIDE_LEFT);
    }

    //! On to the alerts, or out on a watch that can't show any.
    function askAlerts() as Void {
        if (Alert.can()) {
            WatchUi.switchToView(new FirstAlertMenu(), new FirstAlertInput(), WatchUi.SLIDE_LEFT);
        } else {
            WatchUi.popView(WatchUi.SLIDE_LEFT);
        }
    }

    //! Whether to save `value`, picked from a screen that opened at `goal`, over the goal as it is `now`.
    //! Leaving it there must not round a goal typed on the phone, before or meanwhile.
    //! None set is no goal to keep.
    function changes(which as Array<String or Number or Boolean>, goal as Number, now as Number, value as Number) as Boolean {
        return value != Goals.nearest(which, goal) || (goal == 0 && now == 0);
    }
}

//! A goal to set: its name, the value between two arrows, and Next. Drawn here because the watches' own
//! picker is white on white on MIP screens and cuts the number off on the Venu Sq 2 (26 Dec).
class GoalScreen extends WatchUi.View {

    private var _title as String;
    private var _range as NumberRange;
    private var _index as Number;

    //! Opens on the entry nearest to `goal`, or the usual one with none set.
    public function initialize(which as Array<String or Number or Boolean>, goal as Number) {
        View.initialize();
        _title = which[Goals.TITLE] as String;
        _range = new NumberRange(which[Goals.FIRST] as Number, which[Goals.LAST] as Number, which[Goals.STEP] as Number, null);
        _index = _range.indexOf(Goals.nearest(which, goal));
    }

    function value() as Number {
        return _range.valueAt(_index);
    }

    //! One entry up or down, if there is one.
    function move(by as Number) as Void {
        var index = _index + by;
        if (index >= 0 && index < _range.size()) {
            _index = index;
            WatchUi.requestUpdate();
        }
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        Page.line(dc, 17, [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>, _title, Graphics.COLOR_WHITE);
        arrow(dc, FirstOpen.UP, -1, _index < _range.size() - 1);
        arrow(dc, FirstOpen.DOWN, 1, _index > 0);
        Page.line(dc, 50, [Graphics.FONT_NUMBER_MEDIUM] as Array<Graphics.FontDefinition>, _range.label(value()), Graphics.COLOR_WHITE);
        var small = [Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>;
        if (System.getDeviceSettings().isTouchScreen) {
            var width = Page.scaled(dc, 130);
            var height = dc.getFontHeight(Graphics.FONT_XTINY) + Page.scaled(dc, 12);
            dc.setColor(Palette.WEEK, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle((dc.getWidth() - width) / 2, Page.y(dc, FirstOpen.NEXT) - height / 2, width, height, height / 2);
            Page.line(dc, FirstOpen.NEXT, small, "Next", Graphics.COLOR_WHITE);
        } else {
            Page.line(dc, FirstOpen.NEXT, small, "Press Start", Palette.DIM);
        }
        Page.startMark(dc, 14);
    }

    //! An arrow `per` cent down, pointing up for -1 and down for 1, dim at the end of the values.
    private function arrow(dc as Graphics.Dc, per as Number, way as Number, more as Boolean) as Void {
        var x = dc.getWidth() / 2;
        var y = Page.y(dc, per);
        var wide = Page.scaled(dc, 20);
        var high = Page.scaled(dc, 9);
        dc.setColor(more ? Graphics.COLOR_WHITE : Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[x - wide, y - way * high], [x + wide, y - way * high], [x, y + way * high]] as Array<[Numeric, Numeric]>);
    }
}

//! Up or a tap above the number raises it, and so does a swipe down, which pulls the higher value in;
//! the reverse lowers it. Start or a tap on Next goes on.
class FirstGoalInput extends WatchUi.BehaviorDelegate {

    private var _screen as WeekScreen;
    private var _which as Array<String or Number or Boolean>;
    private var _goal as Number;
    private var _view as GoalScreen;

    //! `goal` as it is when the question opens.
    public function initialize(screen as WeekScreen, which as Array<String or Number or Boolean>, goal as Number) {
        BehaviorDelegate.initialize();
        _screen = screen;
        _which = which;
        _goal = goal;
        _view = new GoalScreen(which, goal);
    }

    function view() as GoalScreen {
        return _view;
    }

    public function onPreviousPage() as Boolean {
        _view.move(1);
        return true;
    }

    public function onNextPage() as Boolean {
        _view.move(-1);
        return true;
    }

    //! Not onSelect, which a tap anywhere also is.
    public function onKey(event as WatchUi.KeyEvent) as Boolean {
        if (event.getKey() != WatchUi.KEY_ENTER) {
            return false;
        }
        accept();
        return true;
    }

    public function onTap(event as WatchUi.ClickEvent) as Boolean {
        tapped(event.getCoordinates()[1] * 100 / System.getDeviceSettings().screenHeight);
        return true;
    }

    //! A tap `per` cent down the screen.
    function tapped(per as Number) as Void {
        if (per >= (FirstOpen.DOWN + FirstOpen.NEXT) / 2) {
            accept();
        } else if (per >= 50) {
            _view.move(-1);
        } else {
            _view.move(1);
        }
    }

    function accept() as Void {
        var exercise = _which[Goals.KEY].equals(Goals.EXERCISE[Goals.KEY]);
        var value = _view.value();
        if (FirstOpen.changes(_which, _goal, exercise ? Data.goal() : Data.sleepGoal(), value)) {
            Goals.save(_screen, _which[Goals.KEY] as String, value);
        }
        if (!exercise) {
            FirstOpen.askAlerts();
        } else if (Data.sleepGoal() > 0) {
            FirstOpen.askSleepGoal(_screen);
        } else {
            WatchUi.switchToView(new SleepMenu(), new SleepMenuInput(_screen), WatchUi.SLIDE_LEFT);
        }
    }

    public function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}

//! Whether to use the sleep score, asked while there's no sleep goal: on the goal's own screen Off
//! would be 36 taps below the usual goal.
class SleepMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Track sleep?"});
        addItem(new WatchUi.MenuItem("Yes", null, :yes, null));
        addItem(new WatchUi.MenuItem("No", null, :no, null));
        // An app already in use has sleep off, so leaving it there changes nothing.
        if (Data.number(Data.KEY_SYNCED, 0) != 0) {
            setFocus(1);
        }
    }
}

class SleepMenuInput extends WatchUi.Menu2InputDelegate {

    private var _screen as WeekScreen;

    public function initialize(screen as WeekScreen) {
        Menu2InputDelegate.initialize();
        _screen = screen;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        if (item.getId() == :yes) {
            FirstOpen.askSleepGoal(_screen);
            return;
        }
        // Unless one came from the phone meanwhile, there's none to clear.
        if (Data.sleepGoal() > 0) {
            Goals.save(_screen, Goals.SLEEP[Goals.KEY] as String, 0);
        }
        FirstOpen.askAlerts();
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
