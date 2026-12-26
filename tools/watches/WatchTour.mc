import Toybox.Activity;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

//! The watch checks build's tour (#022). tools/watches/check.py launches it twice on each
//! watch, as an app and as a glance, since the simulator wipes Storage when it changes between
//! them. Each screen is drawn from made-up figures, the longest that can turn up, and prints
//! SCREEN,<state>,<screen>,<used>,<total bytes> once it's drawn. check.py takes its picture
//! there and measures the TEXT lines (Draw.mc) printed before it.
//!
//! The first app screen is magenta (CALIBRATE), so check.py finds the watch face wherever the
//! simulator draws it.
(:background, :glance)
class WatchTourApp extends WeeklyApp {

    public function initialize() {
        WeeklyApp.initialize();
    }

    //! No background registration: a wake mid-tour would rewrite the figures.
    public function onStart(state as Dictionary?) as Void {
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        Tour.start();
        return [new Calibration()];
    }

    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new TourGlance()];
    }
}

//! What the app's and the glance's tours share.
(:glance)
module States {

    const TICK_MS = 250;

    enum {
        USUAL,
        MOST,       // the widest figures, a day old
        PROBLEM,    // words on the glance, with sleep on
        ACTIVITY,   // no sleep goal, the exercise goal reached
        NO_KEY
    }

    const NAMES = ["usual", "most", "problem", "activity", "nokey"] as Array<String>;

    //! [exercise goal, points, today's share, sleep goal, sleep, seconds since the update].
    const FIGURES = [
        [800, 450, 100, 440, 289, 3540],
        [1200, 1150, 300, 700, 656, 26 * 3600],
        [1200, 1150, 300, 700, 656, 60],
        [1200, 1250, 100, 0, 0, 5 * 3600],
        [800, 450, 0, 0, 0, 60]
    ] as Array<Array<Number> >;

    function seed(state as Number) as Void {
        var f = FIGURES[state];
        Storage.clearValues();
        Data.prepare();
        // The first open's questions would lie over every screen.
        Data.put(Data.KEY_PROMPTED, 1);
        Properties.setValue("weeklyGoal", f[0]);
        Properties.setValue("sleepGoal", f[3]);
        Properties.setValue("apiKey", state == NO_KEY ? "" : "demo");
        var today = Time.today().value();
        // One state has points that rest on an estimate, drawn hollow (weekly-alerts).
        Data.put(Data.KEY_GLANCE, [today, f[1], f[2], today, state == USUAL ? 100 : 0] as Array<Storage.ValueType>);
        Data.put(Data.KEY_SLEEP, [today, f[4]] as Array<Storage.ValueType>);
        Data.put(Data.KEY_SYNCED, Time.now().value() - f[5]);
        Data.put(Data.KEY_NO_STEPS, state == PROBLEM ? 1 : 0);
    }

    function print(state as Number, screen as String) as Void {
        var stats = System.getSystemStats();
        System.println("SCREEN," + NAMES[state] + "," + screen + "," + stats.usedMemory + "," + stats.totalMemory);
    }
}

module Tour {

    //! [state, screen] in the order they're shown, the menus last (check.py, NO_MENUS).
    const SCREENS = [
        [States.USUAL, "week"], [States.USUAL, "sleep"], [States.USUAL, "night"],
        [States.MOST, "week"], [States.MOST, "last"], [States.MOST, "sleep"],
        [States.PROBLEM, "week"], [States.ACTIVITY, "week"], [States.ACTIVITY, "words"],
        [States.NO_KEY, "exercisegoal"], [States.NO_KEY, "sleepgoal"], [States.NO_KEY, "steps"], [States.NO_KEY, "key"], [States.USUAL, "key"],
        [States.USUAL, "days"], [States.USUAL, "nights"], [States.USUAL, "settings"],
        [States.USUAL, "alerts"], [States.NO_KEY, "tracksleep"]
    ] as Array<[Number, String]>;

    var timer as Timer.Timer? = null;
    var index as Number = -1;
    var seeded as Number = -1;
    //! 0 to show the next screen, 1 to print it, 2 or more to hold it for the picture.
    var phase as Number = 1;

