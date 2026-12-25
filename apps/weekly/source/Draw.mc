import Toybox.Graphics;
import Toybox.Lang;

//! The one way the app draws text (many-watches). The watch checks build swaps this module for
//! one that also prints where each text went (tools/watches/Draw.mc), so a text that runs off a
//! screen or into another is found on every watch without looking at each one.
(:glance, :plainText)
module Draw {

    function text(dc as Graphics.Dc, x as Number, y as Number, font as Graphics.FontDefinition, words as String,
            justify as Number) as Void {
        dc.drawText(x, y, font, words, justify);
    }
}
