import Toybox.Graphics;
import Toybox.Lang;

//! Small marks drawn from lines and arcs (ROADMAP #040), since the watch's fonts have no "✓" and
//! the app uses no bitmaps: the tick that says what counted, the tally mark, and the week
//! view's progress arcs. App only: the glance draws its own tick rather than load this.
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
}
