import Toybox.Graphics;
import Toybox.Lang;

//! Small marks drawn from lines and arcs (ROADMAP #040), since the watch's fonts have no "✓" and
//! the app uses no bitmaps: the tick that says what counted, the tally mark, and the progress
//! arcs the glance's ring and the week view share.
(:glance)
module Marks {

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

    //! The same arc in dashes, for pending points: never filled (ROADMAP #040).
    function dashedArc(dc as Graphics.Dc, cx as Number, cy as Number, r as Number, from as Number, to as Number,
                       goal as Number, color as Number) as Void {
        if (to <= from || goal <= 0) {
            return;
        }
        if (to - from > goal) {
            to = from + goal;
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var start = 90 - 360 * from / goal;
        var end = 90 - 360 * to / goal;
        for (var a = start; a > end; a -= 14) {
            var b = a - 8 > end ? a - 8 : end;
            if (a - b >= 1) {
                dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, a, b);
            }
        }
    }
}
