import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

//! Shown once, after the last OK of the first-open prompt (ROADMAP first-open-prompt): the goal
//! burst's ring, sparks and tally mark around "You're all set". A tap or any button opens the
//! week underneath.
class WelcomeView extends WatchUi.View {

    //! As the week view's ring.
    const RING_PEN = 14;
    //! The burst's frame, or -1 at rest.
    private var _frame as Number;
    private var _timer as Timer.Timer? = null;

    //! `animate` false starts at rest, for the screens tour.
    public function initialize(animate as Boolean) {
        View.initialize();
        _frame = animate ? 0 : -1;
    }

    public function onShow() as Void {
        if (_frame >= 0 && _timer == null) {
            var timer = new Timer.Timer();
            timer.start(method(:onFrame), Celebrate.FRAME_MS, true);
            _timer = timer;
        }
    }

    public function onHide() as Void {
        stop();
    }

    function onFrame() as Void {
        _frame++;
        if (_frame > Celebrate.FRAMES) {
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
        _frame = -1;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var r = w / 2 - RING_PEN / 2 - 4;
        // In thousandths, as the week view's burst: the ring sweeps in the first half, then the
        // sparks fly and the tally mark snaps in.
        var p = _frame >= 0 ? _frame * 1000 / Celebrate.FRAMES : 1000;

        dc.setPenWidth(RING_PEN);
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, h / 2, r);
        Marks.arc(dc, cx, h / 2, r, 0, p < 500 ? p * 2 : 1000, 1000, Palette.GOAL);
        dc.setPenWidth(1);
        if (p >= 500) {
            Marks.tally(dc, cx, h * 24 / 100, p < 600 ? 40 : 26, Palette.GOAL);
        }
        if (_frame >= 0 && p >= 350) {
            Marks.sparks(dc, cx, h / 2 - r, (p - 350) * 1000 / 650);
        }

        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 41 / 100, Graphics.FONT_MEDIUM, "You're all set", center);
        var line1 = "You can change these";
        var line2 = "any time in Settings";
        var font = Graphics.FONT_TINY;
        if (dc.getTextWidthInPixels(line1, font) > w * 74 / 100) {
            font = Graphics.FONT_XTINY;
        }
        var y = h * 56 / 100;
        dc.drawText(cx, y, font, line1, center);
        dc.drawText(cx, y + dc.getFontHeight(font), font, line2, center);
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 83 / 100, Graphics.FONT_XTINY, "Tap to continue", center);
    }
}

//! Any tap, button or swipe opens the week, once: a tap can arrive as both onTap and onSelect,
//! and a second pop would close the app.
class WelcomeDelegate extends WatchUi.BehaviorDelegate {

    //! Input this soon after the screen appears is the end of the tap on the picker's OK, and
    //! this screen only ever shows once.
    const GRACE_MS = 400;
    private var _left as Boolean = false;
    private var _since as Number;

    public function initialize() {
        BehaviorDelegate.initialize();
        _since = System.getTimer();
    }

    function leave() as Boolean {
        if (!_left && System.getTimer() - _since >= GRACE_MS) {
            _left = true;
            WatchUi.popView(WatchUi.SLIDE_LEFT);
        }
        return true;
    }

    public function onSelect() as Boolean {
        return leave();
    }

    public function onTap(event as WatchUi.ClickEvent) as Boolean {
        return leave();
    }

    public function onBack() as Boolean {
        return leave();
    }

    public function onMenu() as Boolean {
        return leave();
    }

    public function onNextPage() as Boolean {
        return leave();
    }

    public function onPreviousPage() as Boolean {
        return leave();
    }
}
