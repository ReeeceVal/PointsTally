import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

//! The simple app's store pictures: it seeds a made-up fortnight and shows each screen in turn.
//! It prints what tools/screens/capture.py waits for (CALIBRATE, SCREEN, SCREENS), as
//! ScreenTour.mc does, and like it runs twice: as an app, then as a glance.
(:background, :glance)
class ShotApp extends WeeklyApp {

    (:typecheck(false))
    public function initialize() {
        WeeklyApp.initialize();
    }

    //! No background registration, so nothing changes the seeded week.
    public function onStart(state as Dictionary?) as Void {
    }

    (:typecheck(false))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        ShotTour.start();
        return [new ShotCalibration()];
    }

    (:typecheck(false))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new ShotGlance()];
    }
}

//! What both runs share, and the glance's figures: the simulator wipes Storage between the runs,
//! so they are written here, and the app run checks them (MISMATCH).
(:background, :glance)
module ShotData {

    const TICK_MS = 400;
    const GOAL = 900;
    const SLEEP_GOAL = 520;
    const TOTAL = 700;
    const TODAY = 100;
    const SLEEP_TOTAL = 471;

    //! The glance's own size, which only the glance run can ask the watch for (it checks this).
    function glanceSize() as Array<Number> {
        var width = System.getDeviceSettings().screenWidth;
        return (width == 416 ? [275, 120] : width == 454 ? [349, 130] : [260, 141]) as Array<Number>;
    }

    function common() as Void {
        Properties.setValue("weeklyGoal", GOAL);
        Properties.setValue("sleepGoal", SLEEP_GOAL);
        Properties.setValue("apiKey", "made-up");
        Properties.setValue("maxHrOverrideOn", true);
        Properties.setValue("maxHrOverrideBpm", 185);
        Storage.clearValues();
        Data.put(Data.KEY_LAYOUT, Data.LAYOUT);
        Data.put(Data.KEY_SYNCED, Shot.now().value() - 4 * 60);
    }
}

module ShotTour {

    const SCREENS = ["week", "days", "add", "last", "sleep", "nights", "night", "middle"] as Array<String>;

    var timer as Timer.Timer? = null;
    var index as Number = -1;
    //! 0 to show the next screen, 1 to print it, 2 to hold it.
    var phase as Number = 1;

    function start() as Void {
        ShotData.common();
        seed();
        var t = new Timer.Timer();
        t.start(new Lang.Method(ShotTour, :tick), ShotData.TICK_MS, true);
        timer = t;
    }

    function workout(day as Number, hour as Number, minutes as Number, bpm as Number, name as String) as Array {
        return [day + hour * 3600, minutes * 60, minutes * 60, 0, -1, bpm, name] as Array;
    }

    //! One made-up night: bedtime in minutes from midnight before, minutes asleep, REM and deep in per cent.
    function night(day as Number, bed as Number, slept as Number, rem as Number, deep as Number) as Array<Number> {
        return [day, bed * 60, slept * 60, slept * 60 * rem / 100, slept * 60 * deep / 100] as Array<Number>;
    }

    function seed() as Void {
        var start = Tally.weekStart(Shot.today().value(), Tally.schema());
        var last = start - 7 * Tally.DAY;
        var d = Tally.DAY;
        Data.put(Data.KEY_ACTS, [
            workout(last, 7, 64, 141, "Running"),
            workout(last + 2 * d, 17, 45, 134, "Cycling"),
            workout(last + 4 * d, 17, 48, 139, "Running"),
            workout(last + 6 * d, 6, 62, 116, "Pool Swim"),
            workout(start, 7, 62, 142, "Running"),
            workout(start + 2 * d, 17, 45, 118, "Strength"),
            workout(start + 5 * d, 17, 40, 115, "Cycling")
        ] as Array<Storage.ValueType>);
        Data.put(Data.KEY_STEPS, [last, 9120, 6240, 7310, 10480, 8200, 5870, 7640,
            9850, 6420, 7130, 5610, 4380, 7204, -1, -1] as Array<Storage.ValueType>);
        Data.put(Data.KEY_MANUAL, [[start + 4 * d, 100]] as Array<Storage.ValueType>);

        var week = Nights.week(Nights.today());
        var rows = [] as Array<Array<Number> >;
        for (var i = 42; i > 0; i--) {
            rows.add(night(week - i, 1380 + (i * 7) % 25 - 12, 435 + (i * 11) % 40, 16 + i % 5, 14 + i % 4));
        }
        rows.add(night(week, 1392, 452, 19, 16));
        rows.add(night(week + 1, 1418, 418, 17, 14));
        rows.add(night(week + 2, 1377, 446, 21, 17));
        rows.add(night(week + 3, 1431, 392, 16, 13));
        rows.add(night(week + 4, 1383, 455, 22, 18));
        rows.add(night(week + 5, 1371, 443, 20, 16));
        Data.put(Nights.KEY_ROWS, rows as Array<Storage.ValueType>);
        Data.put(Nights.KEY_COVER, [week - 42, week + 5] as Array<Storage.ValueType>);
        Data.put(Nights.KEY_ASKED, Shot.now().value() - 4 * 60);
        Data.put(Nights.KEY_GOALS, [week, ShotData.SLEEP_GOAL, ShotData.SLEEP_GOAL] as Array<Storage.ValueType>);
        var days = Tally.update();
        SleepScore.update();
        var slept = Data.list(Data.KEY_SLEEP)[1] as Number;
        var today = days[5][Tally.D_POINTS];
        if (Tally.total(days) != ShotData.TOTAL || today != ShotData.TODAY || slept != ShotData.SLEEP_TOTAL) {
            System.println("MISMATCH,TOTAL " + Tally.total(days) + ",TODAY " + today + ",SLEEP_TOTAL " + slept);
        }
    }