    function start() as Void {
        // Not the simulator's own steps, which would change the made-up days.
        Live.stepsForTest = [-1, -1] as Array<Number>;
        var settings = System.getDeviceSettings();
        System.println("WATCH," + settings.screenWidth + "," + settings.screenHeight + "," + settings.screenShape + ","
            + settings.isTouchScreen + "," + settings.inputButtons);
        var fonts = [Graphics.FONT_XTINY, Graphics.FONT_TINY, Graphics.FONT_SMALL, Graphics.FONT_MEDIUM, Graphics.FONT_LARGE,
            Graphics.FONT_NUMBER_MILD, Graphics.FONT_NUMBER_MEDIUM] as Array<Graphics.FontDefinition>;
        var line = "FONTS";
        for (var i = 0; i < fonts.size(); i++) {
            line += "," + Graphics.getFontHeight(fonts[i]) + "/" + Graphics.getFontAscent(fonts[i]);
        }
        System.println(line);
        var t = new Timer.Timer();
        t.start(new Lang.Method(Tour, :tick), States.TICK_MS, true);
        timer = t;
    }

    function tick() as Void {
        if (phase == 1) {
            if (index < 0) {
                System.println("CALIBRATE");
            } else {
                States.print(SCREENS[index][0], SCREENS[index][1]);
            }
            // The face is looked for once, so it stays a while.
            phase = index < 0 ? 8 : 2;
            return;
        }
        if (phase > 0) {
            phase = phase > 2 ? phase - 1 : 0;
            return;
        }
        index++;
        if (index >= SCREENS.size()) {
            (timer as Timer.Timer).stop();
            // A watch without notifications must get past this too.
            if (Alert.can()) {
                Alert.show(Rez.Strings.ExerciseHeading, Alert.spaced("Exercise goal met!", "Week: 850 / 800"), Rez.Drawables.AlertGoal);
            }
            System.println("ALERTS," + Alert.can());
            System.println("TOUR,app,done");
            System.exit();
        }
        if (SCREENS[index][0] != seeded) {
            seeded = SCREENS[index][0];
            States.seed(seeded);
            seedWeeks(States.FIGURES[seeded]);
        }
        show(SCREENS[index][1]);
        phase = 1;
    }

    function show(name as String) as Void {
        var week = new WeekScreen();
        var view = week as WatchUi.Views;
        var input = null as WatchUi.InputDelegates?;
        if (name.equals("last")) {
            week.age = 1;
        } else if (name.equals("words")) {
            view = new Words();
        } else if (name.equals("key")) {
            // With a key only the settings open it: over a week it goes on to that.
            var code = new KeyScreen(Data.key() == null ? week : null);
            code.next();
            view = code;
        } else if (name.equals("steps")) {
            view = new KeyScreen(week);
        } else if (name.equals("sleep")) {
            view = new SleepScreen(week);
        } else if (name.equals("days")) {
            view = new DaysMenu(week);
            input = new WatchUi.Menu2InputDelegate();
        } else if (name.equals("settings")) {
            view = new SettingsMenu();
            input = new WatchUi.Menu2InputDelegate();
        } else if (name.equals("alerts")) {
            view = new FirstAlertMenu();
            input = new WatchUi.Menu2InputDelegate();
        } else if (name.equals("tracksleep")) {
            view = new SleepMenu();
            input = new WatchUi.Menu2InputDelegate();
        } else if (name.equals("exercisegoal")) {
            view = new GoalScreen(Goals.EXERCISE, 2100);
        } else if (name.equals("sleepgoal")) {
            view = new GoalScreen(Goals.SLEEP, 450);
        } else if (name.equals("nights")) {
            view = new NightsMenu(new SleepScreen(week));
            input = new WatchUi.Menu2InputDelegate();
        } else if (name.equals("night")) {
            var sleep = new SleepScreen(week);
            view = new NightView(Nights.on(sleep.rows, sleep.starts[0] - 1) as Array<Number>, sleep.targets[1]);
        }
        WatchUi.switchToView(view, input, WatchUi.SLIDE_IMMEDIATE);
    }

