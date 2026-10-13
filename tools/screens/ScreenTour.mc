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
//! The states start from GlanceDemo's week (Saturday 3 Oct 2026 onwards) on a fixed clock:
//!   midweek   Mon 15:00, the tentative sessions left out: 500 of 600, nothing to check
//!   tocheck   Tue 15:00, without Sunday's soccer: Tuesday's walk and last Monday's to check
//!   goal      Fri 15:00, the whole demo week: past the goal, with ranges and an unknown
//!   stale     midweek, last updated at 15:00 but seen at 22:30
//!   newweek   Sat 10 Oct 09:00, the demo week just ended
//!
//! The simulator wipes Storage when it restarts, and it must restart to switch between app and
//! glance, so the glance can't read what the app run stored. Screens.SUMMARIES holds each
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

    const STATES = ["midweek", "tocheck", "goal", "stale", "newweek"] as Array<String>;
    //! The clock each state is seen at: year, month, day, hour, minute.
    const CLOCKS = [
        [2026, 10, 5, 15, 0],
        [2026, 10, 6, 15, 0],
        [2026, 10, 9, 15, 0],
        [2026, 10, 5, 22, 30],
        [2026, 10, 10, 9, 0]
    ] as Array<Array<Number>>;
    //! Each state's glance summary (Store.W_*), relative to the clock: days back to the week's
    //! start, the days before today's low, high and unknown, today's steps, low, high and
    //! unknown, seconds since the update, then the step tiers.
    const SUMMARIES = [
        [2, 400, 400, 0, 8800, 100, 100, 0, 0, 5000, 50, 10000, 100],
        [3, 300, 300, 0, 4200, 100, 200, 0, 0, 5000, 50, 10000, 100],
        [6, 750, 850, 1, 12300, 0, 0, 0, 0, 5000, 50, 10000, 100],
        [2, 400, 400, 0, 8800, 100, 100, 0, 27000, 5000, 50, 10000, 100],
        [0, 0, 0, 0, -1, 0, 0, 0, 0, 5000, 50, 10000, 100]
    ] as Array<Array<Number>>;
    const DAY = 86400;
    //! One tick of the tour. A screen is shown on one tick, printed on the next once it's
    //! drawn, and held for one more, so the capture has a tick to take it.
    const TICK_MS = 250;

    function setClock(state as Number) as Void {
        var c = CLOCKS[state];
        Clock.set(c[0], c[1], c[2], c[3], c[4]);
    }

    //! A state's summary as Week.update stores it, at the state's clock.
    function summary(state as Number) as Array<Number> {
        var r = SUMMARIES[state];
        var today = Clock.today().value();
        var s = [today - r[0] * DAY, r[1], r[2], r[3], today, r[4], r[5], r[6], r[7],
                 Clock.now().value() - r[8]] as Array<Number>;
        return s.addAll(r.slice(9, null)) as Array<Number>;
    }

    function print(state as Number, screen as String) as Void {
        System.println("SCREEN," + STATES[state] + "," + screen + "," + System.getSystemStats().usedMemory);
    }
}

//! The app tour: each state's screens in turn, on a timer.
module Tour {

    const MIDWEEK = 0;
    const TOCHECK = 1;
    const GOAL = 2;
    const STALE = 3;
    const NEWWEEK = 4;
    //! [state, screen] in the order they're shown.
    const SCREENS = [
        [MIDWEEK, "week"],
        [TOCHECK, "week"], [TOCHECK, "days"], [TOCHECK, "day"], [TOCHECK, "question"],
        [GOAL, "week"],
        [STALE, "week"],
        [NEWWEEK, "week"]
    ] as Array<[Number, String]>;
    const DAY = 86400;

