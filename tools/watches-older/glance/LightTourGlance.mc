import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

//! LightGlance in States' states (tools/watches/WatchTour.mc), which it can't load: the glance has
//! 32 KB. As TourGlance, the SCREEN line waits a tick after the draw.
(:glance)
class LightTourGlance extends LightGlance {

    const NAMES = ["usual", "most", "problem", "activity", "nokey", "late"] as Array<String>;
    //! [points goal, points, today's share, sleep goal, sleep, seconds since the update].
    const FIGURES = [
        [800, 450, 100, 440, 289, 3540],
        [1200, 1150, 300, 700, 656, 26 * 3600],
        [1200, 1150, 300, 700, 656, 60],
        [1200, 1250, 100, 0, 0, 5 * 3600],
        [800, 450, 0, 0, 0, 60],
        [800, 750, 100, 0, 0, 26 * 3600]
    ] as Array<Array<Number> >;

    private var _timer as Timer.Timer?;
    private var _index as Number = -1;
    private var _phase as Number = 0;
    private var _pending as Boolean = false;

    public function initialize() {
        LightGlance.initialize();
    }

    public function onShow() as Void {
        var t = new Timer.Timer();
        t.start(method(:tick), 250, true);
        _timer = t;
    }

    private function seed(at as Number) as Void {
        var f = FIGURES[at];
        var today = Time.today().value();
        Application.Properties.setValue("weeklyGoal", f[0]);
        Application.Properties.setValue("sleepGoal", f[3]);
        Application.Properties.setValue("apiKey", at == 4 ? "" : "demo");
        Application.Storage.setValue("glance", [today, f[1], f[2], today] as Array<Application.Storage.ValueType>);
        Application.Storage.setValue("sleep", [today, f[4]] as Array<Application.Storage.ValueType>);
        Application.Storage.setValue("synced", Time.now().value() - f[5]);
        Application.Storage.setValue("nosteps", at == 2 ? 1 : 0);
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        if (_index < 0) {
            return;
        }
        System.println("AREA," + dc.getWidth() + "," + dc.getHeight());
        LightGlance.onUpdate(dc);
        _pending = false;
    }

    function tick() as Void {
        if (_pending) {
            return;
        }
        if (_phase == 1) {
            var stats = System.getSystemStats();
            System.println("SCREEN," + NAMES[_index] + ",glance," + stats.usedMemory + "," + stats.totalMemory);
            _phase = 2;
            return;
        }
        if (_phase == 2) {
            _phase = 0;
            return;
        }
        _index++;
        if (_index >= NAMES.size()) {
            (_timer as Timer.Timer).stop();
            System.println("TOUR,glance,done");
            return;
        }
        seed(_index);
        _pending = true;
        _phase = 1;
        WatchUi.requestUpdate();
    }
}
