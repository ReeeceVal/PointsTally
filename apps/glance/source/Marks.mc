import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

//! Small marks drawn from lines and arcs (ROADMAP #040), since the watch's fonts have no "✓" and
//! the app uses no bitmaps: the tick that says what counted, the tally mark, and the week
//! view's progress arcs. App only: the glance draws its own tick rather than load this.
module Marks {

    //! The width of the ring on the week, widget and welcome screens.
    const RING_PEN = 14;

    //! A tick `size` pixels wide, its middle at `y`. Returns its width, for what follows it.
    function tick(dc as Graphics.Dc, x as Number, y as Number, size as Number, color as Number) as Number {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(size >= 12 ? 3 : 2);
        var foot = x + size * 2 / 5;
        dc.drawLine(x, y, foot, y + size * 2 / 5);
        dc.drawLine(foot, y + size * 2 / 5, x + size, y - size / 2);
        dc.setPenWidth(1);
        return size;
    }

    //! The tally mark, four strokes and a slash, `size` pixels high and centred on (cx, cy).
    function tally(dc as Graphics.Dc, cx as Number, cy as Number, size as Number, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(size >= 24 ? 3 : 2);
        var pitch = size / 4;
        var top = cy - size / 2;
        var x = cx - pitch * 3 / 2;
        for (var i = 0; i < 4; i++) {
            dc.drawLine(x + i * pitch, top, x + i * pitch, top + size);
        }
        dc.drawLine(x - pitch / 2, top + size * 3 / 4, x + pitch * 7 / 2, top + size / 4);
        dc.setPenWidth(1);
    }

    //! The burst's sparks at the top of the ring, flying inwards as `k` goes from 0 to 1000.
    function sparks(dc as Graphics.Dc, cx as Number, cy as Number, k as Number) as Void {
        var size = 4 - 3 * k / 1000;
        var reach = 8 + 48 * k / 1000;
        dc.setColor(k < 500 ? Palette.GOAL : Palette.SECOND_LAP, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < 9; i++) {
            var a = Math.toRadians(90 + (i - 4) * 18);
            dc.fillCircle(cx + (reach * Math.cos(a)).toNumber(), cy + (reach * Math.sin(a)).toNumber(), size);
        }
    }

    //! An arc from `from` to `to` points of `goal`, clockwise from the top, capped at one lap,
    //! in the pen width already set.
    function arc(dc as Graphics.Dc, cx as Number, cy as Number, r as Number, from as Number, to as Number,
                 goal as Number, color as Number) as Void {
        if (to <= from || goal <= 0) {
            return;
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        if (to - from >= goal) {
            dc.drawCircle(cx, cy, r);
            return;
        }
        var start = 90 - 360 * from / goal;
        var end = 90 - 360 * to / goal;
        if (start - end < 1) {
            end = start - 1;
        }
        dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, start, end);
    }
}
