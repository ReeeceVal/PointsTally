import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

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
