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
        // Before the sync that this opening starts can answer.
        var used = Data.number(Data.KEY_SYNCED, 0) != 0;
        var input = new FirstGoalInput(screen, Goals.EXERCISE, Data.goal(), used);
        WatchUi.pushView(input.view(), input, WatchUi.SLIDE_LEFT);
        return true;
    }

    //! The entry a goal opens on: the nearest, and with none set the usual one. An app already in use
    //! without a sleep goal has sleep off, so it opens there.
    function opening(which as Array<String or Number or Boolean>, goal as Number, used as Boolean) as Number {
        return goal == 0 && used && (which[Goals.CAN_BE_OFF] as Boolean) ? 0 : Goals.nearest(which, goal);
    }

    //! Whether to save `value`, picked where `opened` was offered, over the goal as it is `now`; it was
    //! `goal` then. Leaving it there must not round a goal typed on the phone, before or meanwhile.
    //! None set is no goal to keep.
    function changes(opened as Number, goal as Number, now as Number, value as Number) as Boolean {
        return value != opened || (goal == 0 && now == 0);
    }
}

//! A goal to set: its name, the value between two arrows, and Next. Drawn here because the watches' own
//! picker is white on white on MIP screens and cuts the number off on the Venu Sq 2 (26 Dec).
class GoalScreen extends WatchUi.View {

    private var _title as String;
    private var _range as NumberRange;
    private var _index as Number;

    public function initialize(which as Array<String or Number or Boolean>, open as Number) {
        View.initialize();
        _title = which[Goals.TITLE] as String;
        _range = new NumberRange(which[Goals.FIRST] as Number, which[Goals.LAST] as Number, which[Goals.STEP] as Number,
            (which[Goals.CAN_BE_OFF] as Boolean) ? "Off" : null);
        _index = _range.indexOf(open);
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
        // No letters in the number fonts.
        var font = value() == 0 ? Graphics.FONT_LARGE : Graphics.FONT_NUMBER_MEDIUM;
        Page.line(dc, 50, [font] as Array<Graphics.FontDefinition>, _range.label(value()), Graphics.COLOR_WHITE);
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
    private var _used as Boolean;
    private var _view as GoalScreen;

    //! `goal` as it was when the question opened, `used` whether Garmin's figures had come before it.
    public function initialize(screen as WeekScreen, which as Array<String or Number or Boolean>, goal as Number, used as Boolean) {
        BehaviorDelegate.initialize();
        _screen = screen;
        _which = which;
        _goal = goal;
        _used = used;
        _view = new GoalScreen(which, FirstOpen.opening(which, goal, used));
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
        if (FirstOpen.changes(FirstOpen.opening(_which, _goal, _used), _goal, exercise ? Data.goal() : Data.sleepGoal(), value)) {
            Goals.save(_screen, _which[Goals.KEY] as String, value);
        }
        if (exercise) {
            var input = new FirstGoalInput(_screen, Goals.SLEEP, Data.sleepGoal(), _used);
            WatchUi.switchToView(input.view(), input, WatchUi.SLIDE_LEFT);
        } else if (Alert.can()) {
            WatchUi.switchToView(new FirstAlertMenu(), new FirstAlertInput(), WatchUi.SLIDE_LEFT);
        } else {
            WatchUi.popView(WatchUi.SLIDE_LEFT);
        }
    }

    public function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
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
