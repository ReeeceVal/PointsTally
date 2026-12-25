import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;

//! apps/weekly/source/Draw.mc for the watch checks: it also prints each text's box as
//! TEXT,<left>,<top>,<width>,<height>,<words>, which tools/watches/check.py measures.
(:glance)
module Draw {

    function text(dc as Graphics.Dc, x as Number, y as Number, font as Graphics.FontDefinition, words as String,
            justify as Number) as Void {
        dc.drawText(x, y, font, words, justify);
        var size = dc.getTextDimensions(words, font);
        var left = (justify & Graphics.TEXT_JUSTIFY_CENTER) != 0 ? x - size[0] / 2
            : ((justify & Graphics.TEXT_JUSTIFY_LEFT) != 0 ? x : x - size[0]);
        var top = (justify & Graphics.TEXT_JUSTIFY_VCENTER) != 0 ? y - size[1] / 2 : y;
        var line = words;
        var end = line.find("\n");
        while (end != null) {
            line = line.substring(0, end) + " " + line.substring(end + 1, line.length());
            end = line.find("\n");
        }
        System.println("TEXT," + left + "," + top + "," + size[0] + "," + size[1] + "," + line);
    }
}
