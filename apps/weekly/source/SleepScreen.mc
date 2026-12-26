import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The sleep week, a swipe up from the points: the estimated total against the goal, a column a
//! night, and when it was last updated. Tap for the nights. It never says the goal is reached,
//! since the scores are estimates.
class SleepScreen extends WatchUi.View {

    //! The score the dashed line marks, and the grey of the line at 100.
    const PAR = 75;
    const LINE = 0x555555;

    var week as WeekScreen;
    var today as Number = 0;
    var rows as Array = [] as Array;
    //! [this week, last week], as are targets, goals and starts.
    var scores as Array<Array<Number> > = [] as Array<Array<Number> >;
    var targets as Array<Number> = [] as Array<Number>;
    var goals as Array<Number> = [] as Array<Number>;
    var starts as Array<Number> = [] as Array<Number>;
    private var _loads as Number = -1;

    public function initialize(screen as WeekScreen) {
        View.initialize();
        week = screen;
        load();
    }

    function load() as Void {
        _loads = week.loads;
        today = Nights.today();
        rows = Data.list(Nights.KEY_ROWS);
        var kept = Nights.keepGoals(today);
        goals = [kept[1], kept[2]] as Array<Number>;
        starts = [kept[0], kept[0] - 7] as Array<Number>;
        targets = [] as Array<Number>;
        scores = [] as Array<Array<Number> >;
        for (var age = 0; age < 2; age++) {
            targets.add(SleepScore.target(rows, starts[age]));
            scores.add(SleepScore.scores(rows, starts[age], targets[age]));
        }
    }

    public function onShow() as Void {
        load();
    }

    //! What to say about a day with no score.
    function gap(day as Number) as String {
        if (Nights.on(rows, day) != null) {
            return "Too few nights for a target";
        }
        return SleepScore.settled(rows, day, Data.number(Nights.KEY_ASKED, 0)) ? "No sleep recorded" : "Waiting for Garmin";
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        if (_loads != week.loads) {
            load();
        }
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var total = SleepScore.total(scores[0]);
        Page.ring(dc, total < goals[0] ? total : goals[0], goals[0], Palette.MANUAL);
        var full = Page.head(dc, "Sleep", total, Graphics.COLOR_WHITE, "of " + goals[0].format("%d") + " points", Palette.DIM);
        columns(dc, Page.foot(dc), full);
        Page.status(dc, status(), !week.syncing() && Data.needsKeyOrPhone(asked()));
        Page.hints(dc, 2);
    }

    private function asked() as Number {
        return Data.number(Nights.KEY_ASKED, 0);
    }

    function status() as String {
        return week.syncing() ? "Updating..." : Data.statusOf(asked());
    }

    private function columns(dc as Graphics.Dc, base as Number, full as Number) as Void {
        var width = Page.columnWidth(dc);
        for (var i = 0; i < Page.COLUMNS; i++) {
            var day = starts[0] + i;
            Page.letter(dc, i, base, nightName(day), day == today);
            var score = scores[0][i];
            if (score > 0) {
                dc.setColor(Palette.MANUAL, Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(Page.columnX(dc, i), base - full * score / 100, width, full * score / 100, 3);
            } else if (day <= today) {
                Page.empty(dc, i, base);
            }
        }
        scale(dc, base, full);
    }

    //! A thin line at the most a night can score, and a dashed one over the bars at a good one.
    private function scale(dc as Graphics.Dc, base as Number, full as Number) as Void {
        var from = Page.columnX(dc, 0) - 4;
        var to = Page.columnX(dc, Page.COLUMNS - 1) + Page.columnWidth(dc) + 4;
        dc.setColor(LINE, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(from, base - full, to - from, 1);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        for (var x = from; x < to; x += 9) {
            dc.fillRectangle(x, base - full * PAR / 100, 5, 1);
        }
    }
}

//! "Sat", for a day as Nights numbers them.
function nightName(day as Number) as String {
    return Gregorian.utcInfo(new Time.Moment(day * 86400), Time.FORMAT_MEDIUM).day_of_week as String;
}

class SleepInput extends WatchUi.BehaviorDelegate {

    private var _screen as SleepScreen;

    public function initialize(screen as SleepScreen) {
        BehaviorDelegate.initialize();
        _screen = screen;
    }

    public function onSelect() as Boolean {
        _screen.load();
        WatchUi.pushView(new NightsMenu(_screen), new NightsInput(_screen), WatchUi.SLIDE_LEFT);
        return true;
    }

    public function onMenu() as Boolean {
        return onSelect();
    }

    //! Swipe down: back to the points.
    public function onPreviousPage() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }

    public function onNextPage() as Boolean {
        return true;
    }
}

//! Update now, this week's nights, newest first, then last week's total and nights, then the
//! settings.
class NightsMenu extends WatchUi.Menu2 {

