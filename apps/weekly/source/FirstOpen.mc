import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

//! The first open asks once for the two goals and which alerts to show, before the week or the key
//! guide's code (weekly-app). As the glance app's own (first-open-prompt): each question replaces the
//! one before it, Back keeps what was picked and asks no more, and the settings change it all later.
//! The goals are pickers, not the settings' lists: a list that opens in the middle has its title
//! scrolled away, and here nothing before it says which goal it is.
module FirstOpen {

    //! Asks if it hasn't yet, over the screen on show. Marked first, so a crash or the watch closing
    //! the app can't bring the questions back. Returns whether it asks.
    function start(screen as WeekScreen) as Boolean {
        if (Data.number(Data.KEY_PROMPTED, 0) == 1 || !Data.put(Data.KEY_PROMPTED, 1)) {
            return false;
        }
        // Before the sync that this opening starts can answer.
        var used = Data.number(Data.KEY_SYNCED, 0) != 0;
        var goal = Data.goal();
        WatchUi.pushView(picker(Goals.EXERCISE, opening(Goals.EXERCISE, goal, used)), new FirstGoalInput(screen, Goals.EXERCISE, goal, used), WatchUi.SLIDE_LEFT);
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

    function picker(which as Array<String or Number or Boolean>, open as Number) as WatchUi.Picker {
        var range = new NumberRange(which[Goals.FIRST] as Number, which[Goals.LAST] as Number, which[Goals.STEP] as Number,
            (which[Goals.CAN_BE_OFF] as Boolean) ? "Off" : null);
        return new WatchUi.Picker({
            :title => new WatchUi.Text({
                :text => which[Goals.TITLE] as String,
                :font => Graphics.FONT_SMALL,
                :color => Graphics.COLOR_WHITE,
                :locX => WatchUi.LAYOUT_HALIGN_CENTER,
                :locY => WatchUi.LAYOUT_VALIGN_BOTTOM
            }),
            :pattern => [new GoalFactory(range)],
            :defaults => [range.indexOf(open)]
        });
    }
}

class GoalFactory extends WatchUi.PickerFactory {

    private var _range as NumberRange;

    public function initialize(range as NumberRange) {
        PickerFactory.initialize();
        _range = range;
    }

    public function getSize() as Number {
        return _range.size();
    }

    public function getValue(index as Number) as Object? {
        return _range.valueAt(index);
    }

    public function getDrawable(index as Number, isSelected as Boolean) as Drawable? {
        return new GoalValue(_range.label(_range.valueAt(index)));
    }
}

//! A picker's value in the largest font that fits its column (the glance app's PickerValue): on some
//! watches an OK column leaves too little room for the first. "Off" has no number font.
class GoalValue extends WatchUi.Drawable {

    private var _text as String;

    public function initialize(text as String) {
        Drawable.initialize({});
        _text = text;
    }

    public function draw(dc as Graphics.Dc) as Void {
        var fonts = [Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD, Graphics.FONT_LARGE, Graphics.FONT_MEDIUM,
            Graphics.FONT_SMALL] as Array<Graphics.FontDefinition>;
        var i = _text.equals("Off") ? 2 : 0;
        while (i < fonts.size() - 1 && (dc.getTextWidthInPixels(_text, fonts[i]) > dc.getWidth()
                || dc.getFontHeight(fonts[i]) > dc.getHeight())) {
            i++;
        }
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2, fonts[i], _text, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

class FirstGoalInput extends WatchUi.PickerDelegate {

    private var _screen as WeekScreen;
    private var _which as Array<String or Number or Boolean>;
    private var _goal as Number;
    private var _used as Boolean;

    //! `goal` as it was when the picker opened, `used` whether Garmin's figures had come before the questions.
    public function initialize(screen as WeekScreen, which as Array<String or Number or Boolean>, goal as Number, used as Boolean) {
        PickerDelegate.initialize();
        _screen = screen;
        _which = which;
        _goal = goal;
        _used = used;
    }

    public function onAccept(values as Array) as Boolean {
        var exercise = _which[Goals.KEY].equals(Goals.EXERCISE[Goals.KEY]);
        var value = values[0] as Number;
        if (FirstOpen.changes(FirstOpen.opening(_which, _goal, _used), _goal, exercise ? Data.goal() : Data.sleepGoal(), value)) {
            Goals.save(_screen, _which[Goals.KEY] as String, value);
        }
        if (exercise) {
            var goal = Data.sleepGoal();
            WatchUi.switchToView(FirstOpen.picker(Goals.SLEEP, FirstOpen.opening(Goals.SLEEP, goal, _used)),
                new FirstGoalInput(_screen, Goals.SLEEP, goal, _used), WatchUi.SLIDE_LEFT);
        } else if (Alert.can()) {
            WatchUi.switchToView(new FirstAlertMenu(), new FirstAlertInput(), WatchUi.SLIDE_LEFT);
        } else {
            WatchUi.popView(WatchUi.SLIDE_LEFT);
        }
        return true;
    }

    public function onCancel() as Boolean {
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
