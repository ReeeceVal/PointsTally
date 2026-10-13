import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The glance (ROADMAP #040): the total large, "/600" small beside it and a status at the right
//! edge, over one tile per 50 points up to the goal: earlier days, today lighter, pending
//! outlined, the rest a thin track. Past the goal every tile turns green.
//!
//! The total counts only the low end of every range; pending points (D-033) are outlined, never
//! filled, and always carry a "?".
//!
//! Nothing paints a background: the watch draws its own panel behind every glance, fading out
//! to the right, and clearing to black cut it off where our drawing area begins (13 Oct).
//!
//! It draws the summary Week.update stored and brings today up to date with the live step
//! count, so it loads no rule code: today's step points use the tier thresholds stored from
//! PointsConfig, never numbers of its own. Glance memory is the tightest budget in the app
//! (#016), which is why a second, Ring style was dropped from #040.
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

    private var _printed as Boolean = false;

    public function initialize() {
        GlanceView.initialize();
    }

    //! "450 /600        +100?" over the tiles.
    public function onUpdate(dc as Graphics.Dc) as Void {
        var goal = weeklyGoal();
        var t = tally();
        var low = t[0];
        var reached = goal > 0 && low >= goal;
        var width = dc.getWidth();
        var height = dc.getHeight();
        var textY = height * 33 / 100;
        // How far right text may go. The simulator shows the glance at the top of the round
        // screen, where only about 78% of its 260 px is visible at the text's height (CI's
        // captures, 13 Oct); on the watch a focused glance sits lower and has more room.
        var room = width * 75 / 100;
        var vcenter = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;

        // Words shrink before the doubt does, and the doubt's "?" never goes (D-033): first a
        // smaller status font, then no goal, then the status's short form.
        var total = low.format("%d");
        var of = "/" + goal.format("%d");
        var font = Graphics.FONT_GLANCE;
        var st = status(false, goal, t);
        var used = dc.getTextWidthInPixels(total, Graphics.FONT_NUMBER_MILD) + 12;
        var ofWidth = dc.getTextWidthInPixels(of, Graphics.FONT_XTINY);
        if (used + ofWidth + statusWidth(dc, font, st) > room) {
            font = Graphics.FONT_XTINY;
        }
        if (used + ofWidth + statusWidth(dc, font, st) > room) {
            of = "";
        }
        if (used + statusWidth(dc, font, st) > room) {
            st = status(true, goal, t);
        }

        dc.setColor(reached ? Palette.GOAL : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, textY, Graphics.FONT_NUMBER_MILD, total, vcenter);
        var x = dc.getTextWidthInPixels(total, Graphics.FONT_NUMBER_MILD) + 4;
        if (of.length() > 0) {
            // Sat on the number's baseline rather than its middle.
            var drop = (dc.getFontHeight(Graphics.FONT_NUMBER_MILD) - dc.getFontHeight(Graphics.FONT_XTINY)) / 4;
            dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, textY + drop, Graphics.FONT_XTINY, of, vcenter);
            x += ofWidth;
        }
        var stX = room - statusWidth(dc, font, st);
        x = stX > x + 4 ? stX : x + 4;
        var color = st[1] as Number;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        if ((st[2] as Boolean)) {
            // A tick drawn from two lines: the watch's fonts have no "✓".
            var size = dc.getFontHeight(font) * 2 / 5;
            var foot = x + 2 + size * 2 / 5;
            dc.setPenWidth(2);
            dc.drawLine(x + 2, textY, foot, textY + size * 2 / 5);
            dc.drawLine(foot, textY + size * 2 / 5, x + 2 + size, textY - size / 2);
            dc.setPenWidth(1);
            x += size + 6;
        }
        dc.drawText(x, textY, font, st[0] as String, vcenter);

        // One tile per 50 points, real gaps between them so the watch's panel shows through.
        var barMid = height * 68 / 100;
        var barY = barMid - BAR_THICK / 2;
        var tiles = goal > 0 ? (goal + BLOCK - 1) / BLOCK : 0;
        var before = low - t[1];
        var pendingTo = low + t[2];
        if (tiles == 0) {
            dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(0, barMid - BAR_THIN / 2, width, BAR_THIN);
        }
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

        if (!_printed) {
            _printed = true;
            recordAndPrint();
        }
    }

    //! What the glance says beside the total, as [text, colour, true for a tick before it],
    //! most urgent first: stale, then pending, then past the goal, then today's gain. `short`
    //! is the form that fits a narrow line.
    function status(short as Boolean, goal as Number, t as Array<Number>) as Array {
        var stale = staleSince();
        if (stale != null) {
            return [short ? stale : "since " + stale, Palette.PENDING, false];
        }
        var pending = t[2];
        if (pending > 0 || t[3] > 0) {
            var doubt = pending > 0 ? "+" + pending.format("%d") + (t[3] > 0 ? "+?" : "?") : "+?";
            return [short ? "?" : doubt, Palette.PENDING, false];
        }
        var low = t[0];
        if (goal > 0 && low >= goal) {
            return [low > goal ? "+" + (low - goal).format("%d") : "", Palette.GOAL, true];
        }
        if (t[1] > 0) {
            return [(short ? "+" : "today +") + t[1].format("%d"), Palette.STEPS_TODAY, false];
        }
        return [short ? "" : "pts", Palette.DIM, false];
    }

    function statusWidth(dc as Graphics.Dc, font as Graphics.FontType, st as Array) as Number {
        var w = dc.getTextWidthInPixels(st[0] as String, font);
        return (st[2] as Boolean) ? w + dc.getFontHeight(font) * 2 / 5 + 6 : w;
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