    function tick() as Void {
        if (phase == 1) {
            System.println(index < 0 ? "CALIBRATE" : "SCREEN,store," + SCREENS[index] + "," + System.getSystemStats().usedMemory);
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
            System.println("SCREENS,app,done");
            System.exit();
        }
        show(SCREENS[index]);
        phase = 1;
    }

    function show(name as String) as Void {
        var week = new WeekScreen();
        var sleep = new SleepScreen(week);
        var view = week as WatchUi.Views;
        var delegate = new WatchUi.BehaviorDelegate() as WatchUi.InputDelegates;
        if (name.equals("last")) {
            week.age = 1;
            week.load();
        } else if (name.equals("sleep")) {
            view = sleep;
        } else if (name.equals("middle")) {
            view = new ShotMiddle();
        } else if (name.equals("night")) {
            view = new NightView(sleep.rows[sleep.rows.size() - 1] as Array<Number>, sleep.targets[0]);
        } else if (!name.equals("week")) {
            delegate = new WatchUi.Menu2InputDelegate();
            if (name.equals("days")) {
                var days = new DaysMenu(week);
                days.setFocus(2);
                view = days;
            } else if (name.equals("nights")) {
                var nights = new NightsMenu(sleep);
                nights.setFocus(1);
                view = nights;
            } else {
                var add = new ManualMenu(week.start + 4 * Tally.DAY);
                add.setFocus(1);
                view = add;
            }
        }
        WatchUi.switchToView(view, delegate, WatchUi.SLIDE_IMMEDIATE);
    }
}

//! A magenta screen, for capture.py to find the watch face.
class ShotCalibration extends WatchUi.View {

    public function initialize() {
        View.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(0xFF00FF, 0xFF00FF);
        dc.clear();
    }
}

//! The app's own glance half way down the screen, on black: the simulator shows a glance only at the
//! top, where the round screen cuts it off. The watch's own panel and icon aren't here.
class ShotMiddle extends WatchUi.View {

    public function initialize() {
        View.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        var size = ShotData.glanceSize();
        var bitmap = Graphics.createBufferedBitmap({:width => size[0], :height => size[1]}).get() as Graphics.BufferedBitmap;
        var own = bitmap.getDc();
        own.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        own.clear();
        new WeeklyGlance().onUpdate(own);
        dc.drawBitmap((dc.getWidth() - size[0]) / 2, (dc.getHeight() - size[1]) / 2, bitmap);
    }
}

//! The app's own glance over the figures above, printed once it's drawn.
(:glance)
class ShotGlance extends WeeklyGlance {

    private var _timer as Timer.Timer?;
    private var _ticks as Number = 0;

    public function initialize() {
        WeeklyGlance.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        var size = ShotData.glanceSize();
        if (_ticks == 0 && (dc.getWidth() != size[0] || dc.getHeight() != size[1])) {
            System.println("MISMATCH,GLANCE " + dc.getWidth() + "x" + dc.getHeight());
        }
        WeeklyGlance.onUpdate(dc);
    }

    public function onShow() as Void {
        ShotData.common();
        var today = Shot.today().value();
        var start = today - 5 * 86400;
        Data.put(Data.KEY_GLANCE, [start, ShotData.TOTAL, ShotData.TODAY, today] as Array<Storage.ValueType>);
        Data.put(Data.KEY_SLEEP, [start, ShotData.SLEEP_TOTAL] as Array<Storage.ValueType>);
        WatchUi.requestUpdate();
        var t = new Timer.Timer();
        t.start(method(:tick), ShotData.TICK_MS, true);
        _timer = t;
    }

    function tick() as Void {
        _ticks++;
        if (_ticks == 3) {
            System.println("SCREEN,store,glance," + System.getSystemStats().usedMemory);
        } else if (_ticks == 5) {
            (_timer as Timer.Timer).stop();
            System.println("SCREENS,glance,done");
        }
    }
}
