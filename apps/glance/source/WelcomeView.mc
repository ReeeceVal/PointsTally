import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

//! Shown once, after the last OK of the first-open prompt (ROADMAP first-open-prompt): the goal
//! burst's ring, sparks and tally mark around "You're all set". A tap or any button opens the
//! week underneath.
class WelcomeView extends WatchUi.View {

    //! When the screen was first drawn (System.getTimer), or null before that.
    var drawnAt as Number? = null;
    private var _clock as BurstClock;
    private var _animate as Boolean;

    //! `animate` false stays at rest, for the screens tour.
    public function initialize(animate as Boolean) {
        View.initialize();
        _clock = new BurstClock();
        _animate = animate;
    }

    public function onShow() as Void {
        if (_animate) {
            _animate = false;
            _clock.start();
        }
    }

    public function onHide() as Void {
        _clock.stop();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        if (drawnAt == null) {
            drawnAt = System.getTimer();
        }
        var frame = _clock.frame;
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var r = w / 2 - Marks.RING_PEN / 2 - 4;
        // In thousandths, as the week view's burst: the ring sweeps in the first half, then the
        // sparks fly and the tally mark snaps in.
        var p = frame >= 0 ? frame * 1000 / Celebrate.FRAMES : 1000;

        dc.setPenWidth(Marks.RING_PEN);
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, h / 2, r);
        Marks.arc(dc, cx, h / 2, r, 0, p < 500 ? p * 2 : 1000, 1000, Palette.GOAL);
        dc.setPenWidth(1);
        if (p >= 500) {
            Marks.tally(dc, cx, h * 24 / 100, p < 600 ? 40 : 26, Palette.GOAL);
        }
        if (frame >= 0 && p >= 350) {
            Marks.sparks(dc, cx, h / 2 - r, (p - 350) * 1000 / 650);
        }

        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var headline = "You're all set";
        var headlineFont = Graphics.FONT_MEDIUM;
        if (dc.getTextWidthInPixels(headline, headlineFont) > w * 80 / 100) {
            headlineFont = Graphics.FONT_SMALL;
        }
        dc.drawText(cx, h * 41 / 100, headlineFont, headline, center);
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
        // Any button continues too, for a watch with touch turned off (button-walkthrough). The
        // line sits at 83% if it fits inside the ring there, else as low as it fits, never above
        // the lines over it; failing that, the short form.
        var lowest = h * 83 / 100;
        var highest = y + dc.getFontHeight(font) * 3 / 2 + dc.getFontHeight(Graphics.FONT_XTINY) / 2;
        var inner = r - Marks.RING_PEN / 2 - 4;
        var hint = "Tap or press to continue";
        var hintY = lowestFit(dc, hint, h / 2, inner);
        if (hintY < highest) {
            hint = "Tap or press";
            hintY = lowestFit(dc, hint, h / 2, inner);
            if (hintY < highest) {
                hintY = highest;
            }
        }
        dc.drawText(cx, hintY > lowest ? lowest : hintY, Graphics.FONT_XTINY, hint, center);
    }

    //! The lowest centre line, below the screen's centre `cy`, at which `text` in FONT_XTINY fits
    //! inside a circle of radius `inner`, its corners included.
    private function lowestFit(dc as Graphics.Dc, text as String, cy as Number, inner as Number) as Number {
        var half = dc.getTextWidthInPixels(text, Graphics.FONT_XTINY) / 2;
        var lineHalf = dc.getFontHeight(Graphics.FONT_XTINY) / 2;
        var room = inner * inner - half * half;
        if (room <= 0) {
            return cy;
        }
        return cy + Math.sqrt(room).toNumber() - lineHalf;
    }
}

//! Any tap, button or swipe opens the week, once. A tap can arrive as both onTap and onSelect,
//! so the pop waits a moment: the second event lands here and is ignored, rather than closing
//! the app or opening the day list on the week screen underneath.
class WelcomeDelegate extends WatchUi.BehaviorDelegate {

    //! Input this soon after the first draw is the end of the tap on the picker's OK, and this
    //! screen only ever shows once.
    const GRACE_MS = 400;
    const POP_MS = 100;
    private var _view as WelcomeView;
    private var _timer as Timer.Timer? = null;

    public function initialize(view as WelcomeView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function leave() as Boolean {
        var drawn = _view.drawnAt;
        if (_timer == null && drawn != null && System.getTimer() - drawn >= GRACE_MS) {
            var timer = new Timer.Timer();
            timer.start(method(:pop), POP_MS, false);
            _timer = timer;
        }
        return true;
    }

    function pop() as Void {
        WatchUi.popView(WatchUi.SLIDE_LEFT);
    }

    public function onSelect() as Boolean {
        return leave();
    }

    public function onTap(event as WatchUi.ClickEvent) as Boolean {
        return leave();
    }

    public function onSwipe(event as WatchUi.SwipeEvent) as Boolean {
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