    var timer as Timer.Timer? = null;
    //! -1 while calibrating, then an index into SCREENS.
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
        if (phase == 1) {
            if (index < 0) {
                System.println("CALIBRATE");
            } else {
                Screens.print(SCREENS[index][0], SCREENS[index][1]);
            }
            phase = 2;
            return;
        }
        if (phase == 2) {
            phase = 0;
            return;
        }
        index++;
        if (index >= SCREENS.size()) {
            (timer as Timer.Timer).stop();
            System.println("SCREENS,app," + (mismatches == 0 ? "done" : "summaries differ"));
            System.exit();
        }
        var state = SCREENS[index][0];
        if (state != seeded) {
            seed(state);
            seeded = state;
            check(state);
        }
        var screen = SCREENS[index][1];
        var data = new WeekData(0);
        var view = null as WatchUi.Views;
        if (screen.equals("week")) {
            view = new WeekView(0);
        } else if (screen.equals("days")) {
            view = new DayMenu(data);
        } else if (screen.equals("day")) {
            view = new DayView(data, data.today);
        } else {
            view = new QuestionView(data.start + 3 * DAY + 18 * 3600, false);
        }
        WatchUi.switchToView(view, null, WatchUi.SLIDE_IMMEDIATE);
        phase = 1;
    }

    //! Seeds a state the way the app would have stored it: GlanceDemo's week, changed for the
    //! state, then the real Week.update for the glance's summary and last week.
    function seed(state as Number) as Void {
        if (state == STALE) {
            Screens.setClock(MIDWEEK);
        } else if (state == NEWWEEK) {
            Screens.setClock(GOAL);
        } else {
            Screens.setClock(state);
        }
        Storage.clearValues();
        GlanceDemo.seed();
        var start = Clock.today().value() - (state == TOCHECK ? 3 : (state == MIDWEEK || state == STALE ? 2 : 6)) * DAY;
        var rows = Store.sessions();
        var kept = [] as Array<Array<Number>>;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i];
            var tentative = (row[Store.S_FLAGS] & Store.FLAG_TENTATIVE) != 0;
            var sunday = row[Store.S_START] == start + DAY + 15 * 3600;
            if (!((state == MIDWEEK || state == STALE) && tentative) && !(state == TOCHECK && sunday)) {
                kept.add(row);
            }
        }
        Storage.setValue(Store.KEY_SESSIONS, kept as Array<Storage.ValueType>);
        Week.stepsForTest = Store.get(Store.KEY_STEPS) as Array<Number>;
        Week.update();
        Screens.setClock(state);
        if (state == NEWWEEK) {
            Week.update();
        }
        // The goal-reached burst has played, so the capture shows the resting screen.
        Celebrate.mark(Week.weekStart(Clock.today().value(), PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID)));
    }

    //! Whether the glance's summary for the state is what Week.update stored. If not, prints
    //! the row Screens.SUMMARIES should have.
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
        System.println("SUMMARY," + Screens.STATES[state] + "," + row.toString());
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

//! The glance tour: the real glance, drawn from each state's summary in turn, in both styles.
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
        var t = new Timer.Timer();
        t.start(method(:tick), Screens.TICK_MS, true);
        _timer = t;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        TallyGlance.onUpdate(dc);
        _pending = false;
    }

    //! Every state in the Bars style, then every state again in the Ring style (ROADMAP #040).
    function style() as Number {
        return _index >= Screens.STATES.size() ? GLANCE_RING : GLANCE_BARS;
    }

    function tick() as Void {
        if (_pending) {
            return;
        }
        var states = Screens.STATES.size();
        if (_phase == 1) {
            Screens.print(_index % states, _index >= states ? "ring" : "glance");
            _phase = 2;
            return;
        }
        if (_phase == 2) {
            _phase = 0;
            return;
        }
        _index++;
        if (_index >= 2 * states) {
            (_timer as Timer.Timer).stop();
            System.println("SCREENS,glance,done");
            return;
        }
        Screens.setClock(_index % states);
        Storage.setValue(Store.KEY_WEEK, Screens.summary(_index % states) as Array<Storage.ValueType>);
        _pending = true;
        _phase = 1;
        WatchUi.requestUpdate();
    }
}
