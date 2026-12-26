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

//! Which letters and bars the glance has the height for (#022). A row is its figures over its bar;
//! `gap` is the least distance between their middles, in per cent of the glance's height.
(:glance)
module GlanceRows {

    //! How much of a font's height its digits fill, in per cent.
    const DIGITS = 64;

    function fits(height as Number, font as Number, thick as Number, gap as Number) as Boolean {
        return font * DIGITS / 200 + thick / 2 + 1 <= height * gap / 100;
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

    //! [total, today's share, the part that rests on estimates], 0 once a new week has begun since
    //! the last update.
    static function figures(stored as Array, today as Number) as Array<Number> {
        if (stored.size() < 4 || today - (stored[Data.G_WEEK] as Number) >= 7 * 86400 - 3600) {
            return [0, 0, 0] as Array<Number>;
        }
        var share = stored[Data.G_DAY] == today ? stored[Data.G_TODAY] as Number : 0;
        // An update of the app draws what the build before it stored, which had no estimates.
        var guess = stored.size() > Data.G_GUESS ? stored[Data.G_GUESS] as Number : 0;
        return [stored[Data.G_TOTAL] as Number, share, guess] as Array<Number>;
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
        // Estimates count in the total, but only Garmin's figures reach the goal.
        var reached = now[0] - now[2] >= goal;
        var colour = reached ? Palette.GOAL_TODAY : Graphics.COLOR_WHITE;
        var h = dc.getHeight();
        dc.setAntiAlias(true);
        var sleepGoal = Data.sleepGoal();
        // Words only for what the user has to fix; they need a line of their own.
        var problem = Data.problem();
        // The bars run on above and below the dot, and may lose their ends to the round screen.
        var to = dc.getWidth() * BAR / 100;
        var free = problem == null ? status(dc, h * DOT_Y / 100) : dc.getWidth();
        if (sleepGoal > 0) {
            // Two equal rows. Sleep never turns green: its total is an estimate.
            var slept = sleep(Data.list(Data.KEY_SLEEP), Time.today().value());
            both(dc, now, goal, colour, slept, sleepGoal, problem != null, to, free);
        } else {
            var unit = width(dc, Graphics.FONT_SMALL, now[0], goal) + dc.getTextWidthInPixels(" pts", Graphics.FONT_XTINY) <= free ? " pts" : "";
            figure(dc, 0, h * (problem == null ? 32 : 22) / 100, Graphics.FONT_SMALL, now[0], goal, unit, colour);
            tiles(dc, to, h * (problem == null ? 66 : 52) / 100, h * 14 / 100, now, goal,
                reached ? Palette.GOAL_MET : Palette.WEEK, reached ? Palette.GOAL_MET : Palette.TODAY);
        }
        if (problem != null) {
            say(dc, h * (sleepGoal > 0 ? 87 : 81) / 100, problem);
        }
    }

    //! What the user has to fix, in fewer words where they don't fit.
    protected function say(dc as Graphics.Dc, y as Number, problem as String) as Void {
        dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, 0, y, Graphics.FONT_XTINY, Short.fit(dc, problem, dc.getWidth()),
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    //! The points' row over sleep's. Where there's no room for it all, smaller letters come first,
    //! then the signs go, then the bars; the figures and goals always stay (#022).
    private function both(dc as Graphics.Dc, now as Array<Number>, goal as Number, colour as Number, slept as Number,
            sleepGoal as Number, words as Boolean, to as Number, free as Number) as Void {
        var h = dc.getHeight();
        var thick = h * THICK / 100;
        var y = (words ? [13, 30, 49, 66] : [18, 38, 64, 84]) as Array<Number>;
        var font = Graphics.FONT_TINY;
        if (!GlanceRows.fits(h, dc.getFontHeight(font), thick, y[1] - y[0])) {
            font = Graphics.FONT_XTINY;
        }
        var bars = GlanceRows.fits(h, dc.getFontHeight(font), thick, y[1] - y[0]);
        if (!bars) {
            y = (words ? [16, 0, 50, 0] : [27, 0, 73, 0]) as Array<Number>;
        }
        var r = h * 8 / 100;
        var from = r * 2 + space(h, 6);
        // Sleep's row passes close under the dot, so it ends before it.
        var most = dc.getWidth() - width(dc, font, now[0], goal);
        var under = free - width(dc, font, slept, sleepGoal);
        most = under < most ? under : most;
        if (most < from) {
            from = 0;
        } else {
            runner(dc, r, h * y[0] / 100, r);
            moon(dc, r, h * y[2] / 100, r);
        }
        figure(dc, from, h * y[0] / 100, font, now[0], goal, "", colour);
        figure(dc, from, h * y[2] / 100, font, slept, sleepGoal, "", Graphics.COLOR_WHITE);
        if (bars) {
            var reached = now[0] - now[2] >= goal;
            tiles(dc, to, h * y[1] / 100, thick, now, goal,
                reached ? Palette.GOAL_TODAY : Palette.WEEK, reached ? Palette.GOAL_TODAY : Palette.TODAY);
            smooth(dc, to, h * y[3] / 100, thick, slept, sleepGoal);
        }
    }

    //! A gap that is `px` on the vivoactive 5's glance, 141 pixels high.
    private function space(h as Number, px as Number) as Number {
        var gap = (h * px + 70) / 141;
        return gap < 2 ? 2 : gap;
    }

    //! How fresh the figures are: a small green or orange dot, or the hours in red. Returns the
    //! left edge of whichever it is.
    private function status(dc as Graphics.Dc, y as Number) as Number {
        var age = Time.now().value() - Data.number(Data.KEY_SYNCED, 0);
        var right = dc.getWidth() * RIGHT / 100;
        var text = Age.late(age);
        if (text != null) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, right, y, Graphics.FONT_XTINY, text, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            return right - dc.getTextWidthInPixels(text, Graphics.FONT_XTINY);
        }
        var dot = space(dc.getHeight(), DOT);
        dc.setColor(age < Age.ORANGE * 3600 ? Palette.GOAL : Palette.PENDING, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(right - dot, y, dot);
        return right - 2 * dot;
    }

    //! "450 / 800", the total larger than its goal.
    private function figure(dc as Graphics.Dc, x as Number, y as Number, font as Graphics.FontDefinition,
            total as Number, goal as Number, unit as String, colour as Number) as Void {
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(colour, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, x, y, font, total.format("%d"), left);
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, x + dc.getTextWidthInPixels(total.format("%d"), font) + space(dc.getHeight(), 4), y,
            Graphics.FONT_XTINY, "/ " + goal + unit, left);
    }

    //! How wide figure() draws without a unit.
    private function width(dc as Graphics.Dc, font as Graphics.FontDefinition, total as Number, goal as Number) as Number {
        return dc.getTextWidthInPixels(total.format("%d"), font) + space(dc.getHeight(), 4)
            + dc.getTextWidthInPixels("/ " + goal, Graphics.FONT_XTINY);
    }

    //! A tile for each BLOCK of the goal, the last one lit as far as the total goes, those of
    //! today's share in their own colour, and those that rest on an estimate hollow.
    private function tiles(dc as Graphics.Dc, w as Number, middle as Number, thick as Number,
            now as Array<Number>, goal as Number, colour as Number, newest as Number) as Void {
        var total = now[0];
        var count = (goal + BLOCK - 1) / BLOCK;
        var track = space(dc.getHeight(), 4);
        for (var i = 0; i < count; i++) {
            var x = w * i / count;
            var width = w * (i + 1) / count - x;
            width -= width >= 6 ? 2 : (width >= 3 ? 1 : 0);
            var lit = total - i * BLOCK;
            if (lit < BLOCK) {
                dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(x, middle - track / 2, width, track);
            }
            if (lit > 0) {
                dc.setColor(lit > now[1] ? colour : newest, Graphics.COLOR_TRANSPARENT);
                var long = lit < BLOCK ? width * lit / BLOCK + 1 : width;
                if (lit <= now[2]) {
                    dc.drawRoundedRectangle(x, middle - thick / 2, long, thick, 3);
                } else {
                    dc.fillRoundedRectangle(x, middle - thick / 2, long, thick, 3);
                }
            }
        }
    }

    //! Sleep's bar, without steps, since any total is possible. Its colour runs from dark to
    //! bright over the lit part, a pixel at a time, as Garmin's own glances do. A screen with too
    //! few colours for that gets one.
    private function smooth(dc as Graphics.Dc, w as Number, middle as Number, thick as Number,
            total as Number, goal as Number) as Void {
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        var track = space(dc.getHeight(), 4);
        dc.fillRectangle(0, middle - track / 2, w, track);
        var length = w * (total < goal ? total : goal) / goal;
        if (!Screen.GRADIENTS) {
            dc.setColor(Palette.MANUAL, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(0, middle - thick / 2, length, thick);
            return;
        }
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

    //! Exercise's sign, a running man, `r` half his height. Each line is a limb in per cent of `r`:
    //! half its width, then the points it runs through. Discs round its joints and ends.
    private function runner(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        var limbs = [
            [17, 12, -36, -8, 14],
            [12, 12, -38, 42, -6, 78, -20],
            [12, 10, -40, -34, -40, -56, -4],
            [14, -4, 14, 36, 32, 24, 86],
            [14, -8, 14, -30, 58, -82, 60]
        ] as Array<Array<Number>>;
        var unit = r / 100.0;
        dc.setColor(Palette.TODAY, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + 36 * unit, y - 76 * unit, 23 * unit);
        for (var i = 0; i < limbs.size(); i++) {
            var limb = limbs[i];
            var half = limb[0] * unit;
            for (var j = 1; j < limb.size(); j += 2) {
                var toX = x + limb[j] * unit;
                var toY = y + limb[j + 1] * unit;
                dc.fillCircle(toX, toY, half);
                if (j > 1) {
                    var fromX = x + limb[j - 2] * unit;
                    var fromY = y + limb[j - 1] * unit;
                    var angle = Math.atan2(toY - fromY, toX - fromX);
                    var acrossX = -half * Math.sin(angle);
                    var acrossY = half * Math.cos(angle);
                    dc.fillPolygon([[fromX + acrossX, fromY + acrossY], [toX + acrossX, toY + acrossY],
                        [toX - acrossX, toY - acrossY], [fromX - acrossX, fromY - acrossY]] as Array<Graphics.Point2D>);
                }
            }
        }
    }

    //! Sleep's sign, a crescent, drawn as one shape since the glance's background isn't plain: most
    //! of a circle, and back between the same tips along a second one, up and to the right.
    private function moon(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        var points = [] as Array<Graphics.Point2D>;
        for (var i = 0; i <= 10; i++) {
            arcPoint(points, x, y, r, 20 + i * 23);
        }
        // The tips are 130 degrees apart, so the same radius from this centre passes through both.
        var off = r * 0.6;
        for (var i = 0; i <= 5; i++) {
            arcPoint(points, x + off, y - off, r, 200 - i * 26);
        }
        dc.setColor(Palette.MANUAL, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(points);
    }

    //! Adds the point `degrees` clockwise from the right on a circle, on the nearest pixel: fillPolygon
    //! drops the fractions, which flattened the crescent's lower right on small glances.
    private function arcPoint(points as Array<Graphics.Point2D>, x as Numeric, y as Numeric, r as Number, degrees as Number) as Void {
        var a = Math.toRadians(degrees);
        points.add([Math.round(x + r * Math.cos(a)), Math.round(y + r * Math.sin(a))] as Graphics.Point2D);
    }
}
