import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;

//! What the week and sleep screens share (#022): a ring, a heading, the total, the goal, seven
//! columns and a status, sized to the watch. Everything is a share of the screen. The shares are
//! the vivoactive 5's; a watch whose fonts are larger for its screen gets a smaller total, never a
//! cut one. A rectangular watch gets a bar across the top for the ring, which would only take the
//! corners' room from the text.
module Page {

    const COLUMNS = 7;
    //! The columns' foot and the status, in per cent of the square's height.
    const FOOT = 67;
    const STATUS = 80;
    //! The least height the columns need, in per cent.
    const LEAST = 17;
    //! How much of a font's height its digits and letters fill, in per cent.
    const LETTERS = 64;

    function round() as Boolean {
        return System.getDeviceSettings().screenShape != System.SCREEN_SHAPE_RECTANGLE;
    }

    //! The shorter side, which widths and sizes follow.
    function side(dc as Graphics.Dc) as Number {
        return dc.getWidth() < dc.getHeight() ? dc.getWidth() : dc.getHeight();
    }

    //! `per` cent down the screen.
    function y(dc as Graphics.Dc, per as Number) as Number {
        return dc.getHeight() * per / 100;
    }

    //! A length that is `px` on the vivoactive 5's 390 pixels, at least 1.
    function scaled(dc as Graphics.Dc, px as Number) as Number {
        var length = side(dc) * px / 390;
        return length > 0 ? length : 1;
    }

    //! The width a text has at `per` cent down: inside the ring, or the screen without one.
    function room(dc as Graphics.Dc, per as Number) as Number {
        if (!round()) {
            return dc.getWidth() - scaled(dc, 16);
        }
        return chord(dc, side(dc) * (per - 50) / 100);
    }

    //! The ring's inside, `off` pixels above or below its middle.
    function chord(dc as Graphics.Dc, off as Number) as Number {
        var r = side(dc) / 2 - scaled(dc, 18);
        return 2 * Math.sqrt(r * r - off * off).toNumber();
    }

