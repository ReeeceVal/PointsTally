import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

//! "200 / 800", a bar of 50-point tiles, with a sleep goal a slimmer bar for the week's sleep, and
//! how old that is or what's wrong. It draws figures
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

    //! The week's estimated sleep total, 0 once a new week has begun since the last update.
    static function sleep(stored as Array, today as Number) as Number {
        return stored.size() < 2 || today - (stored[0] as Number) >= 7 * 86400 - 3600 ? 0 : stored[1] as Number;
    }

    //! "Sleep ~289" and a thin bar, which leaves the points the glance's main line. The figure is on
    //! the left, since the round screen can cut the right end.
    private function drawSleep(dc as Graphics.Dc, goal as Number, y as Number) as Void {
        var total = sleep(Data.list(Data.KEY_SLEEP), Time.today().value());
        var tiny = Graphics.FONT_XTINY;
        var text = "Sleep ~" + total;
        var from = dc.getTextWidthInPixels(text, tiny) + 8;
        var to = dc.getWidth();
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, y, tiny, text, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(from, y - 3, to - from, 6, 3);
        var width = (to - from) * (total < goal ? total : goal) / goal;
        if (width > 0) {
            dc.setColor(Palette.MANUAL, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(from, y - 3, width < 6 ? 6 : width, 6, 3);
        }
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
        var sleepGoal = Data.sleepGoal();
        var y = h * (sleepGoal > 0 ? 16 : 22) / 100;
        dc.setColor(reached ? Palette.GOAL_TODAY : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, y, Graphics.FONT_SMALL, text, left);
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getTextWidthInPixels(text, Graphics.FONT_SMALL) + 4, y, Graphics.FONT_XTINY,
            "/ " + goal.format("%d") + (sleepGoal > 0 ? "" : " pts"), left);

        var tiles = (goal + BLOCK - 1) / BLOCK;
        var thick = h * (sleepGoal > 0 ? 11 : 14) / 100;
        var middle = h * (sleepGoal > 0 ? 39 : 52) / 100;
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

        if (sleepGoal > 0) {
            drawSleep(dc, sleepGoal, h * 60 / 100);
        }
        dc.setColor(Data.needsUser() ? Palette.PENDING : Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, h * (sleepGoal > 0 ? 86 : 81) / 100, Graphics.FONT_XTINY, Data.status(), left);
    }
}
