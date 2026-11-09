import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

//! The screens build's tour (ROADMAP #041). tools/screens/capture.py launches this build twice:
//! once as an app, where the tour seeds each state and shows each screen, and once as a glance,
//! which draws each state's summary in turn. Each screen prints SCREEN,<state>,<screen>,<used
//! bytes> once it's drawn, and capture.py snapshots the simulator's framebuffer at that line.
//! The app tour starts with a magenta screen (CALIBRATE), so the capture finds the watch face
//! wherever the simulator draws it.
//!
//! This file is the engine, shared by two builds: which states and screens it walks through
//! comes from TourList and TourSeed. screens.jungle takes them from StandardTour.mc (the approved
//! screens), catalogue.jungle from CatalogueTour.mc and its generated tables (screen-catalogue).
//!
//! The simulator wipes Storage when it restarts, and it must restart to switch between app and
//! glance, so the glance can't read what the app run stored. TourList.SUMMARIES holds each
//! state's summary instead, and the app run checks it against what the real Week.update
//! stored: a difference prints SUMMARY lines with the values to paste in, and fails the run.
(:background)
class ScreensApp extends TallyApp {

    (:typecheck(disableGlanceCheck))
    public function initialize() {
        TallyApp.initialize();
    }

    //! No background registration: a wake mid-tour would rewrite the seeded week.
    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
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

//! What both tours share, kept small because the glance loads it.
(:glance)
module Screens {

    const DAY = 86400;
    //! The weekly goal every state is drawn against, set here so the screens don't depend on
    //! what the unit tests left in the simulator.
    const GOAL_POINTS = 600;
    //! One tick of the tour. A screen is shown on one tick, printed on the next once it's
    //! drawn, and held for one more, so the capture has a tick to take it.
    const TICK_MS = 250;

    function setClock(state as Number) as Void {
        setClockTo(TourList.CLOCKS[state]);
    }

    //! c is year, month, day, hour, minute.
    function setClockTo(c as Array<Number>) as Void {
        Clock.set(c[0], c[1], c[2], c[3], c[4]);
    }

    //! A state's summary as Week.update stores it, at the state's clock.
    function summary(state as Number) as Array<Number> {
        var r = TourList.SUMMARIES[state];
        var today = Clock.today().value();
        var s = [today - r[0] * DAY, r[1], r[2], r[3], today, r[4], r[5], r[6], r[7],
                 Clock.now().value() - r[8]] as Array<Number>;
        return s.addAll(r.slice(9, null)) as Array<Number>;
    }

    function print(state as Number, screen as String) as Void {
        System.println("SCREEN," + TourList.STATES[state] + "," + screen + "," + System.getSystemStats().usedMemory);
    }
}

//! The app tour: each state's screens in turn, on a timer.
module Tour {

    const DAY = 86400;

    var timer as Timer.Timer? = null;
    //! -1 while calibrating, then an index into TourSeed.screens().
    var index as Number = -1;
    var seeded as Number = -1;
    //! 0 to show the next screen, 1 to print it, 2 to hold it. The calibration screen is
    //! already showing, so the first tick prints it.
    var phase as Number = 1;
    var mismatches as Number = 0;

    function start() as Void {
        var t = new Timer.Timer();
        t.start(new Lang.Method(Tour, :tick), Screens.TICK_MS, true);
        timer = t;
    }

    function tick() as Void {
        var screens = TourSeed.screens();
        if (phase == 1) {
            if (index < 0) {
                System.println("CALIBRATE");
            } else {
                Screens.print(screens[index][0], screens[index][1]);
            }
            phase = 2;
            return;
        }
        if (phase == 2) {
            phase = 0;
            return;
        }
        index++;
        if (index >= screens.size()) {
            (timer as Timer.Timer).stop();
            System.println("SCREENS,app," + (mismatches == 0 ? "done" : "summaries differ"));
            System.exit();
        }
        var state = screens[index][0];
        if (state != seeded) {
            TourSeed.seed(state);
            seeded = state;
            check(state);
            TourSeed.afterSeed(state);
        }
        var screen = screens[index][1];
        var data = new WeekData(0);
        var view = null as WatchUi.Views;
        var delegate = null as WatchUi.InputDelegates?;
        if (screen.equals("week")) {
            view = new WeekView(0);
        } else if (screen.equals("days")) {
            view = new DayMenu(data);
        } else if (screen.equals("day")) {
            view = new DayView(data, data.today);
        } else if (screen.equals("past")) {
            view = new WeekView(1);
        } else if (screen.equals("welcome")) {
            view = new WelcomeView(false);
        } else if (screen.equals("settings")) {
            view = new SettingsMenu();
            delegate = new WatchUi.Menu2InputDelegate();
        } else if (screen.equals("health")) {
            view = new HealthMenu();
            delegate = new WatchUi.Menu2InputDelegate();
        } else if (screen.equals("manual")) {
            view = new ManualMenu();
            delegate = new WatchUi.Menu2InputDelegate();
        } else if (screen.equals("check")) {
            view = new CheckMenu();
            delegate = new WatchUi.Menu2InputDelegate();
        } else {
            view = new QuestionView(TourSeed.questionStart(data), false);
        }
        WatchUi.switchToView(view, delegate, WatchUi.SLIDE_IMMEDIATE);
        phase = 1;
    }