    public function initialize(screen as SleepScreen) {
        Menu2.initialize({:title => "Sleep"});
        addItem(new WatchUi.MenuItem("Update now", screen.status(), :update, null));
        for (var age = 0; age < 2; age++) {
            if (age == 1) {
                addItem(new WatchUi.MenuItem("Last week: about " + SleepScore.total(screen.scores[1]),
                    "of " + screen.goals[1] + " points", :week, null));
            }
            for (var i = 6; i >= 0; i--) {
                var day = screen.starts[age] + i;
                if (day > screen.today) {
                    continue;
                }
                var score = screen.scores[age][i];
                var row = Nights.on(screen.rows, day);
                addItem(new WatchUi.MenuItem(nightName(day) + (score >= 0 ? ": about " + score : ": no score"),
                    row != null && score >= 0 ? clock(row[Nights.N_BED] / 60) + ", " + length(row) : screen.gap(day),
                    row != null && score >= 0 ? day : :gap, null));
            }
        }
        addItem(SettingsMenu.row());
    }

    //! Minutes as N_BED counts them, as "23:15".
    static function clock(minutes as Number) as String {
        return (minutes / 60 % 24).format("%02d") + ":" + (minutes % 60).format("%02d");
    }

    static function length(row as Array<Number>) as String {
        var minutes = SleepScore.minutes(row);
        return minutes / 60 + " h " + (minutes % 60).format("%02d");
    }
}

class NightsInput extends WatchUi.Menu2InputDelegate {

    private var _screen as SleepScreen;

    public function initialize(screen as SleepScreen) {
        Menu2InputDelegate.initialize();
        _screen = screen;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var day = item.getId();
        if (day == :update) {
            _screen.week.sync();
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
            return;
        }
        if (day == :settings) {
            SettingsMenu.open(_screen.week, true);
            return;
        }
        var row = day instanceof Number ? Nights.on(_screen.rows, day) : null;
        if (row != null) {
            var target = _screen.targets[row[Nights.N_DAY] >= _screen.starts[0] ? 0 : 1];
            WatchUi.pushView(new NightView(row, target), new WatchUi.BehaviorDelegate(), WatchUi.SLIDE_LEFT);
        }
    }
}

//! One night: its estimate and what each part was rated.
class NightView extends WatchUi.View {

    private var _row as Array<Number>;
    private var _target as Number;

    public function initialize(row as Array<Number>, target as Number) {
        View.initialize();
        _row = row;
        _target = target;
    }

    static function word(part as Number, rating as Number) as String {
        if (rating == SleepScore.NEEDS_IMPROVEMENT) {
            return "Improve";
        }
        if (part == SleepScore.R_REM || part == SleepScore.R_DEEP) {
            return rating == SleepScore.EXCELLENT ? "Good" : "Fair";
        }
        return rating == SleepScore.EXCELLENT ? "Excellent" : "Good";
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var side = Page.side(dc);
        var middle = Graphics.TEXT_JUSTIFY_VCENTER;
        var tiny = Graphics.FONT_XTINY;
        var rated = SleepScore.ratings(_row, _target);
        var left = (dc.getWidth() - side) / 2 + side * 13 / 100;
        var right = (dc.getWidth() + side) / 2 - side * 13 / 100;
        Page.line(dc, 15, [Graphics.FONT_SMALL, Graphics.FONT_TINY, tiny] as Array<Graphics.FontDefinition>,
            nightName(_row[Nights.N_DAY]) + ", about " + SleepScore.estimate(_row, _target), Graphics.COLOR_WHITE);

        var noRem = rated[SleepScore.R_REM] < 0;
        var figures = [NightsMenu.clock(_row[Nights.N_BED] / 60), NightsMenu.length(_row),
            noRem ? "" : "REM " + SleepScore.percent(_row, Nights.N_REM) + "%",
            noRem ? "" : "Deep " + SleepScore.percent(_row, Nights.N_DEEP) + "%"] as Array<String>;
        for (var i = 0; i < (noRem ? 2 : 4); i++) {
            var y = Page.y(dc, 31 + i * 13);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, left, y, tiny, figures[i], Graphics.TEXT_JUSTIFY_LEFT | middle);
            dc.setColor(rated[i] == SleepScore.EXCELLENT ? Palette.GOAL_TODAY
                : (rated[i] == SleepScore.GOOD ? Palette.TODAY : Palette.PENDING), Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, right, y, tiny, word(i, rated[i]), Graphics.TEXT_JUSTIFY_RIGHT | middle);
        }
        if (noRem) {
            Page.line(dc, 62, [tiny] as Array<Graphics.FontDefinition>, "No REM recorded,\nso a rougher estimate", Palette.DIM);
        }
        Page.line(dc, 84, [tiny] as Array<Graphics.FontDefinition>, "Bed target " + NightsMenu.clock(_target), Palette.DIM);
    }
}
