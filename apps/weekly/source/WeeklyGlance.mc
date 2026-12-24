import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Time;
import Toybox.WatchUi;

//! When the dot changes, in hours without an update: green, orange, then the hours in red.
(:glance)
module Age {
    const ORANGE = 2;
    const RED = 24;

    //! "26h", in days from 100 hours, or null while the update is recent enough for a dot.
    function late(seconds as Number) as String? {
        var hours = seconds / 3600;
        return hours < RED ? null : (hours < 100 ? hours + "h" : hours / 24 + "d");
    }
}

//! "200 / 800" over a bar of 50-point tiles, with a sleep goal an equal row for the week's sleep,
//! and a dot for how old that is, or what's wrong in words. It draws figures stored by the last
//! sync, so it loads no rule code.
(:glance)
class WeeklyGlance extends WatchUi.GlanceView {

    const BLOCK = 50;

    public function initialize() {
        GlanceView.initialize();
    }

    //! [total, today's share], 0 once a new week has begun since the last update.
    static function figures(stored as Array, today as Number) as Array<Number> {
        if (stored.size() < 4 || today - (stored[Data.G_WEEK] as Number) >= 7 * 86400 - 3600) {
            return [0, 0] as Array<Number>;
        }
        var share = stored[Data.G_DAY] == today ? stored[Data.G_TODAY] as Number : 0;
        return [stored[Data.G_TOTAL] as Number, share] as Array<Number>;
    }

    //! The week's estimated sleep total, 0 once a new week has begun since the last update.
    static function sleep(stored as Array, today as Number) as Number {
        return stored.size() < 2 || today - (stored[0] as Number) >= 7 * 86400 - 3600 ? 0 : stored[1] as Number;
    }

    //! Where the bars end, in per cent of the width.
    const BAR = 96;
    //! The dot's right edge and its middle: half way down is the furthest right that the round
    //! screen shows both at the top and at the bottom of the list.
    const DOT_Y = 51;
    const RIGHT = 86;
    //! The dot's radius.
    const DOT = 4;
    //! The two rows' bars, in per cent of the height.
    const THICK = 8;
    //! The ends of the sleep bar's gradient, either side of Palette.MANUAL.
    const DEEP = 0x4A12B8;
    const LIGHT = 0xC070FF;

