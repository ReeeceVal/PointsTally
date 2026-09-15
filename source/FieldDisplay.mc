import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;

//! A run of text on one row. A heart segment draws the heart icon instead of text.
class Seg {
    public var text as String;
    public var font as Graphics.FontType;
    public var color as Number;
    public var isHeart as Boolean = false;

    public function initialize(text as String, font as Graphics.FontType, color as Number) {
        self.text = text;
        self.font = font;
        self.color = color;
    }
}

//! One line of the display: text, the week progress bar or the heart-rate scale.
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
    //! Logged points plus what the live session adds.
    public var weekTotal as Number = 0;
    public var gain as Number = 0;
    public var goal as Number = 0;
    //! Null before the timer starts.
    public var preview as LivePreview? = null;
    public var avgHr as Number? = null;
    public var maxHr as Number = 0;
    //! The most points already logged today (explains a +0 gain).
    public var todayBest as Number = 0;
    //! Tick marks on the heart-rate scale (Classifier.hrThresholds).
    public var hrThresholds as Array<Number>;

    public function initialize() {
        hrThresholds = [] as Array<Number>;
    }
}

//! Draws the field at any size. Rows are stacked and centred; on a round screen each
//! row is kept inside the circle, using the field's likely position on the screen
//! (inferred from which edges the round bezel obscures).
module FieldDisplay {

    enum {
        ROW_TEXT,
        ROW_BAR,
        ROW_SCALE
    }

    const TEXT_FONTS = [Graphics.FONT_XTINY, Graphics.FONT_TINY, Graphics.FONT_SMALL, Graphics.FONT_MEDIUM, Graphics.FONT_LARGE] as Array<Graphics.FontType>;
    const NUMBER_FONTS = [Graphics.FONT_NUMBER_MILD, Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_HOT, Graphics.FONT_NUMBER_THAI_HOT] as Array<Graphics.FontType>;

    const ROW_GAP = 4;
    const BAR_HEIGHT = 8;
    const RING_WIDTH = 10;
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
    var logged as Number = 0x00AAFF;
    var green as Number = 0x55FF55;
    var heart as Number = 0xFF3333;
    var amber as Number = 0xFFAA00;