    //! Seeds GlanceDemo's week the way the app would have stored it, changed for the state,
    //! then the real Week.update for the glance's summary and last week. The week is built at
    //! seedAt and seen at `at`; rollOver runs Week.update again there, for a week that has ended.
    function seedDemo(seedAt as Array<Number>, at as Array<Number>, dropTentative as Boolean,
                      dropSunday as Boolean, rollOver as Boolean) as Void {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        Screens.setClockTo(seedAt);
        Storage.clearValues();
        Properties.setValue("weeklyGoal", Screens.GOAL_POINTS);
        GlanceDemo.seed();
        var start = Week.weekStart(Clock.today().value(), schema);
        var rows = Store.sessions();
        var kept = [] as Array<Array<Number>>;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i];
            var tentative = (row[Store.S_FLAGS] & Store.FLAG_TENTATIVE) != 0;
            var sunday = row[Store.S_START] == start + DAY + 15 * 3600;
            if (!(dropTentative && tentative) && !(dropSunday && sunday)) {
                kept.add(row);
            }
        }
        Storage.setValue(Store.KEY_SESSIONS, kept as Array<Storage.ValueType>);
        Week.stepsForTest = Store.get(Store.KEY_STEPS) as Array<Number>;
        Week.update();
        Screens.setClockTo(at);
        if (rollOver) {
            Week.update();
        }
        // The goal-reached burst has played, so the capture shows the resting screen.
        Celebrate.mark(Week.weekStart(Clock.today().value(), schema));
    }

    //! Whether the glance's summary for the state is what Week.update stored. If not, prints
    //! the row TourList.SUMMARIES should have.
    function check(state as Number) as Void {
        var actual = Store.week() as Array<Number>;
        if (actual.toString().equals(Screens.summary(state).toString())) {
            return;
        }
        mismatches++;
        var today = Clock.today().value();
        var row = [(today - actual[Store.W_WEEK_START]) / DAY, actual[Store.W_PREV_LOW], actual[Store.W_PREV_HIGH],
                   actual[Store.W_PREV_UNKNOWN], actual[Store.W_TODAY_STEPS], actual[Store.W_TODAY_LOW],
                   actual[Store.W_TODAY_HIGH], actual[Store.W_TODAY_UNKNOWN],
                   Clock.now().value() - actual[Store.W_WHEN]] as Array<Number>;
        row.addAll(actual.slice(Store.W_STEP_TIERS, null));
        System.println("SUMMARY," + TourList.STATES[state] + "," + row.toString());
    }
}

//! A magenta screen, for capture.py to find the watch face: no other screen uses the colour.
class Calibration extends WatchUi.View {

    public function initialize() {
        View.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(0xFF00FF, 0xFF00FF);
        dc.clear();
    }
}

//! The glance tour: the real glance, drawn from each state's summary in turn.
(:glance)
class TourGlance extends TallyGlance {

    private var _timer as Timer.Timer?;
    private var _index as Number = -1;
    //! As the app tour: 0 to show the next state, 1 to print it, 2 to hold it. The SCREEN line
    //! waits a tick after the draw, because the simulator can still show the previous frame
    //! while onUpdate runs, and capture.py would take that frame (newweek as stale, 13 Oct).
    private var _phase as Number = 0;
    //! Whether the requested draw hasn't happened yet.
    private var _pending as Boolean = false;

    public function initialize() {
        TallyGlance.initialize();
    }

    public function onShow() as Void {
        Properties.setValue("weeklyGoal", Screens.GOAL_POINTS);
        var t = new Timer.Timer();
        t.start(method(:tick), Screens.TICK_MS, true);
        _timer = t;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        TallyGlance.onUpdate(dc);
        _pending = false;
    }

    function tick() as Void {
        if (_pending) {
            return;
        }
        if (_phase == 1) {
            Screens.print(_index, "glance");
            _phase = 2;
            return;
        }
        if (_phase == 2) {
            _phase = 0;
            return;
        }
        _index++;
        if (_index >= TourList.STATES.size()) {
            (_timer as Timer.Timer).stop();
            System.println("SCREENS,glance,done");
            return;
        }
        Screens.setClock(_index);
        TourList.glanceSetup(_index);
        Storage.setValue(Store.KEY_WEEK, Screens.summary(_index) as Array<Storage.ValueType>);
        _pending = true;
        _phase = 1;
        WatchUi.requestUpdate();
    }
}
