import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

//! Weekly Points' glance (WeeklyGlance) for a watch that gives it 32 KB (weekly-widget): the same
//! two rows, dot and warnings, but nothing of the app's own is loaded with it, so the Storage
//! keys (Data.mc) and colours (Palette.mc) are written out here. The gradient and the smaller
//! layouts go: these screens have 64 colours and 151 to 191 pixels.
(:glance)
class LightGlance extends WatchUi.GlanceView {

    const DIM = 0xAAAAAA;
    const TRACK = 0x555555;
    const WARN = 0xFFAA00;
    //! The dot's or hours' right edge, in per cent: the round screen cuts off more at the list's top.
    const RIGHT = 80;

    public function initialize() {
        GlanceView.initialize();
    }

    private function goal(key as String, missing as Number) as Number {
        var value = Application.Properties.getValue(key);
        return value instanceof Number && value > 0 ? value : missing;
    }

    //! The stored figure at `at`, 0 once a new week has begun since the last update.
    private function kept(key as String, at as Number) as Number {
        var stored = Application.Storage.getValue(key);
        return !(stored instanceof Array) || stored.size() <= at
            || Time.today().value() - (stored[0] as Number) >= 7 * 86400 - 3600 ? 0 : stored[at] as Number;
    }

    private function problem(synced as Number) as String? {
        var key = Application.Properties.getValue("apiKey");
        if (!(key instanceof String) || key.length() == 0) {
            return "No Garmin key";
        }
        // Of the key Garmin refused, not of a new one pasted since. Spaces round it only hide this.
        var refused = Application.Storage.getValue("refused");
        if (refused instanceof Array && (refused[0] as Number) == key.hashCode()) {
            return "Key refused";
        }
        if (synced == 0) {
            return "Open to update";
        }
        var none = Application.Storage.getValue("nosteps");
        return none instanceof Number && none == 1 ? "No steps" : null;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        var w = dc.getWidth();
        var total = kept("glance", 1);
        var goalPoints = goal("weeklyGoal", 600);
        var today = kept("glance", 3) == Time.today().value() ? kept("glance", 2) : 0;
        var sleepGoal = goal("sleepGoal", 0);
        var when = Application.Storage.getValue("synced");
        var synced = when instanceof Number ? when : 0;
        var words = problem(synced);
        var reached = total >= goalPoints;
        var font = h >= 80 ? Graphics.FONT_TINY : Graphics.FONT_XTINY;
        var y = (words != null ? [13, 30, 49, 66] : [18, 38, 64, 84]) as Array<Number>;
        if (sleepGoal == 0) {
            // The bar goes under the dot or hours, and over any words.
            y = [words != null ? 22 : 28, words != null ? 52 : 70, 0, 0] as Array<Number>;
        }
        var r = h * 8 / 100;
        var thick = h / 12;
        var by = h * y[0] / 100;
        Signs.runner(dc, r, by, r);
        figure(dc, r * 2 + 4, by, font, total, goalPoints, reached ? 0x55FFAA : Graphics.COLOR_WHITE);
        var count = (goalPoints + 49) / 50;
        for (var i = 0; i < count; i++) {
            var x = w * i / count;
            var width = w * (i + 1) / count - x - (w / count >= 4 ? 2 : 1);
            var lit = total - i * 50;
            bar(dc, x, h * y[1] / 100, width, lit <= 0 ? 0 : (lit < 50 ? width * lit / 50 + 1 : width), thick,
                reached ? 0x55FFAA : (lit > today ? 0x0055AA : 0x55AAFF));
        }
        if (sleepGoal > 0) {
            var slept = kept("sleep", 1);
            var my = h * y[2] / 100;
            Signs.moon(dc, r, my, r);
            figure(dc, r * 2 + 4, my, font, slept, sleepGoal, Graphics.COLOR_WHITE);
            bar(dc, 0, h * y[3] / 100, w, w * (slept < sleepGoal ? slept : sleepGoal) / sleepGoal, thick, Signs.MOON);
        }
        if (words != null) {
            dc.setColor(WARN, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, 0, h * 87 / 100, Graphics.FONT_XTINY, words, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        var hours = (Time.now().value() - synced) / 3600;
        if (hours >= 24) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, w * RIGHT / 100, h * 51 / 100, Graphics.FONT_XTINY, hours < 100 ? hours + "h" : hours / 24 + "d",
                Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        dc.setColor(hours < 2 ? 0x00AA55 : WARN, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(w * RIGHT / 100 - 3, h * 51 / 100, 3);
    }

    private function figure(dc as Graphics.Dc, x as Number, y as Number, font as Graphics.FontDefinition, total as Number,
            goal as Number, colour as Number) as Void {
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(colour, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, x, y, font, total.toString(), left);
        dc.setColor(DIM, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, x + dc.getTextWidthInPixels(total.toString(), font) + 3, y, Graphics.FONT_XTINY, "/ " + goal, left);
    }

    private function bar(dc as Graphics.Dc, x as Number, y as Number, width as Number, lit as Number, thick as Number,
            colour as Number) as Void {
        dc.setColor(TRACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x, y - 1, width, 2);
        if (lit > 0) {
            dc.setColor(colour, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x, y - thick / 2, lit, thick);
        }
    }
}
