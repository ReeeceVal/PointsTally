import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The glance (ROADMAP #040), in one of two styles chosen in Settings:
//!
//!   Bars (the default): the total large, "/600" small beside it and a status at the right
//!   edge, over one tile per 50 points up to the goal: earlier days, today lighter, pending
//!   outlined, the rest a thin track. Past the goal every tile turns green.
//!   Ring: a small ring with the tally mark inside, the total to its right, a status under it.
//!
//! The total counts only the low end of every range; pending points (D-033) are outlined or
//! dashed, never filled, and always carry a "?".
//!
//! Nothing paints a background: the watch draws its own panel behind every glance, fading out
//! to the right, and clearing to black cut it off where our drawing area begins (13 Oct).
//!
//! It draws the summary Week.update stored and brings today up to date with the live step
//! count, so it loads no rule code (glance memory is 64 KB): today's step points use the tier
//! thresholds stored from PointsConfig, never numbers of its own.
//!
//! Being shown is also when new journal lines reach the log file. Nothing is printed when
//! nothing is new: the spike's GLANCE line per view filled the log.
(:glance)
class TallyGlance extends WatchUi.GlanceView {

    //! Temporal wakes are hourly and a long activity can hold them off, so 6 hours means a stalled
    //! background, not a busy one (#032, agreed 11 Oct).
    const STALE_SEC = 6 * 3600;
    const BAR_THICK = 14;
    const BAR_THIN = 4;
    const BLOCK = 50;
    const RING_PEN = 6;

    private var _printed as Boolean = false;

    public function initialize() {
        GlanceView.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        var goal = weeklyGoal();
        var t = tally();
        if (style() == GLANCE_RING) {
            drawRing(dc, goal, t);
        } else {
            drawBars(dc, goal, t);
        }
        if (!_printed) {
            _printed = true;
            recordAndPrint();
        }
    }

    //! The Glance style setting. The screens build's tour overrides it to capture both styles.
    function style() as Number {
        try {
            return glanceStyle(Properties.getValue("glanceStyle"));
        } catch (e) {
            return GLANCE_BARS;
        }
    }

    //! "450 /600        +100?" over the tiles.
    function drawBars(dc as Graphics.Dc, goal as Number, t as Array<Number>) as Void {
        var low = t[0];
        var reached = goal > 0 && low >= goal;
        var width = dc.getWidth();
        var height = dc.getHeight();
        var textY = height * 33 / 100;
        var room = textRoom(width);

        // Words shrink before the doubt does, and the doubt's "?" never goes (D-033): first a
        // smaller status font, then no goal, then the status's short form.
        var total = low.format("%d");
        var of = "/" + goal.format("%d");
        var font = Graphics.FONT_GLANCE;
        var st = status(false, false, goal, t);
        var used = dc.getTextWidthInPixels(total, Graphics.FONT_NUMBER_MILD) + 12;
        var ofWidth = dc.getTextWidthInPixels(of, Graphics.FONT_XTINY);
        if (used + ofWidth + statusWidth(dc, font, st) > room) {
            font = Graphics.FONT_XTINY;
        }
        if (used + ofWidth + statusWidth(dc, font, st) > room) {
            of = "";
        }
        if (used + statusWidth(dc, font, st) > room) {
            st = status(false, true, goal, t);
        }
        var x = drawTotal(dc, 0, textY, total, of, reached);
        var stX = room - statusWidth(dc, font, st);
        drawStatus(dc, stX > x + 4 ? stX : x + 4, textY, font, st);

        // One tile per 50 points, real gaps between them so the watch's panel shows through.
        var barMid = height * 68 / 100;
        var barY = barMid - BAR_THICK / 2;
        var tiles = goal > 0 ? (goal + BLOCK - 1) / BLOCK : 0;
        if (tiles == 0) {
            dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(0, barMid - BAR_THIN / 2, width, BAR_THIN);
            return;
        }
        var before = low - t[1];
        var pendingTo = low + t[2];
        for (var i = 0; i < tiles; i++) {
            var x1 = width * i / tiles;
            var w = width * (i + 1) / tiles - x1;
            w -= w >= 6 ? 2 : (w >= 3 ? 1 : 0);
            var from = i * BLOCK;
            if (reached || from < low) {
                dc.setColor(reached ? Palette.GOAL : (from < before ? Palette.STEPS : Palette.STEPS_TODAY),
                    Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(x1, barY, w, BAR_THICK);
            } else if (from < pendingTo) {
                dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
                dc.setPenWidth(2);
                dc.drawRectangle(x1, barY, w, BAR_THICK);
                dc.setPenWidth(1);
            } else {
                dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(x1, barMid - BAR_THIN / 2, w, BAR_THIN);
            }
        }
    }

    //! A small ring at the left with the tally mark inside; the total and a status beside it.
    function drawRing(dc as Graphics.Dc, goal as Number, t as Array<Number>) as Void {
        var low = t[0];
        var reached = goal > 0 && low >= goal;
        var width = dc.getWidth();
        var height = dc.getHeight();
        var r = height * 30 / 100;
        var cx = r + RING_PEN;
        var cy = height / 2;

        dc.setPenWidth(RING_PEN);
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, r);
        if (reached) {
            Marks.arc(dc, cx, cy, r, 0, goal, goal, Palette.GOAL);
            dc.setPenWidth(RING_PEN / 2);
            Marks.arc(dc, cx, cy, r, 0, low - goal, goal, Palette.GOAL_PAST);
        } else if (goal > 0) {
            Marks.arc(dc, cx, cy, r, 0, low - t[1], goal, Palette.STEPS);
            Marks.arc(dc, cx, cy, r, low - t[1], low, goal, Palette.STEPS_TODAY);
            dc.setPenWidth(RING_PEN / 2);
            Marks.dashedArc(dc, cx, cy, r, low, low + t[2], goal, Palette.PENDING);
        }
        dc.setPenWidth(1);
        Marks.tally(dc, cx, cy, r, reached ? Palette.GOAL : Graphics.COLOR_WHITE);

        var x = cx + r + RING_PEN + 10;
        var room = textRoom(width);
        var total = low.format("%d");
        var of = "/" + goal.format("%d");
        if (x + dc.getTextWidthInPixels(total, Graphics.FONT_NUMBER_MILD) + 4 + dc.getTextWidthInPixels(of, Graphics.FONT_XTINY) > room) {
            of = "";
        }
        drawTotal(dc, x, height * 34 / 100, total, of, reached);
        // The status sits lower, where the round screen is wider: about 94% is visible there.
        room = width * 90 / 100;
        var font = Graphics.FONT_GLANCE;
        var st = status(true, false, goal, t);
        if (x + statusWidth(dc, font, st) > room) {
            font = Graphics.FONT_XTINY;
        }
        if (x + statusWidth(dc, font, st) > room) {
            st = status(true, true, goal, t);
        }
        drawStatus(dc, x, height * 70 / 100, font, st);
    }

    //! How far right text may go. The simulator shows the glance at the top of the round screen,
    //! where only about 80% of its 260 px is visible at the text's height (CI's captures, 13 Oct);
    //! on the watch a focused glance sits lower and has more room.
    function textRoom(width as Number) as Number {
        return width * 78 / 100;
    }

    //! The total in the large number font and the goal small and dim after it. Returns where
    //! it ends.
    function drawTotal(dc as Graphics.Dc, x as Number, y as Number, total as String, of as String,
                       reached as Boolean) as Number {
        var vcenter = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(reached ? Palette.GOAL : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, Graphics.FONT_NUMBER_MILD, total, vcenter);
        x += dc.getTextWidthInPixels(total, Graphics.FONT_NUMBER_MILD) + 4;
        if (of.length() > 0) {
            // Sat on the number's baseline rather than its middle.
            var drop = (dc.getFontHeight(Graphics.FONT_NUMBER_MILD) - dc.getFontHeight(Graphics.FONT_XTINY)) / 4;
            dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y + drop, Graphics.FONT_XTINY, of, vcenter);
            x += dc.getTextWidthInPixels(of, Graphics.FONT_XTINY);
        }
        return x;
    }

    //! What the glance says beside the total, as [before the tick, after it, colour, 1 for a
    //! tick], most urgent first: stale, then pending, then past the goal, then today's gain.
    //! `ring` picks the Ring style's wording, `short` the form that fits a narrow line.
    function status(ring as Boolean, short as Boolean, goal as Number, t as Array<Number>) as Array {
        var low = t[0];
        var stale = staleSince();
        if (stale != null) {
            return ["", short ? stale : "since " + stale, Palette.PENDING, 0];
        }
        var pending = t[2];
        if (pending > 0 || t[3] > 0) {
            var doubt = pending > 0 ? "+" + pending.format("%d") + (t[3] > 0 ? "+?" : "?") : "+?";
            if (short && !ring) {
                doubt = "?";
            }
            return ["", ring && !short ? doubt + " to check" : doubt, Palette.PENDING, 0];
        }
        if (goal > 0 && low >= goal) {
            var past = low > goal ? "+" + (low - goal).format("%d") : "";
            if (ring && !short) {
                return ["Goal ", past.length() > 0 ? " " + past : "", Palette.GOAL, 1];
            }
            return ["", past, Palette.GOAL, 1];
        }
        if (ring) {
            return ["", (goal - low).format("%d") + (short ? "" : " to go"), Palette.DIM, 0];
        }
        if (t[1] > 0) {
            return ["", (short ? "+" : "today +") + t[1].format("%d"), Palette.STEPS_TODAY, 0];
        }
        return ["", short ? "" : "pts", Palette.DIM, 0];
    }

    function statusWidth(dc as Graphics.Dc, font as Graphics.FontType, st as Array) as Number {
        var w = dc.getTextWidthInPixels(st[0] as String, font) + dc.getTextWidthInPixels(st[1] as String, font);
        return (st[3] as Number) == 1 ? w + tickSize(dc, font) + 4 : w;
    }

    function tickSize(dc as Graphics.Dc, font as Graphics.FontType) as Number {
        return dc.getFontHeight(font) * 2 / 5;
    }

    function drawStatus(dc as Graphics.Dc, x as Number, y as Number, font as Graphics.FontType, st as Array) as Void {
        var vcenter = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        var color = st[2] as Number;
        var before = st[0] as String;
        if (before.length() > 0) {
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y, font, before, vcenter);
            x += dc.getTextWidthInPixels(before, font);
        }
        if ((st[3] as Number) == 1) {
            x += Marks.tick(dc, x + 2, y, tickSize(dc, font), color) + 4;
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, st[1] as String, vcenter);
    }

    //! [low total, today's low, pending points, unknown days], with today brought up to date
    //! with the live step count. Before the first rebuild there's nothing stored, and a week
    //! that began after the last update is just today's steps so far.
    function tally() as Array<Number> {
        var live = ActivityMonitor.getInfo().steps;
        var steps = live != null ? live as Number : 0;
        var week = Store.week();
        var todayStart = Clock.today().value();
        if (week == null || todayStart - week[Store.W_WEEK_START] >= 7 * 86400 || todayStart < week[Store.W_WEEK_START]) {
            var points = week != null ? stepPoints(steps, week) : 0;
            return [points, points, 0, 0] as Array<Number>;
        }
        var stepPts = stepPoints(steps, week);
        var prevLow = week[Store.W_PREV_LOW];
        var prevHigh = week[Store.W_PREV_HIGH];
        var unknown = week[Store.W_PREV_UNKNOWN];
        var todayLow = max(stepPts, week[Store.W_TODAY_LOW]);
        var todayHigh = max(stepPts, week[Store.W_TODAY_HIGH]);
        if (week[Store.W_TODAY_START] == todayStart) {
            unknown += week[Store.W_TODAY_UNKNOWN];
        } else {
            // A new day since the last update: the stored "today" is now a day before today.
            var stored = stepPoints(week[Store.W_TODAY_STEPS], week);
            prevLow += max(stored, week[Store.W_TODAY_LOW]);
            prevHigh += max(stored, week[Store.W_TODAY_HIGH]);
            unknown += week[Store.W_TODAY_UNKNOWN];
            todayLow = stepPts;
            todayHigh = stepPts;
        }
        return [prevLow + todayLow, todayLow, prevHigh + todayHigh - prevLow - todayLow, unknown] as Array<Number>;
    }

    //! "14:20" when the rebuild hasn't run for STALE_SEC, so a stalled app says so rather than
    //! showing an old total as current (VISION principle 3).
    function staleSince() as String? {
        var week = Store.week();
        if (week == null) {
            return null;
        }
        var when = week[Store.W_WHEN];
        if (Clock.now().value() - when < STALE_SEC) {
            return null;
        }
        var info = Gregorian.info(new Time.Moment(when), Time.FORMAT_SHORT);
        return info.hour.format("%02d") + ":" + info.min.format("%02d");
    }

    function stepPoints(steps as Number, week as Array<Number>) as Number {
        var best = 0;
        for (var i = Store.W_STEP_TIERS; i + 1 < week.size(); i += 2) {
            if (steps >= week[i] && week[i + 1] > best) {
                best = week[i + 1];
            }
        }
        return best;
    }

    function max(a as Number, b as Number) as Number {
        return a > b ? a : b;
    }

    function weeklyGoal() as Number {
        try {
            var value = Properties.getValue("weeklyGoal");
            if (value instanceof Number && value > 0) {
                return value;
            }
        } catch (e) {
        }
        return 600;
    }

    //! The glance's peak memory for the health counters, and the new journal lines to the log.
    function recordAndPrint() as Void {
        try {
            if (Health.atLeast(Health.H_GLANCE_PEAK, System.getSystemStats().usedMemory)) {
                Health.save();
            }
            Journal.printNew();
        } catch (e) {
            System.println("STOREFAIL," + Clock.now().value() + ",glance");
        }
    }
}

//! The Glance style setting (ROADMAP #040): 0 Bars, 1 Ring. Anything else, or nothing, is Bars.
(:glance)
const GLANCE_BARS = 0;
(:glance)
const GLANCE_RING = 1;

(:glance)
function glanceStyle(value as Object?) as Number {
    return value instanceof Number && value == GLANCE_RING ? GLANCE_RING : GLANCE_BARS;
}
