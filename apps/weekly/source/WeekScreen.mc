import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The week: a ring towards the goal, the total, a column a day, and when it was last updated.
//! Swipe down for last week, up for sleep once it has a goal, tap for the days.
class WeekScreen extends WatchUi.View {

    const BLOCK = 50;
    const COLUMN_BLOCKS = 6;
    const COLUMN_W = 22;
    const COLUMN_GAP = 12;

    //! 0 for this week, 1 for last week.
    var age as Number = 0;
    var start as Number = 0;
    var days as Array<Array<Number> > = [] as Array<Array<Number> >;
    //! Goes up with each load, so the sleep screen on top knows its figures are old.
    var loads as Number = 0;
    //! The activities the days' rows point into, as they were when the days were scored.
    var acts as Array = [] as Array;
    private var _sync as Sync? = null;
    //! Whether something changed while Garmin was being asked, so it's asked once more after.
    private var _again as Boolean = false;

    public function initialize() {
        View.initialize();
        load();
    }

    public function onShow() as Void {
        load();
    }

    function load() as Void {
        start = Tally.weekStart(Time.today().value(), Tally.schema()) - age * 7 * Tally.DAY;
        acts = Data.list(Data.KEY_ACTS);
        days = Tally.week(start);
        SleepScore.update();
        loads++;
        WatchUi.requestUpdate();
    }

    function syncing() as Boolean {
        return _sync != null;
    }

    //! Asks Garmin now, or again once the sync that's running ends.
    function sync() as Void {
        if (_sync != null) {
            _again = true;
            return;
        }
        var sync = new Sync(method(:synced));
        _sync = sync;
        try {
            sync.begin();
        } catch (e) {
            _sync = null;
            Data.log("SYNCFAIL," + e.getErrorMessage());
        }
        WatchUi.requestUpdate();
    }

    //! "points" comes part way, once they're saved and before the nights are asked for.
    function synced(what as String) as Void {
        if (what.equals("points")) {
            load();
            return;
        }
        _sync = null;
        if (Data.sleepGoal() > 0) {
            logNights();
        }
        load();
        if (_again) {
            _again = false;
            sync();
        }
    }

    //! NIGHTS,<bedtime target>,<this week's estimates>, to compare with the programme's.
    private function logNights() as Void {
        var rows = Data.list(Nights.KEY_ROWS);
        var week = Nights.week(Nights.today());
        var target = SleepScore.target(rows, week);
        var scores = SleepScore.scores(rows, week, target);
        var line = "NIGHTS," + target;
        for (var i = 0; i < scores.size(); i++) {
            line += "," + scores[i];
        }
        Data.log(line);
    }

    function status() as String {
        return _sync != null ? "Updating..." : Data.status();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var tiny = Graphics.FONT_XTINY;
        var total = Tally.total(days);
        var goal = Data.goal();
        var reached = total >= goal;
        var r = w / 2 - Marks.RING_PEN / 2 - 4;

        dc.setPenWidth(Marks.RING_PEN);
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, h / 2, r);
        Marks.arc(dc, cx, h / 2, r, 0, total, goal, reached ? Palette.GOAL : Palette.WEEK);
        dc.setPenWidth(1);

        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, cx, h * 12 / 100, tiny, age == 0 ? "This week" : "Last week", center);
        var numberY = h * 25 / 100;
        dc.setColor(reached ? Palette.SECOND_LAP : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, cx, numberY, Graphics.FONT_NUMBER_MEDIUM, total.format("%d"), center);
        var lineY = numberY + dc.getFontHeight(Graphics.FONT_NUMBER_MEDIUM) / 2 + dc.getFontHeight(tiny) / 3;
        dc.setColor(reached ? Palette.SECOND_LAP : Palette.DIM, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, cx, lineY, tiny, (reached ? "goal reached, " : "of ") + goal.format("%d") + " points", center);

        var base = h * 67 / 100;
        columns(dc, cx, base, base - lineY - dc.getFontHeight(tiny) / 2 - 4);

        var warn = _sync == null && Data.needsUser();
        dc.setColor(warn ? Palette.PENDING : Palette.DIM, Graphics.COLOR_TRANSPARENT);
        // High enough for the longest status to stay inside the ring.
        Draw.text(dc, cx, h * 80 / 100, tiny, status(), center);
    }

    private function columns(dc as Graphics.Dc, cx as Number, base as Number, full as Number) as Void {
        var pitch = full / COLUMN_BLOCKS;
        var today = Time.today().value();
        var x = cx - (7 * COLUMN_W + 6 * COLUMN_GAP) / 2;
        for (var i = 0; i < 7; i++) {
            var day = start + i * Tally.DAY;
            var isToday = day == today;
            dc.setColor(isToday ? Graphics.COLOR_WHITE : Palette.DIM, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, x + COLUMN_W / 2, base + 2, Graphics.FONT_XTINY, dayName(day).substring(0, 1) as String,
                Graphics.TEXT_JUSTIFY_CENTER);
            if (isToday) {
                dc.fillRectangle(x + 4, base + 2 + dc.getFontHeight(Graphics.FONT_XTINY), COLUMN_W - 8, 2);
            }
            var blocks = (days[i][Tally.D_POINTS] + BLOCK - 1) / BLOCK;
            blocks = blocks > COLUMN_BLOCKS ? COLUMN_BLOCKS : blocks;
            if (blocks == 0 && day <= today) {
                dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(x, base - 3, COLUMN_W, 3);
            }
            dc.setColor(colour(days[i][Tally.D_WHAT]), Graphics.COLOR_TRANSPARENT);
            for (var b = 0; b < blocks; b++) {
                dc.fillRoundedRectangle(x, base - (b + 1) * pitch + 2, COLUMN_W, pitch - 2, 3);
            }
            x += COLUMN_W + COLUMN_GAP;
        }
    }

    static function colour(what as Number) as Number {
        if (what == Tally.C_WORKOUT) {
            return Palette.SESSION;
        }
        return what == Tally.C_MANUAL ? Palette.MANUAL : Palette.STEPS;
    }
}

//! "Sat".
function dayName(day as Number) as String {
    return Gregorian.info(new Time.Moment(day + Tally.DAY / 2), Time.FORMAT_MEDIUM).day_of_week as String;
}

class WeekInput extends WatchUi.BehaviorDelegate {

    private var _screen as WeekScreen;

    public function initialize(screen as WeekScreen) {
        BehaviorDelegate.initialize();
        _screen = screen;
    }

    public function onSelect() as Boolean {
        WatchUi.pushView(new DaysMenu(_screen), new DaysInput(_screen), WatchUi.SLIDE_LEFT);
        return true;
    }

    public function onMenu() as Boolean {
        return onSelect();
    }

    //! Swipe down: last week.
    public function onPreviousPage() as Boolean {
        return show(1);
    }

    //! Swipe up: back to this week, then sleep.
    public function onNextPage() as Boolean {
        if (_screen.age == 0 && Data.sleepGoal() > 0) {
            var sleep = new SleepScreen(_screen);
            WatchUi.pushView(sleep, new SleepInput(sleep), WatchUi.SLIDE_UP);
            return true;
        }
        return show(0);
    }

    private function show(age as Number) as Boolean {
        _screen.age = age;
        _screen.load();
        return true;
    }
}
