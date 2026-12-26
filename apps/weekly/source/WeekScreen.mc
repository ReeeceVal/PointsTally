import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The week: a ring towards the goal, the total, a column a day, and when it was last updated.
//! Swipe down for last week, up for sleep once it has a goal, tap for the days. This week is the
//! app's home: Back comes here from the other pages, and closes the app from here (#022).
class WeekScreen extends WatchUi.View {

    const BLOCK = 50;
    const COLUMN_BLOCKS = 6;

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
        FirstOpen.start(self);
    }

    function load() as Void {
        start = Tally.weekStart(Time.today().value(), Tally.schema()) - age * 7 * Tally.DAY;
        acts = Tally.activities();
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
        var total = Tally.total(days);
        var goal = Data.goal();
        // Estimates count in the total, but only Garmin's figures reach the goal.
        var reached = Tally.facts(days) >= goal;
        Page.ring(dc, total, goal, reached ? Palette.GOAL : Palette.WEEK);
        var full = Page.head(dc, age == 0 ? "Exercise" : "Last week", total, reached ? Palette.SECOND_LAP : Graphics.COLOR_WHITE,
            (reached ? "goal reached, " : "of ") + goal.format("%d") + " points", reached ? Palette.SECOND_LAP : Palette.DIM);
        columns(dc, Page.foot(dc), full);
        Page.status(dc, status(), _sync == null && Data.needsUser());
        Page.hints(dc, age == 0 ? 1 : 0);
    }

    private function columns(dc as Graphics.Dc, base as Number, full as Number) as Void {
        var pitch = full / COLUMN_BLOCKS;
        var width = Page.columnWidth(dc);
        var today = Time.today().value();
        for (var i = 0; i < Page.COLUMNS; i++) {
            var day = start + i * Tally.DAY;
            var x = Page.columnX(dc, i);
            Page.letter(dc, i, base, dayName(day), day == today);
            var blocks = (days[i][Tally.D_POINTS] + BLOCK - 1) / BLOCK;
            blocks = blocks > COLUMN_BLOCKS ? COLUMN_BLOCKS : blocks;
            if (blocks == 0 && day <= today) {
                Page.empty(dc, i, base);
            }
            dc.setColor(colour(days[i][Tally.D_WHAT]), Graphics.COLOR_TRANSPARENT);
            // Hollow where the points rest on an estimate.
            var solid = days[i][Tally.D_FACTS] / BLOCK;
            for (var b = 0; b < blocks; b++) {
                if (b < solid || days[i][Tally.D_WHAT] != Tally.C_ESTIMATE) {
                    dc.fillRoundedRectangle(x, base - (b + 1) * pitch + 2, width, pitch - 2, 3);
                } else {
                    dc.setPenWidth(2);
                    dc.drawRoundedRectangle(x + 1, base - (b + 1) * pitch + 3, width - 2, pitch - 4, 3);
                    dc.setPenWidth(1);
                }
            }
        }
    }

    static function colour(what as Number) as Number {
        if (what == Tally.C_WORKOUT || what == Tally.C_ESTIMATE) {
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

    //! From last week, back to this one; from this one, out of the app.
    public function onBack() as Boolean {
        return _screen.age != 0 ? show(0) : false;
    }

    private function show(age as Number) as Boolean {
        _screen.age = age;
        _screen.load();
        return true;
    }
}