    function ring(dc as Graphics.Dc, total as Number, goal as Number, colour as Number) as Void {
        var pen = scaled(dc, Marks.RING_PEN);
        if (!round()) {
            var edge = scaled(dc, 24);
            var width = dc.getWidth() - 2 * edge;
            var lit = goal > 0 ? width * (total < goal ? total : goal) / goal : 0;
            dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(edge, pen / 2, width, pen / 2, pen / 4);
            if (lit > 0) {
                dc.setColor(colour, Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(edge, pen / 2, lit, pen / 2, pen / 4);
            }
            return;
        }
        var r = side(dc) / 2 - pen / 2 - scaled(dc, 4);
        dc.setPenWidth(pen);
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(dc.getWidth() / 2, dc.getHeight() / 2, r);
        Marks.arc(dc, dc.getWidth() / 2, dc.getHeight() / 2, r, 0, total, goal, colour);
        dc.setPenWidth(1);
    }

    //! A text in the middle, `per` cent down, in the first of `fonts` that fits the ring there.
    function line(dc as Graphics.Dc, per as Number, fonts as Array<Graphics.FontDefinition>, words as String, colour as Number) as Void {
        var font = fonts[0];
        for (var i = 1; i < fonts.size() && dc.getTextWidthInPixels(words, font) > room(dc, per); i++) {
            font = fonts[i];
        }
        dc.setColor(colour, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, dc.getWidth() / 2, y(dc, per), font, words, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    //! Where the columns stand: the letters under them must stay clear of the status.
    function foot(dc as Graphics.Dc) as Number {
        var tiny = dc.getFontHeight(Graphics.FONT_XTINY);
        var most = y(dc, STATUS) - tiny * LETTERS / 200 - 4 - tiny;
        var usual = y(dc, FOOT);
        return usual < most ? usual : most;
    }

    //! The heading, the total and the line under it. Returns the height left for the columns.
    function head(dc as Graphics.Dc, heading as String, total as Number, colour as Number, under as String, underColour as Number) as Number {
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var tiny = dc.getFontHeight(Graphics.FONT_XTINY);
        var cx = dc.getWidth() / 2;
        var base = foot(dc);
        line(dc, 12, [Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>, heading, Palette.DIM);
        var fonts = [Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD, Graphics.FONT_LARGE, Graphics.FONT_MEDIUM,
            Graphics.FONT_SMALL] as Array<Graphics.FontDefinition>;
        var numberY = y(dc, 25);
        var font = fonts[0];
        var lineY = 0;
        var full = 0;
        for (var i = 0; i < fonts.size(); i++) {
            font = fonts[i];
            var height = dc.getFontHeight(font);
            // Some older watches' digits fill their font's box, so the line needs a gap of its own.
            lineY = numberY + height / 2 + (Graphics.getFontAscent(font) >= height ? tiny / 2 : tiny / 3);
            full = base - lineY - tiny / 2 - 4;
            if (full >= dc.getHeight() * LEAST / 100 && (height + tiny) * LETTERS / 200 <= numberY - y(dc, 12)) {
                break;
            }
        }
        dc.setColor(colour, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, cx, numberY, font, total.format("%d"), center);
        dc.setColor(underColour, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, cx, lineY, Graphics.FONT_XTINY, Short.fit(dc, under, room(dc, lineY * 100 / dc.getHeight())), center);
        return full;
    }

    function columnWidth(dc as Graphics.Dc) as Number {
        return scaled(dc, 22);
    }

    //! The left edge of column `i`.
    function columnX(dc as Graphics.Dc, i as Number) as Number {
        var width = columnWidth(dc);
        var gap = scaled(dc, 12);
        return dc.getWidth() / 2 - (COLUMNS * width + (COLUMNS - 1) * gap) / 2 + i * (width + gap);
    }

    //! The day's letter under column `i`, today's underlined.
    function letter(dc as Graphics.Dc, i as Number, base as Number, name as String, today as Boolean) as Void {
        var width = columnWidth(dc);
        var x = columnX(dc, i);
        dc.setColor(today ? Graphics.COLOR_WHITE : Palette.DIM, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, x + width / 2, base + 2, Graphics.FONT_XTINY, name.substring(0, 1) as String, Graphics.TEXT_JUSTIFY_CENTER);
        if (today) {
            var inset = scaled(dc, 4);
            dc.fillRectangle(x + inset, base + 2 + dc.getFontHeight(Graphics.FONT_XTINY), width - 2 * inset, 2);
        }
    }

    //! The foot of an empty column.
    function empty(dc as Graphics.Dc, i as Number, base as Number) as Void {
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(columnX(dc, i), base - 3, columnWidth(dc), 3);
    }

    //! How old the figures are, or what's wrong, in fewer words where they don't fit.
    function status(dc as Graphics.Dc, words as String, warn as Boolean) as Void {
        var most = room(dc, STATUS);
        if (round()) {
            // The ring closes in towards the letters' feet.
            most = chord(dc, y(dc, STATUS) + dc.getFontHeight(Graphics.FONT_XTINY) * 3 / 10 - dc.getHeight() / 2);
        }
        words = Short.fit(dc, words, most);
        line(dc, STATUS, [Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>, words, warn ? Palette.PENDING : Palette.DIM);
    }

    //! Where in the column of pages this one is: a dot a page down the left edge, as Garmin's own
    //! apps draw them, filled for this page and hollow for the rest. A watch with Up and Down
    //! buttons also gets a mark that Start opens something.
    function hints(dc as Graphics.Dc, page as Number) as Void {
        var cx = dc.getWidth() / 2;
        var cy = dc.getHeight() / 2;
        var r = side(dc) / 2 - scaled(dc, 34);
        var pages = Data.sleepGoal() > 0 ? 3 : 2;
        var dot = scaled(dc, 6) < 4 ? 4 : scaled(dc, 6);
        var pen = scaled(dc, 2);
        dc.setAntiAlias(true);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(pen);
        for (var i = 0; i < pages; i++) {
            var off = (2 * i - pages + 1) * (dot + 1);
            var x = cx - (round() ? Math.sqrt(r * r - off * off).toNumber() : r);
            if (i == page) {
                dc.fillCircle(x, cy + off, dot);
            } else {
                dc.drawCircle(x, cy + off, dot - 1 - pen / 2);
            }
        }
        dc.setPenWidth(1);
        dc.setAntiAlias(false);
        startMark(dc, 34);
    }

    //! On a watch with Up and Down buttons, a mark beside Start: it does something here.
    //! `inset` is its distance from the screen's edge, on the vivoactive 5's 390 pixels.
    function startMark(dc as Graphics.Dc, inset as Number) as Void {
        if ((System.getDeviceSettings().inputButtons & System.BUTTON_INPUT_UP) == 0) {
            return;
        }
        dc.setAntiAlias(true);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(scaled(dc, 6));
        dc.drawArc(dc.getWidth() / 2, dc.getHeight() / 2, side(dc) / 2 - scaled(dc, inset), Graphics.ARC_COUNTER_CLOCKWISE, 22, 38);
        dc.setPenWidth(1);
        dc.setAntiAlias(false);
    }
}
