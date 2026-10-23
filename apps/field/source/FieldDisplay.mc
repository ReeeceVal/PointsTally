import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;

//! A run of text on one row. An icon segment draws its icon instead of text.
class Seg {
    public var text as String;
    public var font as Graphics.FontType;
    public var color as Number;
    //! A FieldDisplay.ICON_* value.
    public var icon as Number = 0;

    public function initialize(text as String, font as Graphics.FontType, color as Number) {
        self.text = text;
        self.font = font;
        self.color = color;
    }
}

//! One line of the display: text or the heart-rate scale.
class Row {
    //! A FieldDisplay.ROW_* value.
    public var kind as Number;
    public var segs as Array<Seg>;
    //! Rows with a higher value are dropped first when the field is short; 0 never is.
    public var dropOrder as Number;

    public function initialize(kind as Number, segs as Array<Seg>, dropOrder as Number) {
        self.kind = kind;
        self.segs = segs;
        self.dropOrder = dropOrder;
    }
}

//! Everything the field shows, gathered once per update.
class DisplayData {
    //! Null before the timer starts.
    public var preview as LivePreview? = null;
    public var avgHr as Number? = null;
    public var maxHr as Number = 0;
    //! Tick marks on the heart-rate scale (Classifier.hrThresholds).
    public var hrThresholds as Array<Number>;
    //! The speed-workout line in metres per hour, 0 when the sport has none (no speed row).
    public var speedLine as Number = 0;
    //! The average speed in metres per hour, -1 when unknown.
    public var speed as Number = -1;
    //! True once the speed workout pays (on pace for the tier's minutes), which earns the tick.
    public var speedEarned as Boolean = false;

    public function initialize() {
        hrThresholds = [] as Array<Number>;
    }
}

//! Draws the field at any size: what the workout in progress is worth, and what would earn
//! more. Rows are stacked and centred; on a round screen each row is kept inside the circle,
//! using the field's likely position on the screen (inferred from which edges the round
//! bezel obscures). No week figure: the week belongs to the glance app (D-032).
module FieldDisplay {

    enum {
        ROW_TEXT,
        ROW_SCALE
    }

    enum {
        ICON_NONE,
        ICON_HEART,
        ICON_TICK
    }

    const TEXT_FONTS = [Graphics.FONT_XTINY, Graphics.FONT_TINY, Graphics.FONT_SMALL, Graphics.FONT_MEDIUM, Graphics.FONT_LARGE] as Array<Graphics.FontType>;
    const NUMBER_FONTS = [Graphics.FONT_NUMBER_MILD, Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_HOT, Graphics.FONT_NUMBER_THAI_HOT] as Array<Graphics.FontType>;

    const ROW_GAP = 4;
    //! Largest number of steps fonts are shrunk before rows start being dropped.
    const MAX_SHRINK = 2;

    //! The heart-rate scale spans this range of max HR; readings outside it are pinned
    //! to the ends. Display only: the thresholds on it come from the Schema.
    const SCALE_MIN_PCT = 40;
    const SCALE_MAX_PCT = 100;
    const SCALE_TRACK = 6;
    const SCALE_MARKER_RADIUS = 7;
    const SCALE_FONT = Graphics.FONT_XTINY;

    // Colours for a dark background (the usual on AMOLED); light ones are swapped in below.
    var bgColor as Number = Graphics.COLOR_BLACK;
    var fg as Number = Graphics.COLOR_WHITE;
    var muted as Number = 0xAAAAAA;
    var track as Number = 0x333333;
    var green as Number = 0x55FF55;
    var heart as Number = 0xFF3333;
    var amber as Number = 0xFFAA00;

    function setPalette(bg as Number) as Void {
        var dark = bg == Graphics.COLOR_BLACK;
        bgColor = bg;
        fg = dark ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        muted = dark ? 0xAAAAAA : 0x555555;
        track = dark ? 0x333333 : 0xCCCCCC;
        green = dark ? 0x55FF55 : 0x00AA00;
        heart = dark ? 0xFF3333 : 0xCC0000;
        amber = dark ? 0xFFAA00 : 0xAA5500;
    }

    function draw(dc as Dc, data as DisplayData, obscurity as Number, bg as Number) as Void {
        setPalette(bg);
        dc.setColor(fg, bg);
        dc.clear();
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }

