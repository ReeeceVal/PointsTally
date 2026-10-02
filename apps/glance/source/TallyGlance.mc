import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The glance: this week's points against the goal, and a bar in three parts (agreed 1 Oct
//! 2026): the days before today, today, and the points still pending a confirmation (D-033).
//! The total counts only the low end of every range. Since #037 the bar is cut into blocks of
//! 50 points, the step every points figure moves in, and the earned part is thick over a thin
//! track for what's still to go.
//!
//! It draws the summary Week.update stored and brings today up to date with the live step
//! count, so it loads no rule code (glance memory is 64 KB): today's step points use the tier
//! thresholds stored from PointsConfig, never numbers of its own.
//!
//! Being shown is also when new journal lines reach the log file. Nothing is printed when
//! nothing is new: the spike's GLANCE line per view filled the log.
(:glance)
class TallyGlance extends WatchUi.GlanceView {

    const COLOR_TRACK = 0x2A2A2A;
    const COLOR_WEEK = 0x0077CC;
    const COLOR_TODAY = 0x55BBFF;
    const COLOR_PENDING = 0x8A6400;
    const COLOR_GOAL = 0x00AA44;
    const COLOR_GOAL_TODAY = 0x55DD88;
    const COLOR_AMBER = 0xFFAA00;
    const COLOR_DIM = 0x999999;
    const STALE_SEC = 3 * 3600;
    const BAR_THICK = 14;
    const BAR_THIN = 4;
    const BLOCK = 50;
    //! Narrower blocks than this lose their gaps (a goal far above the default).
    const MIN_BLOCK_PX = 6;

    private var _printed as Boolean = false;

    public function initialize() {
        GlanceView.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_TRANSPARENT, Graphics.COLOR_BLACK);
        dc.clear();

        var goal = weeklyGoal();
        var t = tally();
        var low = t[0];
        var today = t[1];
        var pending = t[2];
        var unknown = t[3] > 0;
        var reached = goal > 0 && low >= goal;

        var width = dc.getWidth();
        var height = dc.getHeight();
        var textY = height * 35 / 100;
        var barMid = height * 68 / 100;
        var barY = barMid - BAR_THICK / 2;
        var font = Graphics.FONT_GLANCE;
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;

        // "450 / 600 +100? points", shortened until it fits the glance's width: first the unit
        // goes, then the spaces, then the doubt shrinks to a smaller font. The doubt itself
        // never goes, since a number that might be wrong must say so (D-033).
        var main = low.format("%d") + " / " + goal.format("%d");
        var doubt = "";
        if (unknown) {
            doubt = pending > 0 ? "+" + pending.format("%d") + "+?" : "+?";
        } else if (pending > 0) {
            doubt = "+" + pending.format("%d") + "?";
        }
        var gap = doubt.length() > 0 ? " " : "";
        // The text sits higher than the bar, where the round screen is narrower: measured in
        // the simulator (glance 260 px wide), about 85% of the width is visible there.
        var room = width * 85 / 100;
        var stale = staleSince();
        var suffix = stale != null ? " " + stale : " points";
        var doubtFont = font;
        if (textWidth(dc, main, gap + doubt, suffix, font, doubtFont) > room) {
            suffix = stale != null ? " !" : "";
        }
        if (textWidth(dc, main, gap + doubt, suffix, font, doubtFont) > room) {
            main = low.format("%d") + "/" + goal.format("%d");
        }
        if (textWidth(dc, main, gap + doubt, suffix, font, doubtFont) > room) {
            doubtFont = Graphics.FONT_XTINY;
        }
        if (textWidth(dc, main, gap + doubt, suffix, font, doubtFont) > room) {
            gap = "";
        }
        if (textWidth(dc, main, gap + doubt, suffix, font, doubtFont) > room) {
            doubt = "?";
        }
        dc.setColor(reached ? COLOR_GOAL_TODAY : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, textY, font, main, left);
        var x = dc.getTextWidthInPixels(main, font);
        if (doubt.length() > 0) {
            dc.setColor(COLOR_AMBER, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, textY, doubtFont, gap + doubt, left);
            x += dc.getTextWidthInPixels(gap + doubt, doubtFont);
        }
        dc.setColor(stale != null ? COLOR_AMBER : COLOR_DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, textY, font, suffix, left);

