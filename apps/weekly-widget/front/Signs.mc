import Toybox.Graphics;
import Toybox.Lang;

//! The signs for exercise and sleep, `r` their half height, for both the front screen and the
//! light glance. The colours are written out since that glance has no room for Palette.mc.
(:glance)
module Signs {

    const EXERCISE = 0x55AAFF;
    const MOON = 0xAA55FF;

    //! A running man, Weekly Points' own (WeeklyGlance.runner), each limb in per cent of `r`: its
    //! width, then the points it runs through. In lines and discs, which take less memory than its
    //! polygons, and on whole pixels, since these screens don't smooth edges.
    function runner(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        var limbs = [
            [34, 12, -36, -8, 14],
            [24, 12, -38, 42, -6, 78, -20],
            [24, 10, -40, -34, -40, -56, -4],
            [28, -4, 14, 36, 32, 24, 86],
            [28, -8, 14, -30, 58, -82, 60]
        ] as Array<Array<Number>>;
        dc.setColor(EXERCISE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + part(36, r), y - part(76, r), 23 * r / 100);
        for (var i = 0; i < limbs.size(); i++) {
            var limb = limbs[i];
            // Rounded down: a pixel more closes the gaps between his limbs.
            var pen = limb[0] * r / 100;
            pen = pen < 1 ? 1 : pen;
            dc.setPenWidth(pen);
            for (var j = 1; j < limb.size(); j += 2) {
                var toX = x + part(limb[j], r);
                var toY = y + part(limb[j + 1], r);
                if (pen > 2) {
                    dc.fillCircle(toX, toY, (pen - 1) / 2);
                }
                if (j > 1) {
                    dc.drawLine(x + part(limb[j - 2], r), y + part(limb[j - 1], r), toX, toY);
                }
            }
        }
        dc.setPenWidth(1);
    }

    //! `percent` of `r`, to the nearest pixel.
    function part(percent as Number, r as Number) as Number {
        return (percent * r + (percent < 0 ? -50 : 50)) / 100;
    }

    //! A crescent: a disc with another cut out of it, since the screen behind it is black.
    function moon(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        dc.setColor(MOON, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, r);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + r * 2 / 3, y - r * 2 / 3, r);
    }
}