    //! Two weeks of days that add up to the state's points, all seven filled whatever today is,
    //! and seven weeks of nights.
    function seedWeeks(f as Array<Number>) as Void {
        var start = Tally.weekStart(Time.today().value(), Tally.schema());
        var manual = [] as Array<Array<Number> >;
        for (var week = 0; week < 2; week++) {
            var left = f[1];
            for (var i = 0; i < 7; i++) {
                var most = [100, 300, 50, 200, 300, 100, 300] as Array<Number>;
                var points = left < most[i] ? left : most[i];
                left -= points;
                if (points == 100 && i == 0 && week == 0 && seeded == States.USUAL) {
                    // 45 minutes' running at 6 km/h, which scores without a heart rate.
                    var run = [start + 36000, 2700, 2700, 4500, Activity.SPORT_RUNNING, -1, "Workout", 100, 0] as Array;
                    Data.put(Estimate.KEY_ROWS, [run] as Array<Storage.ValueType>);
                } else if (points > 0) {
                    manual.add([start + (i - 7 * week) * Tally.DAY, points] as Array<Number>);
                }
            }
        }
        Data.put(Data.KEY_MANUAL, manual as Array<Storage.ValueType>);
        var steps = [start - 7 * Tally.DAY] as Array<Number>;
        for (var i = 0; i < 14; i++) {
            steps.add(3204 + 977 * (i % 5));
        }
        Data.put(Data.KEY_STEPS, steps as Array<Storage.ValueType>);
        var rows = [] as Array<Array<Number> >;
        var first = Nights.week(Nights.today()) - 42;
        for (var i = 0; i < 49; i++) {
            var slept = 21600 + 1500 * (i % 5);
            rows.add([first + i, 82800 + 900 * (i % 3), slept, slept * (12 + i % 9) / 100, slept * (11 + i % 8) / 100] as Array<Number>);
        }
        Data.put(Nights.KEY_ROWS, rows as Array<Storage.ValueType>);
        Data.put(Nights.KEY_ASKED, Time.now().value() - f[5]);
    }
}

//! A magenta screen, which no other screen is.
class Calibration extends WatchUi.View {

    public function initialize() {
        View.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(0xFF00FF, 0xFF00FF);
        dc.clear();
    }
}

//! Every state the pages' status can say, one over the other: only whether each fits counts,
//! since the simulator can't be made to lose the phone.
class Words extends WatchUi.View {

    public function initialize() {
        View.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        var all = ["No Garmin key", "Key not accepted", "Not updated yet", "Connect your phone", "No steps received",
            "Updating...", "Updated 59 min ago", "Updated just now", "No phone, 23 h ago", "No phone, 30 d ago"] as Array<String>;
        for (var i = 0; i < all.size(); i++) {
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
            dc.clear();
            Page.status(dc, all[i], true);
        }
    }
}

//! The real glance, drawn from each state in turn.
(:glance)
class TourGlance extends WeeklyGlance {

    private var _timer as Timer.Timer?;
    private var _index as Number = -1;
    //! As the app's tour. The SCREEN line waits a tick after the draw, because the simulator can
    //! still show the frame before while onUpdate runs.
    private var _phase as Number = 0;
    private var _pending as Boolean = false;

    public function initialize() {
        WeeklyGlance.initialize();
    }

    public function onShow() as Void {
        var t = new Timer.Timer();
        t.start(method(:tick), States.TICK_MS, true);
        _timer = t;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        if (_index < 0) {
            return;
        }
        System.println("AREA," + dc.getWidth() + "," + dc.getHeight());
        if (_index < States.NAMES.size()) {
            WeeklyGlance.onUpdate(dc);
        } else {
            // Everything the glance can ask of the user, one over the other, as Words does.
            var all = ["No Garmin key", "Key not accepted", "Not updated yet", "Connect your phone", "No steps received"] as Array<String>;
            for (var i = 0; i < all.size(); i++) {
                dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
                dc.clear();
                say(dc, dc.getHeight() * 81 / 100, all[i]);
            }
        }
        _pending = false;
    }

    function tick() as Void {
        if (_pending) {
            return;
        }
        if (_phase == 1) {
            if (_index < States.NAMES.size()) {
                States.print(_index, "glance");
            } else {
                States.print(States.NO_KEY, "asks");
            }
            _phase = 2;
            return;
        }
        if (_phase == 2) {
            _phase = 0;
            return;
        }
        _index++;
        if (_index > States.NAMES.size()) {
            (_timer as Timer.Timer).stop();
            System.println("TOUR,glance,done");
            return;
        }
        if (_index < States.NAMES.size()) {
            States.seed(_index);
        }
        _pending = true;
        _phase = 1;
        WatchUi.requestUpdate();
    }
}