        var w = dc.getWidth();
        var h = dc.getHeight();
        var settings = System.getDeviceSettings();
        var sw = settings.screenWidth;
        var sh = settings.screenHeight;
        var round = settings.screenShape == System.SCREEN_SHAPE_ROUND;
        var fullScreen = w >= sw && h >= sh;

        // Where the field probably sits on the screen.
        var left = (obscurity & WatchUi.DataField.OBSCURE_LEFT) != 0;
        var right = (obscurity & WatchUi.DataField.OBSCURE_RIGHT) != 0;
        var top = (obscurity & WatchUi.DataField.OBSCURE_TOP) != 0;
        var bottom = (obscurity & WatchUi.DataField.OBSCURE_BOTTOM) != 0;
        var ox = left && !right ? 0 : (right && !left ? sw - w : (sw - w) / 2);
        var oy = top && !bottom ? 0 : (bottom && !top ? sh - h : (sh - h) / 2);
        var geo = [ox, oy, sw, sh, round ? 1 : 0] as Array<Number>;

        var rows = fullScreen ? fullRows(data) : compactRows(data);

        // Shrink fonts a little first, then drop the least important rows.
        var margin = fullScreen && round ? 24 : 4;
        var shrink = 0;
        while (stackHeight(dc, rows, shrink) > h - margin) {
            if (shrink < MAX_SHRINK) {
                shrink++;
            } else if (!dropRow(rows)) {
                break;
            } else {
                shrink = 0;
            }
        }

        var stackH = stackHeight(dc, rows, shrink);
        var y = (h - stackH) / 2;
        // Hug the edge away from the bezel so rows get more width.
        if (!fullScreen && top && !bottom) {
            y = h - stackH - 4;
        } else if (!fullScreen && bottom && !top) {
            y = 4;
        }
        if (y < 0) {
            y = 0;
        }

