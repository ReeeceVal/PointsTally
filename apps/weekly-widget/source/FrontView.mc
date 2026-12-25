import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Time;
import Toybox.WatchUi;

//! The widget as the watch's widget list shows it: Weekly Points' glance over a whole screen, the
//! points' row over sleep's. It draws the stored figures only. Swipes, Up and Down move through
//! the watch's list there and never reach the app; a tap or Start opens the week, whose pages
//! take them.
class FrontView extends WatchUi.View {

    const BLOCK = 50;

    public function initialize() {
        View.initialize();
    }

    //! The stored figure, 0 once a new week has begun since the last update.
    private function kept(stored as Array, at as Number, today as Number) as Number {
        return stored.size() <= at || today - (stored[0] as Number) >= 7 * 86400 - 3600 ? 0 : stored[at] as Number;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var today = Time.today().value();
        var stored = Data.list(Data.KEY_GLANCE);
        var total = kept(stored, Data.G_TOTAL, today);
        var share = stored.size() > Data.G_DAY && stored[Data.G_DAY] == today ? kept(stored, Data.G_TODAY, today) : 0;
        var goal = Data.goal();
        var reached = total >= goal;
        var sleepGoal = Data.sleepGoal();
        var colour = reached ? Palette.GOAL_TODAY : Graphics.COLOR_WHITE;
        if (sleepGoal > 0) {
            row(dc, 25, total, goal, colour, true);
            tiles(dc, 39, total, share, goal, reached);
            row(dc, 55, kept(Data.list(Data.KEY_SLEEP), 1, today), sleepGoal, Graphics.COLOR_WHITE, false);
            bar(dc, 69, kept(Data.list(Data.KEY_SLEEP), 1, today), sleepGoal);
        } else {
            row(dc, 38, total, goal, colour, true);
            tiles(dc, 54, total, share, goal, reached);
        }
        Page.status(dc, Data.status(), Data.needsUser());
    }

    //! The sign, the total and its goal, centred together `per` cent down.
    private function row(dc as Graphics.Dc, per as Number, total as Number, goal as Number, colour as Number, points as Boolean) as Void {
        var y = Page.y(dc, per);
        var r = Page.scaled(dc, 17);
        var gap = Page.scaled(dc, 10);
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        var fonts = [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY] as Array<Graphics.FontDefinition>;
        var font = fonts[0];
        var width = 0;
        var under = "/ " + goal;
        for (var i = 0; i < fonts.size(); i++) {
            font = fonts[i];
            width = 2 * r + gap + dc.getTextWidthInPixels(total.toString(), font) + gap / 2
                + dc.getTextWidthInPixels(under, Graphics.FONT_XTINY);
            if (width <= Page.room(dc, per - 5) && dc.getFontHeight(font) * Page.LETTERS / 100 <= Page.y(dc, 15)) {
                break;
            }
        }
        var x = (dc.getWidth() - width) / 2;
        if (points) {
            bolt(dc, x + r, y, r);
        } else {
            moon(dc, x + r, y, r);
        }
        x += 2 * r + gap;
        dc.setColor(colour, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, x, y, font, total.toString(), left);
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, x + dc.getTextWidthInPixels(total.toString(), font) + gap / 2, y, Graphics.FONT_XTINY, under, left);
    }

    private function thick(dc as Graphics.Dc) as Number {
        return Page.scaled(dc, 16);
    }

    //! A tile for each BLOCK of the goal, as the glance's.
    private function tiles(dc as Graphics.Dc, per as Number, total as Number, share as Number, goal as Number, reached as Boolean) as Void {
        var w = Page.y(dc, 72);
        var left = (dc.getWidth() - w) / 2;
        var top = Page.y(dc, per) - thick(dc) / 2;
        var track = Page.scaled(dc, 7);
        var count = (goal + BLOCK - 1) / BLOCK;
        for (var i = 0; i < count; i++) {
            var x = w * i / count;
            var width = w * (i + 1) / count - x;
            width -= width >= 6 ? 2 : (width >= 3 ? 1 : 0);
            var lit = total - i * BLOCK;
            if (lit < BLOCK) {
                dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(left + x, top + (thick(dc) - track) / 2, width, track);
            }
            if (lit > 0) {
                dc.setColor(reached ? Palette.GOAL_TODAY : (lit > share ? Palette.WEEK : Palette.TODAY), Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(left + x, top, lit < BLOCK ? width * lit / BLOCK + 1 : width, thick(dc), 2);
            }
        }
    }

    //! Sleep's bar, without steps, as the glance's.
    private function bar(dc as Graphics.Dc, per as Number, total as Number, goal as Number) as Void {
        var w = Page.y(dc, 72);
        var left = (dc.getWidth() - w) / 2;
        var top = Page.y(dc, per) - thick(dc) / 2;
        var track = Page.scaled(dc, 7);
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(left, top + (thick(dc) - track) / 2, w, track);
        dc.setColor(Palette.MANUAL, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(left, top, w * (total < goal ? total : goal) / goal, thick(dc));
    }

    private function bolt(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        dc.setColor(Palette.TODAY, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[x + r / 3, y - r], [x - r * 2 / 3, y + r / 5], [x - r / 10, y + r / 5],
            [x - r / 3, y + r], [x + r * 2 / 3, y - r / 5], [x + r / 10, y - r / 5]] as Array<Graphics.Point2D>);
    }

    //! A crescent: a disc with another cut out of it, since the screen behind it is black.
    private function moon(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        dc.setColor(Palette.MANUAL, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, r);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + r * 2 / 3, y - r * 2 / 3, r);
    }
}

class FrontInput extends WatchUi.BehaviorDelegate {

    private var _screen as WeekScreen;

    public function initialize(screen as WeekScreen) {
        BehaviorDelegate.initialize();
        _screen = screen;
    }

    public function onSelect() as Boolean {
        _screen.sync();
        WatchUi.pushView(_screen, new WeekInput(_screen), WatchUi.SLIDE_LEFT);
        return true;
    }
}