        // The bar: full width is the goal. A thin track, then earlier days, today and pending
        // thick over it, then a gap cut at every block.
        dc.setColor(COLOR_TRACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(0, barMid - BAR_THIN / 2, width, BAR_THIN, BAR_THIN / 2);
        if (goal > 0) {
            var before = low - today;
            var x1 = scale(before, goal, width);
            var x2 = scale(low, goal, width);
            var x3 = scale(low + pending, goal, width);
            segment(dc, 0, x1, barY, width, reached ? COLOR_GOAL : COLOR_WEEK);
            segment(dc, x1, x2, barY, width, reached ? COLOR_GOAL_TODAY : COLOR_TODAY);
            segment(dc, x2, x3, barY, width, COLOR_PENDING);
            if (width * BLOCK / goal >= MIN_BLOCK_PX) {
                dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
                for (var p = BLOCK; p < goal; p += BLOCK) {
                    dc.fillRectangle(scale(p, goal, width) - 1, barY, 2, BAR_THICK);
                }
            }
        }

        if (!_printed) {
            _printed = true;
            recordAndPrint();
        }
    }

    function textWidth(dc as Graphics.Dc, main as String, extra as String, suffix as String,
                       font as Graphics.FontType, extraFont as Graphics.FontType) as Number {
        return dc.getTextWidthInPixels(main + suffix, font) + dc.getTextWidthInPixels(extra, extraFont);
    }

    //! Pixels for `points` of `goal`, capped at the bar's end.
    function scale(points as Number, goal as Number, width as Number) as Number {
        if (points <= 0) {
            return 0;
        }
        return points >= goal ? width : width * points / goal;
    }

    //! A thick part of the bar from x1 to x2. Square ends, except at the bar's own two ends,
    //! which are rounded.
    function segment(dc as Graphics.Dc, x1 as Number, x2 as Number, y as Number, width as Number,
                     color as Number) as Void {
        if (x2 <= x1) {
            return;
        }
        var r = BAR_THICK / 2;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        if (x1 == 0) {
            dc.fillRoundedRectangle(0, y, x2 < BAR_THICK ? BAR_THICK : x2, BAR_THICK, r);
            x1 = r;
        }
        if (x2 >= width) {
            dc.fillRoundedRectangle(width - BAR_THICK, y, BAR_THICK, BAR_THICK, r);
            x2 = width - r;
        }
        if (x2 > x1) {
            dc.fillRectangle(x1, y, x2 - x1, BAR_THICK);
        }
    }

    //! [low total, today's low, pending points, unknown days], with today brought up to date
    //! with the live step count. Before the first rebuild there's nothing stored, and a week
    //! that began after the last update is just today's steps so far.
    function tally() as Array<Number> {
        var live = ActivityMonitor.getInfo().steps;
        var steps = live != null ? live as Number : 0;
        var week = Store.week();
        var todayStart = Time.today().value();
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

    //! "since 14:20" when the rebuild hasn't run for STALE_SEC, so a stalled app says so rather
    //! than showing an old total as current (VISION principle 3).
    function staleSince() as String? {
        var week = Store.week();
        if (week == null) {
            return null;
        }
        var when = week[Store.W_WHEN];
        if (Time.now().value() - when < STALE_SEC) {
            return null;
        }
        var info = Gregorian.info(new Time.Moment(when), Time.FORMAT_SHORT);
        return "since " + info.hour.format("%02d") + ":" + info.min.format("%02d");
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
            System.println("STOREFAIL," + Time.now().value() + ",glance");
        }
    }
}
