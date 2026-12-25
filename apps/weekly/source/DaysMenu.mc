import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

//! Update now, then the week's days, newest first, each with what earned its points, then the
//! goals and the key guide's code. A day opens its manual entry.
class DaysMenu extends WatchUi.Menu2 {

    private var _screen as WeekScreen;

    public function initialize(screen as WeekScreen) {
        Menu2.initialize({:title => screen.age == 0 ? "This week" : "Last week"});
        _screen = screen;
        addItem(new WatchUi.MenuItem("Update now", screen.status(), :update, null));
        var today = Time.today().value();
        for (var i = 6; i >= 0; i--) {
            if (screen.start + i * Tally.DAY <= today) {
                addItem(new WatchUi.MenuItem(title(i), detail(i), i, null));
            }
        }
        addItem(new WatchUi.MenuItem("Points goal", Data.goal() + " points", :points, null));
        addItem(new WatchUi.MenuItem("Sleep goal", sleepGoal(), :sleep, null));
        addItem(new WatchUi.MenuItem("Key guide", "Show the QR code", :guide, null));
        addItem(new WatchUi.MenuItem("Version", Build.shown(), :version, null));
    }

    //! Back from a manual entry or a goal: the rows as they are now.
    public function onShow() as Void {
        var points = getItem(findItemById(:points));
        if (points != null) {
            points.setSubLabel(Data.goal() + " points");
        }
        var sleep = getItem(findItemById(:sleep));
        if (sleep != null) {
            sleep.setSubLabel(sleepGoal());
        }
        for (var i = 0; i < 7; i++) {
            var at = findItemById(i);
            var item = at >= 0 ? getItem(at) : null;
            if (item != null) {
                item.setLabel(title(i));
                item.setSubLabel(detail(i));
            }
        }
    }

    private function sleepGoal() as String {
        var goal = Data.sleepGoal();
        return goal > 0 ? goal + " points" : "Off";
    }

    private function title(i as Number) as String {
        return dayName(_screen.start + i * Tally.DAY) + ": " + _screen.days[i][Tally.D_POINTS] + " points";
    }

    private function detail(i as Number) as String {
        return describe(_screen.days[i], _screen.acts);
    }

    //! "Running, 45 min, 149 bpm", "Estimate, 45 min", "7204 steps", "Added by hand" or "No data yet".
    static function describe(day as Array<Number>, acts as Array) as String {
        var row = day[Tally.D_ROW];
        if (day[Tally.D_WHAT] == Tally.C_WORKOUT && row >= 0 && row < acts.size()) {
            var act = acts[row] as Array;
            var text = (act[Data.A_NAME] as String) + ", " + (act[Data.A_ELAPSED] as Number) / 60 + " min";
            return (act[Data.A_AVG] as Number) > 0 ? text + ", " + (act[Data.A_AVG] as Number) + " bpm" : text;
        }
        if (day[Tally.D_WHAT] == Tally.C_ESTIMATE && row >= 0 && row < acts.size()) {
            return "Estimate, " + ((acts[row] as Array)[Data.A_ELAPSED] as Number) / 60 + " min";
        }
        if (day[Tally.D_WHAT] == Tally.C_MANUAL) {
            return "Added by hand";
        }
        return day[Tally.D_STEPS] >= 0 ? day[Tally.D_STEPS] + " steps" : "No data yet";
    }
}

class DaysInput extends WatchUi.Menu2InputDelegate {

    private var _screen as WeekScreen;

    public function initialize(screen as WeekScreen) {
        Menu2InputDelegate.initialize();
        _screen = screen;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :update) {
            _screen.age = 0;
            _screen.load();
            _screen.sync();
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
        } else if (id == :sleep) {
            WatchUi.pushView(new GoalMenu(Goals.SLEEP, Data.sleepGoal()), new GoalInput(_screen, Goals.SLEEP), WatchUi.SLIDE_LEFT);
        } else if (id == :points) {
            WatchUi.pushView(new GoalMenu(Goals.POINTS, Data.goal()), new GoalInput(_screen, Goals.POINTS), WatchUi.SLIDE_LEFT);
        } else if (id == :guide) {
            var code = new KeyScreen(null);
            WatchUi.pushView(code, new KeyInput(code), WatchUi.SLIDE_LEFT);
        } else if (id instanceof Number) {
            var day = _screen.start + id * Tally.DAY;
            WatchUi.pushView(new ManualMenu(day), new ManualInput(_screen, day), WatchUi.SLIDE_LEFT);
        }
    }
}

//! Points the watch and Garmin can't see, such as a gym check-in: one entry a day.
class ManualMenu extends WatchUi.Menu2 {

    public function initialize(day as Number) {
        Menu2.initialize({:title => "Add to " + dayName(day)});
        var points = [50, 100, 200, 300] as Array<Number>;
        for (var i = 0; i < points.size(); i++) {
            addItem(new WatchUi.MenuItem(points[i] + " points", null, points[i], null));
        }
        if (Tally.manualOn(Data.list(Data.KEY_MANUAL), day) > 0) {
            addItem(new WatchUi.MenuItem("Remove entry", null, 0, null));
        }
    }
}

class ManualInput extends WatchUi.Menu2InputDelegate {

    private var _screen as WeekScreen;
    private var _day as Number;

    public function initialize(screen as WeekScreen, day as Number) {
        Menu2InputDelegate.initialize();
        _screen = screen;
        _day = day;
    }

    //! `entries` with `points` on `day`, none for 0, dropping those before `from`.
    static function with(entries as Array, day as Number, points as Number, from as Number) as Array {
        var out = [] as Array;
        for (var i = 0; i < entries.size(); i++) {
            var at = (entries[i] as Array<Number>)[0];
            if (!Tally.sameDay(at, day) && at >= from - Tally.DAY / 2) {
                out.add(entries[i] as Array);
            }
        }
        if (points > 0) {
            out.add([day, points] as Array<Number>);
        }
        return out;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var from = Tally.weekStart(Time.today().value(), Tally.schema()) - 7 * Tally.DAY;
        var entries = with(Data.list(Data.KEY_MANUAL), _day, item.getId() as Number, from);
        Data.put(Data.KEY_MANUAL, entries as Array<Storage.ValueType>);
        Data.log("MANUAL," + _day + "," + item.getId());
        // A goal this reaches is known already, so no alert for it later.
        Alert.check(_screen.days, Tally.update(), true);
        _screen.load();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
