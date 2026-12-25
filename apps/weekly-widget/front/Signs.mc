import Toybox.Graphics;
import Toybox.Lang;

//! The signs for activity and sleep, `r` their half height, for both the front screen and the
//! light glance. The colours are written out since that glance has no room for Palette.mc.
(:glance)
module Signs {

    const BOLT = 0x55AAFF;
    const MOON = 0xAA55FF;

    function bolt(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        dc.setColor(BOLT, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[x + r / 3, y - r], [x - r * 2 / 3, y + r / 5], [x - r / 10, y + r / 5],
            [x - r / 3, y + r], [x + r * 2 / 3, y - r / 5], [x + r / 10, y - r / 5]] as Array<Graphics.Point2D>);
    }

    //! A crescent: a disc with another cut out of it, since the screen behind it is black.
    function moon(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        dc.setColor(MOON, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, r);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + r * 2 / 3, y - r * 2 / 3, r);
    }
}
