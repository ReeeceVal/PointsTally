import Toybox.Application;
import Toybox.Attention;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

//! The "Tally burst" (ROADMAP #040): the first time the app opens after this week's total
//! reaches the goal, the week view plays it once. Foreground only; the glance never plays it.
module Celebrate {

    //! About 1.5 s at 20 frames a second.
    const FRAMES = 30;
    const FRAME_MS = 50;

    //! Whether the burst is due: this week, at or past the goal, and not yet played for it.
    function shouldPlay(age as Number, low as Number, goal as Number, weekStart as Number, played as Number) as Boolean {
        return age == 0 && goal > 0 && low >= goal && played != weekStart;
    }

    //! The week start it last played for, 0 for never.
    function played() as Number {
        return Store.number(Store.KEY_CELEBRATED, 0);
    }

    function due(data as WeekData) as Boolean {
        return data.exists && shouldPlay(data.age, data.low, data.goal, data.start, played());
    }

    //! Marked as soon as it starts, so a crash mid-burst can't replay it on every open.
    function mark(weekStart as Number) as Void {
        Store.put(Store.KEY_CELEBRATED, weekStart);
    }

    //! The total the week view last showed this week, for the ring to sweep from; 0 if none.
    function lastSeen(data as WeekData) as Number {
        var seen = seenRecord();
        if (seen != null && seen[0] == data.start && seen[1] < data.low) {
            return seen[1];
        }
        return 0;
    }

    function seen(data as WeekData) as Void {
        if (data.age != 0 || !data.exists) {
            return;
        }
        var seen = seenRecord();
        if (seen == null || seen[0] != data.start || seen[1] != data.low) {
            Store.put(Store.KEY_SEEN, [data.start, data.low] as Array<Application.Storage.ValueType>);
        }
    }

    //! KEY_SEEN as [week start, total], or null.
    function seenRecord() as Array<Number>? {
        var seen = Store.get(Store.KEY_SEEN);
        if (seen instanceof Array && seen.size() == 2 && seen[0] instanceof Number && seen[1] instanceof Number) {
            return seen as Array<Number>;
        }
        return null;
    }

    //! A short double buzz, if the watch's own vibration setting allows.
    function vibrate() as Void {
        if ((Attention has :vibrate) && System.getDeviceSettings().vibrateOn) {
            Attention.vibrate([new Attention.VibeProfile(50, 120), new Attention.VibeProfile(0, 100),
                new Attention.VibeProfile(50, 120)] as Array<Attention.VibeProfile>);
        }
    }
}

//! Counts the burst's frames and redraws for each, for the views that play it.
class BurstClock {

    //! The burst's frame, or -1 when it isn't playing.
    var frame as Number = -1;
    private var _timer as Timer.Timer? = null;

    public function initialize() {
    }

    function start() as Void {
        frame = 0;
        var timer = new Timer.Timer();
        timer.start(method(:onFrame), Celebrate.FRAME_MS, true);
        _timer = timer;
    }

    function onFrame() as Void {
        frame++;
        if (frame > Celebrate.FRAMES) {
            stop();
        }
        WatchUi.requestUpdate();
    }

    function stop() as Void {
        var timer = _timer;
        if (timer != null) {
            timer.stop();
            _timer = null;
        }
        frame = -1;
    }
}
