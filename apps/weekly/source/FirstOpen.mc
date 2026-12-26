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

    //! On to whether to use the sleep score.
    function askSleep(screen as WeekScreen) as Void {
        var menu = new SleepMenu();
        var input = new SleepMenuInput(screen);
        if (System.getDeviceSettings().monkeyVersion[0] < 4) {
            // Connect IQ 3 stops at switching to a menu (weekly-widget).
            WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
            WatchUi.pushView(menu, input, WatchUi.SLIDE_LEFT);
            return;
        }
        WatchUi.switchToView(menu, input, WatchUi.SLIDE_LEFT);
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

    //! What the screen opens on: the goal, also one between the steps (the phone takes any number), or
    //! the usual one with none set.
    function opened(which as Array<String or Number or Boolean>, goal as Number) as Number {
        return goal == 0 ? which[Goals.USUAL] as Number : goal;
    }

    //! The next step above (1) or below (-1) `value`, itself at the end.
    function next(which as Array<String or Number or Boolean>, value as Number, by as Number) as Number {
        var first = which[Goals.FIRST] as Number;
        var last = which[Goals.LAST] as Number;
        var step = which[Goals.STEP] as Number;
        if (by > 0) {
            return value < first ? first : (value >= last ? value : first + ((value - first) / step + 1) * step);
        }
        return value > last ? last : (value <= first ? value : first + (value - first - 1) / step * step);
    }

    //! Whether to save `value`, picked from a screen that opened at `goal`, over the goal as it is `now`.
    //! Leaving it there must not undo a goal typed on the phone meanwhile.
    //! None set is no goal to keep.
    function changes(which as Array<String or Number or Boolean>, goal as Number, now as Number, value as Number) as Boolean {
        return value != opened(which, goal) || (goal == 0 && now == 0);
    }
}

//! A goal to set: its name, the value between two arrows, and Next. Drawn here because the watches' own
//! picker is white on white on MIP screens and cuts the number off on the Venu Sq 2 (26 Dec).
class GoalScreen extends WatchUi.View {

    private var _which as Array<String or Number or Boolean>;
    private var _value as Number;

    public function initialize(which as Array<String or Number or Boolean>, goal as Number) {
        View.initialize();
        _which = which;
        _value = FirstOpen.opened(which, goal);
    }

    function value() as Number {
        return _value;
    }

    //! One step up (1) or down (-1), if there is one.
    function move(by as Number) as Void {
        _value = FirstOpen.next(_which, _value, by);
        WatchUi.requestUpdate();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        Page.line(dc, 17, [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>, _which[Goals.TITLE] as String, Graphics.COLOR_WHITE);
        arrow(dc, FirstOpen.UP, -1, FirstOpen.next(_which, _value, 1) != _value);
        arrow(dc, FirstOpen.DOWN, 1, FirstOpen.next(_which, _value, -1) != _value);
        Page.line(dc, 50, [Graphics.FONT_NUMBER_MEDIUM] as Array<Graphics.FontDefinition>, _value.toString(), Graphics.COLOR_WHITE);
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
            FirstOpen.askSleep(_screen);
        }
    }

    public function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}

//! Whether to use the sleep score, asked while there's no sleep goal: on the goal's own screen Off
//! would be 36 taps below the usual goal.
//! It opens at the top: a list opened on its second row scrolls the question away.
class SleepMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Track sleep?"});
        addItem(new WatchUi.MenuItem("Yes", null, :yes, null));
        addItem(new WatchUi.MenuItem("No", null, :no, null));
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
