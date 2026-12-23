import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

//! "200 / 800", a bar of 50-point tiles, and how old that is or what's wrong. It draws figures
//! stored by the last sync, so it loads no rule code.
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

    public function onUpdate(dc as Graphics.Dc) as Void {
        var now = figures(Data.list(Data.KEY_GLANCE), Time.today().value());
        var total = now[0];
        var goal = Data.goal();
        var reached = total >= goal;
        var w = dc.getWidth();
        var h = dc.getHeight();
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;

        var text = total.format("%d");
        var y = h * 22 / 100;
        dc.setColor(reached ? Palette.GOAL_TODAY : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, y, Graphics.FONT_SMALL, text, left);
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getTextWidthInPixels(text, Graphics.FONT_SMALL) + 4, y, Graphics.FONT_XTINY,
            "/ " + goal.format("%d") + " points", left);

        var tiles = (goal + BLOCK - 1) / BLOCK;
        var thick = h * 14 / 100;
        var middle = h * 52 / 100;
        for (var i = 0; i < tiles; i++) {
            var x = w * i / tiles;
            var width = w * (i + 1) / tiles - x;
            width -= width >= 6 ? 2 : (width >= 3 ? 1 : 0);
            var from = i * BLOCK;
            if (from < total) {
                dc.setColor(reached ? Palette.GOAL_MET : (from < total - now[1] ? Palette.WEEK : Palette.TODAY),
                    Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(x, middle - thick / 2, width, thick, 3);
            } else {
                dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(x, middle - 2, width, 4);
            }
        }

        dc.setColor(Data.needsUser() ? Palette.PENDING : Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, h * 81 / 100, Graphics.FONT_XTINY, Data.status(), left);
    }
}