    function setPalette(bg as Number) as Void {
        var dark = bg == Graphics.COLOR_BLACK;
        bgColor = bg;
        fg = dark ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        muted = dark ? 0xAAAAAA : 0x555555;
        track = dark ? 0x333333 : 0xCCCCCC;
        logged = dark ? 0x00AAFF : 0x0055AA;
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
        var geo = [ox, oy, sw, sh, round ? 1 : 0, 0] as Array<Number>;

        var rows = fullScreen ? fullRows(data) : compactRows(data);
        var inset = 0;
        if (fullScreen && round) {
            drawRing(dc, data, w, h);
            inset = RING_WIDTH + 8;
        }
        geo[5] = inset;

        // Shrink fonts a little first, then drop the least important rows.
        var margin = fullScreen ? 2 * inset : 4;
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

    //! Full screen: one fact per line, with the week shown as a ring round the edge.
    function fullRows(data as DisplayData) as Array<Row> {
        var rows = [
            textRow([new Seg("THIS WEEK", Graphics.FONT_XTINY, muted)] as Array<Seg>, 5),
            totalRow(data, Graphics.FONT_NUMBER_HOT, Graphics.FONT_MEDIUM, false)
        ] as Array<Row>;
        var preview = data.preview;
        if (preview == null) {
            rows.add(textRow([new Seg("Start timer to preview", Graphics.FONT_TINY, muted)] as Array<Seg>, 1));
            return rows;
        }
        rows.add(textRow(gainSegs(data, preview, Graphics.FONT_SMALL, Graphics.FONT_TINY), 1));
        rows.add(textRow(hrSegs(data, preview, Graphics.FONT_SMALL, Graphics.FONT_TINY, false), 2));
        if (hasHr(data)) {
            rows.add(new Row(ROW_SCALE, [] as Array<Seg>, 3));
        }
        var tierHint = tierHintSeg(preview, Graphics.FONT_TINY);
        if (tierHint != null) {
            rows.add(textRow([tierHint] as Array<Seg>, 4));
        }
        return rows;
    }

    //! Part of a screen: the total and gain share a line, then the week bar, heart
    //! rate and its scale.
    function compactRows(data as DisplayData) as Array<Row> {
        var rows = [
            totalRow(data, Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_SMALL, true),
            new Row(ROW_BAR, [] as Array<Seg>, 3)
        ] as Array<Row>;
        var preview = data.preview;
        if (preview == null) {
            return rows;
        }
        rows.add(textRow(hrSegs(data, preview, Graphics.FONT_SMALL, Graphics.FONT_TINY, true), 1));
        if (hasHr(data)) {
            rows.add(new Row(ROW_SCALE, [] as Array<Seg>, 2));
        }
        var tierHint = tierHintSeg(preview, Graphics.FONT_XTINY);
        if (tierHint != null) {
            rows.add(textRow([tierHint] as Array<Seg>, 4));
        }
        return rows;
    }

    function hasHr(data as DisplayData) as Boolean {
        var avgHr = data.avgHr;
        return data.maxHr > 0 && avgHr != null && avgHr > 0;
    }

    //! "450/700", followed by the session's "+100" when withGain is set.
    function totalRow(data as DisplayData, numberFont as Graphics.FontType, textFont as Graphics.FontType, withGain as Boolean) as Row {
        var segs = [new Seg(data.weekTotal.format("%d"), numberFont, fg)] as Array<Seg>;
        if (data.goal > 0) {
            segs.add(new Seg("/" + data.goal.format("%d"), textFont, muted));
        }
        var preview = data.preview;
        if (withGain && preview != null) {
            segs.add(new Seg("  +" + data.gain.format("%d"), textFont, data.gain > 0 ? green : muted));
        }
        return textRow(segs, 0);
    }

    function gainSegs(data as DisplayData, preview as LivePreview, bigFont as Graphics.FontType, smallFont as Graphics.FontType) as Array<Seg> {
        var gainText = "+" + data.gain.format("%d");
        if (data.gain > 0) {
            return [new Seg(gainText, bigFont, green), new Seg(" this session", smallFont, muted)] as Array<Seg>;
        }
        if (preview.result.points > 0) {
            // Only the day's best session counts, and this one hasn't beaten it yet.
            return [new Seg(gainText, bigFont, muted), new Seg(" (today: " + data.todayBest.format("%d") + ")", smallFont, muted)] as Array<Seg>;
        }
        return [new Seg(gainText, bigFont, muted), new Seg(" this session", smallFont, muted)] as Array<Seg>;
    }

    //! Heart icon, average HR and its share of max HR.
    function hrSegs(data as DisplayData, preview as LivePreview, bigFont as Graphics.FontType, smallFont as Graphics.FontType, compact as Boolean) as Array<Seg> {
        var heartSeg = new Seg("", bigFont, heart);
        heartSeg.isHeart = true;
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

    //! A 270-degree gauge round the screen edge, open at the bottom: logged points in
    //! blue, the live session's gain in green.
    function drawRing(dc as Dc, data as DisplayData, w as Number, h as Number) as Void {
        var cx = w / 2;
        var cy = h / 2;
        var r = (w < h ? w : h) / 2 - RING_WIDTH / 2 - 2;
        dc.setPenWidth(RING_WIDTH);
        dc.setColor(track, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, 225, 315);

        if (data.goal <= 0) {
            dc.setPenWidth(1);
            return;
        }
        var loggedPts = data.weekTotal - data.gain;
        var loggedDeg = sweep(loggedPts, data.goal);
        var totalDeg = sweep(data.weekTotal, data.goal);
        if (loggedDeg > 0) {
            dc.setColor(logged, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, 225, angle(225 - loggedDeg));
        }
        if (totalDeg > loggedDeg) {
            dc.setColor(green, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, angle(225 - loggedDeg), angle(225 - totalDeg));
        }
        dc.setPenWidth(1);
    }

    function angle(degrees as Number) as Number {
        return (degrees % 360 + 360) % 360;
    }

    //! Degrees of the 270-degree gauge for points out of goal, full at the goal.
    function sweep(points as Number, goal as Number) as Number {
        if (points <= 0) {
            return 0;
        }
        return points >= goal ? 270 : points * 270 / goal;
    }

    function drawBar(dc as Dc, data as DisplayData, x as Number, y as Number, width as Number) as Void {
        var radius = BAR_HEIGHT / 2;
        dc.setColor(track, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, y, width, BAR_HEIGHT, radius);
        if (data.goal <= 0) {
            return;
        }
        var totalW = fraction(data.weekTotal, data.goal, width);
        var loggedW = fraction(data.weekTotal - data.gain, data.goal, width);
        if (totalW > 0) {
            dc.setColor(green, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x, y, max(totalW, BAR_HEIGHT), BAR_HEIGHT, radius);
        }
        if (loggedW > 0) {
            dc.setColor(logged, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x, y, max(loggedW, BAR_HEIGHT), BAR_HEIGHT, radius);
        }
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

    function fraction(points as Number, goal as Number, width as Number) as Number {
        if (points <= 0) {
            return 0;
        }
        return points >= goal ? width : points * width / goal;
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

    //! Room below the baseline for descenders ("bpm", "pts"). Number fonts have none
    //! worth keeping, so only text fonts count.
    function rowDescent(row as Row, shrink as Number) as Number {
        var descent = 0;
        for (var i = 0; i < row.segs.size(); i++) {
            var seg = row.segs[i];
            if (!seg.isHeart && NUMBER_FONTS.indexOf(seg.font) < 0) {
                descent = max(descent, Graphics.getFontDescent(shrunk(seg.font, shrink)));
            }
        }
        return descent;
    }

    function rowHeight(dc as Dc, row as Row, shrink as Number) as Number {
        if (row.kind == ROW_BAR) {
            return BAR_HEIGHT + 4;
        }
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

    function heartSize(font as Graphics.FontType) as Number {
        return Graphics.getFontAscent(font) * 3 / 4;
    }

    function segWidth(dc as Dc, seg as Seg, shrink as Number) as Number {
        var font = shrunk(seg.font, shrink);
        if (seg.isHeart) {
            return heartSize(font) + 8;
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
    //! geo is [field x, field y, screen w, screen h, round (1/0), extra inset].
    function visibleSpan(y0 as Number, y1 as Number, w as Number, geo as Array<Number>) as [Number, Number] {
        var inset = geo[5] + 4;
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
        if (row.kind == ROW_BAR) {
            var barW = spanW * 4 / 5;
            if (barW > 240) {
                barW = 240;
            }
            drawBar(dc, data, span[0] + (spanW - barW) / 2, y + 2, barW);
            return;
        }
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
            if (seg.isHeart) {
                var size = heartSize(font);
                drawHeart(dc, x + size / 2, baseline - Graphics.getFontAscent(font) / 2, size);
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
}
