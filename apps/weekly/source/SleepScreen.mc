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

    const COLUMN_W = 22;
    const COLUMN_GAP = 12;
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
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var tiny = Graphics.FONT_XTINY;
        var total = SleepScore.total(scores[0]);
        var r = w / 2 - Marks.RING_PEN / 2 - 4;

        dc.setPenWidth(Marks.RING_PEN);
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, h / 2, r);
        if (goals[0] > 0) {
            Marks.arc(dc, cx, h / 2, r, 0, total < goals[0] ? total : goals[0], goals[0], Palette.MANUAL);
        }
        dc.setPenWidth(1);

        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, cx, h * 12 / 100, tiny, "Sleep, about", center);
        var numberY = h * 25 / 100;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, cx, numberY, Graphics.FONT_NUMBER_MEDIUM, total.format("%d"), center);
        var lineY = numberY + dc.getFontHeight(Graphics.FONT_NUMBER_MEDIUM) / 2 + dc.getFontHeight(tiny) / 3;
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, cx, lineY, tiny, "of " + goals[0].format("%d") + " points", center);

        var base = h * 67 / 100;
        columns(dc, cx, base, base - lineY - dc.getFontHeight(tiny) / 2 - 4);

        dc.setColor(!week.syncing() && Data.needsKeyOrPhone(asked()) ? Palette.PENDING : Palette.DIM, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, cx, h * 80 / 100, tiny, status(), center);
    }

    private function asked() as Number {
        return Data.number(Nights.KEY_ASKED, 0);
    }

    function status() as String {
        return week.syncing() ? "Updating..." : Data.statusOf(asked());
    }

    private function columns(dc as Graphics.Dc, cx as Number, base as Number, full as Number) as Void {
        var x = cx - (7 * COLUMN_W + 6 * COLUMN_GAP) / 2;
        for (var i = 0; i < 7; i++) {
            var day = starts[0] + i;
            var isToday = day == today;
            dc.setColor(isToday ? Graphics.COLOR_WHITE : Palette.DIM, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, x + COLUMN_W / 2, base + 2, Graphics.FONT_XTINY, nightName(day).substring(0, 1) as String,
                Graphics.TEXT_JUSTIFY_CENTER);
            if (isToday) {
                dc.fillRectangle(x + 4, base + 2 + dc.getFontHeight(Graphics.FONT_XTINY), COLUMN_W - 8, 2);
            }
            var score = scores[0][i];
            if (score > 0) {
                dc.setColor(Palette.MANUAL, Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(x, base - full * score / 100, COLUMN_W, full * score / 100, 3);
            } else if (day <= today) {
                dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(x, base - 3, COLUMN_W, 3);
            }
            x += COLUMN_W + COLUMN_GAP;
        }
        scale(dc, cx, base, full);
    }

    //! A thin line at the most a night can score, and a dashed one over the bars at a good one.
    private function scale(dc as Graphics.Dc, cx as Number, base as Number, full as Number) as Void {
        var half = (7 * COLUMN_W + 6 * COLUMN_GAP) / 2 + 4;
        dc.setColor(LINE, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(cx - half, base - full, 2 * half, 1);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        for (var x = cx - half; x < cx + half; x += 9) {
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

//! This week's nights, newest first, then last week's total and nights.
class NightsMenu extends WatchUi.Menu2 {

    public function initialize(screen as SleepScreen) {
        Menu2.initialize({:title => "Sleep"});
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
        var w = dc.getWidth();
        var h = dc.getHeight();
        var middle = Graphics.TEXT_JUSTIFY_VCENTER;
        var tiny = Graphics.FONT_XTINY;
        var rated = SleepScore.ratings(_row, _target);
        Draw.text(dc, w / 2, h * 15 / 100, Graphics.FONT_SMALL,
            nightName(_row[Nights.N_DAY]) + ", about " + SleepScore.estimate(_row, _target), Graphics.TEXT_JUSTIFY_CENTER | middle);

        var noRem = rated[SleepScore.R_REM] < 0;
        var figures = [NightsMenu.clock(_row[Nights.N_BED] / 60), NightsMenu.length(_row),
            noRem ? "" : "REM " + SleepScore.percent(_row, Nights.N_REM) + "%",
            noRem ? "" : "Deep " + SleepScore.percent(_row, Nights.N_DEEP) + "%"] as Array<String>;
        for (var i = 0; i < (noRem ? 2 : 4); i++) {
            var y = h * (31 + i * 13) / 100;
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, w * 13 / 100, y, tiny, figures[i], Graphics.TEXT_JUSTIFY_LEFT | middle);
            dc.setColor(rated[i] == SleepScore.EXCELLENT ? Palette.GOAL_TODAY
                : (rated[i] == SleepScore.GOOD ? Palette.TODAY : Palette.PENDING), Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, w * 87 / 100, y, tiny, word(i, rated[i]), Graphics.TEXT_JUSTIFY_RIGHT | middle);
        }
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        if (noRem) {
            Draw.text(dc, w / 2, h * 62 / 100, tiny, "No REM recorded,\nso a rougher estimate", Graphics.TEXT_JUSTIFY_CENTER | middle);
        }
        Draw.text(dc, w / 2, h * 84 / 100, tiny, "Bed target " + NightsMenu.clock(_target), Graphics.TEXT_JUSTIFY_CENTER | middle);
    }
}

//! The goals SleepGoalMenu lists, and where it opens when none is set.
module SleepGoals {
    const FIRST = 300;
    const LAST = 700;
    const STEP = 10;
    const USUAL = 450;

    //! The place in the menu, after Off, of the entry nearest to `goal`.
    function indexOf(goal as Number) as Number {
        goal = goal == 0 ? USUAL : goal;
        goal = goal < FIRST ? FIRST : (goal > LAST ? LAST : goal);
        return (goal - FIRST + STEP / 2) / STEP + 1;
    }
}

//! The weekly sleep goal, which the programme moves by tens. Off leaves sleep out of the app.
class SleepGoalMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Sleep goal"});
        addItem(new WatchUi.MenuItem("Off", null, 0, null));
        for (var goal = SleepGoals.FIRST; goal <= SleepGoals.LAST; goal += SleepGoals.STEP) {
            addItem(new WatchUi.MenuItem(goal + " points", null, goal, null));
        }
        setFocus(SleepGoals.indexOf(Data.sleepGoal()));
    }
}

class SleepGoalInput extends WatchUi.Menu2InputDelegate {

    private var _screen as WeekScreen;

    public function initialize(screen as WeekScreen) {
        Menu2InputDelegate.initialize();
        _screen = screen;
    }

    //! As a goal from the phone (WeeklyApp.onSettingsChanged): show it and ask Garmin.
    public function onSelect(item as WatchUi.MenuItem) as Void {
        Application.Properties.setValue("sleepGoal", item.getId() as Number);
        _screen.load();
        _screen.sync();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