        for (var i = 0; i < rows.size(); i++) {
            var rowH = rowHeight(dc, rows[i], shrink);
            drawRow(dc, rows[i], shrink, y, rowH, w, geo, data);
            y += rowH + ROW_GAP;
        }
    }

    function textRow(segs as Array<Seg>, dropOrder as Number) as Row {
        return new Row(ROW_TEXT, segs, dropOrder);
    }

    //! Full screen: one fact per line, the session's points first.
    function fullRows(data as DisplayData) as Array<Row> {
        var preview = data.preview;
        if (preview == null) {
            return [textRow([new Seg("Start timer to preview", Graphics.FONT_TINY, muted)] as Array<Seg>, 0)] as Array<Row>;
        }
        var rows = [
            textRow([new Seg("THIS SESSION", Graphics.FONT_XTINY, muted)] as Array<Seg>, 6),
            pointsRow(preview, Graphics.FONT_NUMBER_HOT, Graphics.FONT_MEDIUM)
        ] as Array<Row>;
        addDetailRows(rows, data, preview, Graphics.FONT_SMALL, Graphics.FONT_TINY, false);
        return rows;
    }

    //! Part of a screen: the same rows without the label, in smaller fonts.
    function compactRows(data as DisplayData) as Array<Row> {
        var preview = data.preview;
        if (preview == null) {
            return [textRow([new Seg("Start timer", Graphics.FONT_SMALL, muted)] as Array<Seg>, 0)] as Array<Row>;
        }
        var rows = [pointsRow(preview, Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_SMALL)] as Array<Row>;
        addDetailRows(rows, data, preview, Graphics.FONT_SMALL, Graphics.FONT_XTINY, true);
        return rows;
    }

    //! Heart rate, its scale, the next tier and the speed line. Dropped in reverse order when
    //! the field is short: speed, then the hint, the scale and the heart rate.
    function addDetailRows(rows as Array<Row>, data as DisplayData, preview as LivePreview,
                           bigFont as Graphics.FontType, smallFont as Graphics.FontType, compact as Boolean) as Void {
        rows.add(textRow(hrSegs(data, preview, bigFont, Graphics.FONT_TINY, compact), 1));
        if (hasHr(data)) {
            rows.add(new Row(ROW_SCALE, [] as Array<Seg>, 2));
        }
        var tierHint = tierHintSeg(preview, smallFont);
        if (tierHint != null) {
            rows.add(textRow([tierHint] as Array<Seg>, 3));
        }
        if (data.speedLine > 0) {
            rows.add(textRow(speedSegs(data, smallFont), 4));
        }
    }

    function hasHr(data as DisplayData) as Boolean {
        var avgHr = data.avgHr;
        return data.maxHr > 0 && avgHr != null && avgHr > 0;
    }

    //! "200 pts": what the session scores now, exactly as it will be logged.
    function pointsRow(preview as LivePreview, numberFont as Graphics.FontType, textFont as Graphics.FontType) as Row {
        var points = preview.result.points;
        return textRow([
            new Seg(points.format("%d"), numberFont, points > 0 ? green : fg),
            new Seg(" pts", textFont, muted)
        ] as Array<Seg>, 0);
    }

    //! Heart icon, average HR and its share of max HR.
    function hrSegs(data as DisplayData, preview as LivePreview, bigFont as Graphics.FontType, smallFont as Graphics.FontType, compact as Boolean) as Array<Seg> {
        var heartSeg = new Seg("", bigFont, heart);
        heartSeg.icon = ICON_HEART;
        var avgHr = data.avgHr;
        if (data.maxHr <= 0) {
            return [heartSeg, new Seg("Set birth date", smallFont, muted)] as Array<Seg>;
        }
        if (avgHr == null || avgHr <= 0) {
            return [heartSeg, new Seg("No heart rate", smallFont, muted)] as Array<Seg>;
        }
        // The scored percentage, so the readout never says 59% while paying the 60% tier.
        var pct = preview.result.tierPct.toNumber().format("%d") + "%";
        return [
            heartSeg,
            new Seg(avgHr.format("%d"), bigFont, fg),
            new Seg(compact ? " " + pct : " avg  " + pct, smallFont, muted)
        ] as Array<Seg>;
    }

    //! Time left at this heart rate or speed until the next tier, e.g. "200 pts in 7:42".
    function tierHintSeg(preview as LivePreview, font as Graphics.FontType) as Seg? {
        var points = preview.nextPoints;
        if (points > 0) {
            var sec = preview.secToNextTier;
            return new Seg(points.format("%d") + " pts in " + (sec / 60).format("%d") + ":" + (sec % 60).format("%02d"), font, fg);
        }
        if (preview.result.points > 0) {
            return new Seg("Max for this HR", font, muted);
        }
        return null;
    }

    //! "5.8 / 5.5 km/h": the average speed against the speed-workout line, green when on pace,
    //! with a tick only once it pays (the tier's minutes reached; the hint row counts down to
    //! that). "-- / 5.5 km/h" before there is any distance, never 0.
    function speedSegs(data as DisplayData, font as Graphics.FontType) as Array<Seg> {
        var met = data.speed >= data.speedLine;
        var line = " / " + kmh(data.speedLine) + " km/h";
        var segs = [] as Array<Seg>;
        if (met && data.speedEarned) {
            var tick = new Seg("", font, green);
            tick.icon = ICON_TICK;
            segs.add(tick);
        }
        segs.add(new Seg(data.speed < 0 ? "--" : kmh(data.speed), font, met ? green : fg));
        segs.add(new Seg(line, font, muted));
        return segs;
    }

    //! Metres per hour as km/h to one decimal, rounded down so the line is never shown as
    //! reached before it is.
    function kmh(metresPerHour as Number) as String {
        var tenths = metresPerHour / 100;
        return (tenths / 10).format("%d") + "." + (tenths % 10).format("%d");
    }

    //! Offset of hrPct along a scale width pixels wide, pinned to its ends.
    function scaleOffset(hrPct as Float, width as Number) as Number {
        var pct = hrPct;
        if (pct < SCALE_MIN_PCT) {
            pct = SCALE_MIN_PCT.toFloat();
        } else if (pct > SCALE_MAX_PCT) {
            pct = SCALE_MAX_PCT.toFloat();
        }
        return ((pct - SCALE_MIN_PCT) * width / (SCALE_MAX_PCT - SCALE_MIN_PCT)).toNumber();
    }

    function scaleHeight() as Number {
        return 2 * SCALE_MARKER_RADIUS + 2 + Graphics.getFontAscent(SCALE_FONT);
    }

    //! The average HR on a 40-100% scale: the track fills up to a marker, with a
    //! labelled tick at each tier threshold. Reached thresholds turn green.
    function drawScale(dc as Dc, data as DisplayData, x as Number, y as Number, width as Number) as Void {
        var preview = data.preview;
        if (preview == null) {
            return;
        }
        var hrPct = preview.result.tierPct;
        var thresholds = data.hrThresholds;
        var inBand = thresholds.size() > 0 && hrPct >= thresholds[0];
        var fill = inBand ? green : amber;
        var cy = y + SCALE_MARKER_RADIUS;
        var trackTop = cy - SCALE_TRACK / 2;
        var markerX = x + scaleOffset(hrPct, width);

        dc.setColor(track, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, trackTop, width, SCALE_TRACK, SCALE_TRACK / 2);
        dc.setColor(fill, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, trackTop, max(markerX - x, SCALE_TRACK), SCALE_TRACK, SCALE_TRACK / 2);

        var labelY = y + 2 * SCALE_MARKER_RADIUS + 2;
        // Labels that would run into the previous one are left off (narrow fields).
        var lastLabelEnd = x - width;
        for (var i = 0; i < thresholds.size(); i++) {
            var pct = thresholds[i];
            var tickX = x + scaleOffset(pct.toFloat(), width);
            var reached = hrPct >= pct;
            dc.setColor(reached ? green : muted, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(tickX - 1, trackTop - 4, 3, SCALE_TRACK + 8);
            var label = pct.format("%d");
            var halfW = dc.getTextWidthInPixels(label, SCALE_FONT) / 2;
            if (tickX - halfW >= lastLabelEnd + 6) {
                dc.drawText(tickX, labelY, SCALE_FONT, label, Graphics.TEXT_JUSTIFY_CENTER);
                lastLabelEnd = tickX + halfW;
            }
        }

        // Ringed in the background colour so it stands out from the ticks under it.
        dc.setColor(bgColor, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(markerX, cy, SCALE_MARKER_RADIUS + 2);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(markerX, cy, SCALE_MARKER_RADIUS);
        dc.setColor(fill, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(markerX, cy, SCALE_MARKER_RADIUS - 3);
    }

    function max(a as Number, b as Number) as Number {
        return a > b ? a : b;
    }

    // --- Layout ---

    //! The font shrink steps smaller, bottoming out at the smallest of its kind.
    function shrunk(font as Graphics.FontType, steps as Number) as Graphics.FontType {
        var fonts = NUMBER_FONTS;
        var idx = fonts.indexOf(font);
        if (idx < 0) {
            fonts = TEXT_FONTS;
            idx = fonts.indexOf(font);
        }
        if (idx < 0) {
            return font;
        }
        idx -= steps;
        return fonts[idx < 0 ? 0 : idx];
    }

    function rowAscent(row as Row, shrink as Number) as Number {
        var ascent = 0;
        for (var i = 0; i < row.segs.size(); i++) {
            ascent = max(ascent, Graphics.getFontAscent(shrunk(row.segs[i].font, shrink)));
        }
        return ascent;
    }

    //! Room below the baseline for descenders ("pts", "km/h"). Number fonts have none
    //! worth keeping, so only text fonts count.
    function rowDescent(row as Row, shrink as Number) as Number {
        var descent = 0;
        for (var i = 0; i < row.segs.size(); i++) {
            var seg = row.segs[i];
            if (seg.icon == ICON_NONE && NUMBER_FONTS.indexOf(seg.font) < 0) {
                descent = max(descent, Graphics.getFontDescent(shrunk(seg.font, shrink)));
            }
        }
        return descent;
    }

    function rowHeight(dc as Dc, row as Row, shrink as Number) as Number {
        if (row.kind == ROW_SCALE) {
            return scaleHeight();
        }
        return rowAscent(row, shrink) + rowDescent(row, shrink);
    }

    function stackHeight(dc as Dc, rows as Array<Row>, shrink as Number) as Number {
        var total = 0;
        for (var i = 0; i < rows.size(); i++) {
            total += rowHeight(dc, rows[i], shrink);
        }
        return total + ROW_GAP * (rows.size() - 1);
    }

    //! Removes the row with the highest dropOrder, if any is left that may go.
    function dropRow(rows as Array<Row>) as Boolean {
        var worst = -1;
        for (var i = 0; i < rows.size(); i++) {
            if (rows[i].dropOrder > 0 && (worst < 0 || rows[i].dropOrder > rows[worst].dropOrder)) {
                worst = i;
            }
        }
        if (worst < 0) {
            return false;
        }
        rows.remove(rows[worst]);
        return true;
    }

    function iconSize(font as Graphics.FontType) as Number {
        return Graphics.getFontAscent(font) * 3 / 4;
    }

    function segWidth(dc as Dc, seg as Seg, shrink as Number) as Number {
        var font = shrunk(seg.font, shrink);
        if (seg.icon != ICON_NONE) {
            return iconSize(font) + 8;
        }
        return dc.getTextWidthInPixels(seg.text, font);
    }

    function rowWidth(dc as Dc, row as Row, shrink as Number) as Number {
        var width = 0;
        for (var i = 0; i < row.segs.size(); i++) {
            width += segWidth(dc, row.segs[i], shrink);
        }
        return width;
    }

    //! The horizontal span [x0, x1] of the field that's visible between y0 and y1.
    //! geo is [field x, field y, screen w, screen h, round (1/0)].
    function visibleSpan(y0 as Number, y1 as Number, w as Number, geo as Array<Number>) as [Number, Number] {
        var inset = 4;
        if (geo[4] == 0) {
            return [inset, w - inset];
        }
        var radius = geo[2] / 2.0;
        var cy = geo[3] / 2.0;
        var dy0 = (y0 + geo[1] - cy).abs();
        var dy1 = (y1 + geo[1] - cy).abs();
        var dy = dy0 > dy1 ? dy0 : dy1;
        var half = dy >= radius ? 0.0 : Math.sqrt(radius * radius - dy * dy);
        var cx = geo[2] / 2.0 - geo[0];
        var x0 = (cx - half).toNumber() + inset;
        var x1 = (cx + half).toNumber() - inset;
        return [x0 < 4 ? 4 : x0, x1 > w - 4 ? w - 4 : x1];
    }

    //! Draws a row centred in its visible span. Text rows shrink their fonts until they
    //! fit, and all text on a row sits on a shared baseline.
    function drawRow(dc as Dc, row as Row, shrink as Number, y as Number, rowH as Number, w as Number, geo as Array<Number>, data as DisplayData) as Void {
        var span = visibleSpan(y, y + rowH, w, geo);
        var spanW = span[1] - span[0];
        if (row.kind == ROW_SCALE) {
            // As wide as possible so the tick labels have room; the marker overhangs
            // the ends, so leave space for it.
            var scaleW = spanW - 2 * SCALE_MARKER_RADIUS - 8;
            if (scaleW > 300) {
                scaleW = 300;
            }
            drawScale(dc, data, span[0] + (spanW - scaleW) / 2, y, scaleW);
            return;
        }

        var rowShrink = shrink;
        var width = rowWidth(dc, row, rowShrink);
        while (width > spanW && rowShrink < 6) {
            rowShrink++;
            width = rowWidth(dc, row, rowShrink);
        }

        var baseline = y + rowAscent(row, shrink);
        var x = span[0] + (spanW - width) / 2;
        for (var i = 0; i < row.segs.size(); i++) {
            var seg = row.segs[i];
            var font = shrunk(seg.font, rowShrink);
            dc.setColor(seg.color, Graphics.COLOR_TRANSPARENT);
            if (seg.icon != ICON_NONE) {
                var size = iconSize(font);
                var cy = baseline - Graphics.getFontAscent(font) / 2;
                if (seg.icon == ICON_HEART) {
                    drawHeart(dc, x + size / 2, cy, size);
                } else {
                    drawTick(dc, x + size / 2, cy, size);
                }
            } else {
                dc.drawText(x, baseline - Graphics.getFontAscent(font), font, seg.text, Graphics.TEXT_JUSTIFY_LEFT);
            }
            x += segWidth(dc, seg, rowShrink);
        }
    }

    //! A filled heart about size pixels across, centred on (cx, cy).
    function drawHeart(dc as Dc, cx as Number, cy as Number, size as Number) as Void {
        var r = size / 4;
        if (r < 2) {
            r = 2;
        }
        var top = cy - r / 2;
        dc.fillCircle(cx - r, top, r);
        dc.fillCircle(cx + r, top, r);
        dc.fillPolygon([
            [cx - 2 * r, top + r / 4],
            [cx + 2 * r, top + r / 4],
            [cx, cy + 3 * r / 2]
        ] as Array<Graphics.Point2D>);
    }

    //! A check mark about size pixels across, centred on (cx, cy). The system fonts have
    //! no tick glyph, so it is drawn.
    function drawTick(dc as Dc, cx as Number, cy as Number, size as Number) as Void {
        var h = size / 2;
        dc.setPenWidth(size / 6 > 2 ? size / 6 : 2);
        dc.drawLine(cx - h, cy, cx - h / 3, cy + h * 2 / 3);
        dc.drawLine(cx - h / 3, cy + h * 2 / 3, cx + h, cy - h * 2 / 3);
        dc.setPenWidth(1);
    }
}