    public function onUpdate(dc as Graphics.Dc) as Void {
        var now = figures(Data.list(Data.KEY_GLANCE), Time.today().value());
        var goal = Data.goal();
        var reached = now[0] >= goal;
        var colour = reached ? Palette.GOAL_TODAY : Graphics.COLOR_WHITE;
        var h = dc.getHeight();
        dc.setAntiAlias(true);
        var sleepGoal = Data.sleepGoal();
        // Words only for what the user has to fix; they need a line of their own.
        var problem = Data.problem();
        // The bars run on above and below the dot, and may lose their ends to the round screen.
        var to = dc.getWidth() * BAR / 100;
        if (problem == null) {
            status(dc, h * DOT_Y / 100);
        }
        if (sleepGoal > 0) {
            // Two equal rows. Sleep never turns green: its total is an estimate.
            var slept = sleep(Data.list(Data.KEY_SLEEP), Time.today().value());
            var y = (problem == null ? [18, 38, 64, 84] : [13, 30, 49, 66]) as Array<Number>;
            var r = h * 8 / 100;
            var end = figure(dc, h * y[0] / 100, Graphics.FONT_TINY, now[0], goal, "", colour);
            bolt(dc, end + r + 6, h * y[0] / 100, r);
            tiles(dc, to, h * y[1] / 100, h * THICK / 100, now[0], now[1], goal,
                reached ? Palette.GOAL_TODAY : Palette.WEEK, reached ? Palette.GOAL_TODAY : Palette.TODAY);
            end = figure(dc, h * y[2] / 100, Graphics.FONT_TINY, slept, sleepGoal, "", Graphics.COLOR_WHITE);
            moon(dc, end + r + 6, h * y[2] / 100, r);
            smooth(dc, to, h * y[3] / 100, h * THICK / 100, slept, sleepGoal);
        } else {
            figure(dc, h * (problem == null ? 32 : 22) / 100, Graphics.FONT_SMALL, now[0], goal, " pts", colour);
            tiles(dc, to, h * (problem == null ? 66 : 52) / 100, h * 14 / 100, now[0], now[1], goal,
                reached ? Palette.GOAL_MET : Palette.WEEK, reached ? Palette.GOAL_MET : Palette.TODAY);
        }
        if (problem != null) {
            dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
            dc.drawText(0, h * (sleepGoal > 0 ? 87 : 81) / 100, Graphics.FONT_XTINY, problem,
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }

    //! How fresh the figures are: a small green or orange dot, or the hours in red.
    private function status(dc as Graphics.Dc, y as Number) as Void {
        var age = Time.now().value() - Data.number(Data.KEY_SYNCED, 0);
        var right = dc.getWidth() * RIGHT / 100;
        var text = Age.late(age);
        if (text != null) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(right, y, Graphics.FONT_XTINY, text, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        dc.setColor(age < Age.ORANGE * 3600 ? Palette.GOAL : Palette.PENDING, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(right - DOT, y, DOT);
    }

    //! "450 / 800", the total larger than its goal. Returns where it ends.
    private function figure(dc as Graphics.Dc, y as Number, font as Graphics.FontDefinition,
            total as Number, goal as Number, unit as String, colour as Number) as Number {
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(colour, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, y, font, total.format("%d"), left);
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        var x = dc.getTextWidthInPixels(total.format("%d"), font) + 4;
        var of = "/ " + goal + unit;
        dc.drawText(x, y, Graphics.FONT_XTINY, of, left);
        return x + dc.getTextWidthInPixels(of, Graphics.FONT_XTINY);
    }

    //! A tile for each BLOCK of the goal, the last one lit as far as the total goes, those of
    //! the newest `share` in their own colour.
    private function tiles(dc as Graphics.Dc, w as Number, middle as Number, thick as Number,
            total as Number, share as Number, goal as Number, colour as Number, newest as Number) as Void {
        var count = (goal + BLOCK - 1) / BLOCK;
        for (var i = 0; i < count; i++) {
            var x = w * i / count;
            var width = w * (i + 1) / count - x;
            width -= width >= 6 ? 2 : (width >= 3 ? 1 : 0);
            var lit = total - i * BLOCK;
            if (lit < BLOCK) {
                dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(x, middle - 2, width, 4);
            }
            if (lit > 0) {
                dc.setColor(lit > share ? colour : newest, Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(x, middle - thick / 2, lit < BLOCK ? width * lit / BLOCK + 1 : width, thick, 3);
            }
        }
    }

    //! Sleep's bar, without steps, since any total is possible. Its colour runs from dark to
    //! bright over the lit part, a pixel at a time, as Garmin's own glances do.
    private function smooth(dc as Graphics.Dc, w as Number, middle as Number, thick as Number,
            total as Number, goal as Number) as Void {
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(0, middle - 2, w, 4);
        var length = w * (total < goal ? total : goal) / goal;
        for (var i = 0; i < length; i++) {
            dc.setColor(mix(DEEP, LIGHT, i * 256 / length), Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(i, middle - thick / 2, 1, thick);
        }
    }

    //! The colour `part` 256ths of the way from `a` to `b`.
    static function mix(a as Number, b as Number, part as Number) as Number {
        var out = 0;
        for (var shift = 0; shift <= 16; shift += 8) {
            var low = (a >> shift) & 0xFF;
            out |= (low + (((b >> shift) & 0xFF) - low) * part / 256) << shift;
        }
        return out;
    }

    //! Activity's sign, `r` its half height.
    private function bolt(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        dc.setColor(Palette.TODAY, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[x + r / 3, y - r], [x - r * 2 / 3, y + r / 5], [x - r / 10, y + r / 5],
            [x - r / 3, y + r], [x + r * 2 / 3, y - r / 5], [x + r / 10, y - r / 5]] as Array<Graphics.Point2D>);
    }

    //! Sleep's sign, a crescent, drawn as one shape since the glance's background isn't plain: most
    //! of a circle, and back between the same tips along a second one, up and to the right.
    private function moon(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        var points = [] as Array<Graphics.Point2D>;
        for (var i = 0; i <= 10; i++) {
            arcPoint(points, x, y, r, 15 + i * 24);
        }
        // The tips are 120 degrees apart, so the same radius from this centre passes through both.
        var off = r * 0.707;
        for (var i = 0; i <= 6; i++) {
            arcPoint(points, x + off, y - off, r, 195 - i * 20);
        }
        dc.setColor(Palette.MANUAL, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(points);
    }

    //! Adds the point `degrees` clockwise from the right on a circle.
    private function arcPoint(points as Array<Graphics.Point2D>, x as Numeric, y as Numeric, r as Number, degrees as Number) as Void {
        var a = Math.toRadians(degrees);
        points.add([x + r * Math.cos(a), y + r * Math.sin(a)] as Graphics.Point2D);
    }
}
