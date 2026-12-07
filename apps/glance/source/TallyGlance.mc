import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The glance (ROADMAP #040, corrected in #047): the total, "/650" small beside it, the doubt and
//! "points", over one rounded tile per 50 points up to the goal: earlier days, today lighter,
//! pending outlined, the rest a thin track. Past the goal the tiles turn purple, all one shade
//! (goal-met-colour), and the total green.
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
(:glance, :glance_only)
class TallyGlance extends WatchUi.GlanceView {

    //! Temporal wakes are hourly and a long activity can hold them off, so 6 hours means a stalled
    //! background, not a busy one (#032, agreed 11 Oct).
    const STALE_SEC = 6 * 3600;
    //! The tiles' height and corners on the Vivoactive 5's 141 px glance: taller and rounded
    //! since #047 (14 before). Other watches scale them by their glance height (#042), so the
    //! fenix 7X's 63 px glance gets 9 px tiles.
    const BAR_THICK = 22;
    const BAR_THIN = 4;
    const RADIUS = 5;
    const REF_HEIGHT = 141;
    const BLOCK = 50;
    //! The total: smaller than #040's FONT_NUMBER_MILD, still larger than the goal (#047).
    //! FONT_MEDIUM left no room for "+100?" within the visible width (CI's captures, 14 Oct).
    const TOTAL_FONT = Graphics.FONT_SMALL;
    //! Between the parts of the line.
    const GAP = 6;
    //! Before "/650": the slash spaces it already, and every pixel counts on this line.
    const GOAL_GAP = 2;

    private var _printed as Boolean = false;

    public function initialize() {
        GlanceView.initialize();
    }

    //! "450/650 +100? points" over the tiles.
    public function onUpdate(dc as Graphics.Dc) as Void {
        var goal = weeklyGoal();
        var t = tally();
        var low = t[0];
        var pending = t[2];
        var reached = goal > 0 && low >= goal;
        var width = dc.getWidth();
        var height = dc.getHeight();
        // A third of the way down, lower on the Forerunner 165s (layout/, chosen in monkey.jungle;
        // fr165-layout).
        var textY = height * GlanceLayout.TEXT_Y / 100;
        // How far right text may go. The simulator shows the glance at the top of the round
        // screen, where the visible edge at the text's height is about 78% of its 260 px
        // (measured on CI's captures, 14 Oct); on the watch a focused glance sits lower and has
        // more room.
        var room = width * 78 / 100;
        var vcenter = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;

        // The total a size larger than the goal, then the doubt in amber, then "points", or
        // "since 14:20" in amber when the rebuild has stalled. Shortened until it fits: first the
        // words go ("since 14:20" keeps its time), then the doubt and the time drop to the goal's
        // small font, then only the doubt's "?" is left, then the time becomes "!" (as before
        // #040). The "?" never goes, since a number that might be wrong must say so (D-033). No
        // points past the goal: beside a tick they read as today's (#047).
        var total = low.format("%d");
        var of = "/" + goal.format("%d");
        var doubt = "";
        if (t[3] > 0) {
            doubt = pending > 0 ? "+" + pending.format("%d") + "+?" : "+?";
        } else if (pending > 0) {
            doubt = "+" + pending.format("%d") + "?";
        }
        var stale = staleSince();
        // The Personal API option (api-heart-rate): a refused key, or workouts waiting for the
        // phone, after a stale rebuild, which matters more.
        var api = apiGlance();
        var suffix = "points";
        var short = "";
        if (stale != null) {
            suffix = "since " + stale;
            short = stale;
        } else if (api[1] != 0) {
            suffix = "key expired";
            short = "key!";
        } else if (api[0] > 0) {
            suffix = "phone sync";
            short = "sync";
        }
        var warn = !short.equals("");
        var font = Graphics.FONT_GLANCE;
        var used = dc.getTextWidthInPixels(total, TOTAL_FONT) + GOAL_GAP + dc.getTextWidthInPixels(of, Graphics.FONT_XTINY);
        if (used + partWidth(dc, doubt, font) + partWidth(dc, suffix, font) > room) {
            suffix = short;
        }
        if (used + partWidth(dc, doubt, font) + partWidth(dc, suffix, font) > room) {
            font = Graphics.FONT_XTINY;
        }
        if (doubt.length() > 0 && used + partWidth(dc, doubt, font) + partWidth(dc, suffix, font) > room) {
            doubt = "?";
        }
        if (warn && used + partWidth(dc, doubt, font) + partWidth(dc, suffix, font) > room) {
            suffix = "!";
        }

        dc.setColor(reached ? Palette.GOAL_TODAY : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, textY, TOTAL_FONT, total, vcenter);
        var x = dc.getTextWidthInPixels(total, TOTAL_FONT) + GOAL_GAP;
        // Smaller text sits on the total's baseline rather than its middle.
        var drop = (dc.getFontHeight(TOTAL_FONT) - dc.getFontHeight(Graphics.FONT_XTINY)) / 4;
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, textY + drop, Graphics.FONT_XTINY, of, vcenter);
        x += dc.getTextWidthInPixels(of, Graphics.FONT_XTINY);
        var y = font == Graphics.FONT_XTINY ? textY + drop : textY;
        if (doubt.length() > 0) {
            dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + GAP, y, font, doubt, vcenter);
            x += partWidth(dc, doubt, font);
        }
        if (suffix.length() > 0) {
            dc.setColor(warn ? Palette.PENDING : Palette.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + GAP, y, font, suffix, vcenter);
        }

        // One rounded tile per 50 points, real gaps between them so the watch's panel shows
        // through: earlier days, today lighter, pending outlined, the rest a thin track.
        var barMid = height * 68 / 100;
        var thick = Scale.down(BAR_THICK, height, REF_HEIGHT);
        var corner = Scale.down(RADIUS, height, REF_HEIGHT);
        var barY = barMid - thick / 2;
        var tiles = goal > 0 ? (goal + BLOCK - 1) / BLOCK : 0;
        var before = low - t[1];
        var pendingTo = low + pending;
        if (tiles == 0) {
            dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(0, barMid - BAR_THIN / 2, width, BAR_THIN, BAR_THIN / 2);
        }
        for (var i = 0; i < tiles; i++) {
            var x1 = width * i / tiles;
            var w = width * (i + 1) / tiles - x1;
            w -= w >= 6 ? 2 : (w >= 3 ? 1 : 0);
            var radius = w >= 2 * corner ? corner : w / 2;
            var from = i * BLOCK;
            if (from < low) {
                var color = reached ? Palette.GOAL_MET : (from < before ? Palette.WEEK : Palette.TODAY);
                dc.setColor(color, Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(x1, barY, w, thick, radius);
            } else if (from < pendingTo) {
                dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
                dc.setPenWidth(2);
                dc.drawRoundedRectangle(x1, barY, w, thick, radius);
                dc.setPenWidth(1);
            } else {
                dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(x1, barMid - BAR_THIN / 2, w, BAR_THIN, BAR_THIN / 2);
            }
        }

        if (!_printed) {
            _printed = true;
            recordAndPrint();
        }
    }

    //! A part of the line with the gap before it, or nothing for an empty part.
    function partWidth(dc as Graphics.Dc, text as String, font as Graphics.FontType) as Number {
        return text.length() > 0 ? GAP + dc.getTextWidthInPixels(text, font) : 0;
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

    //! [workouts waiting for the phone, 1 if Garmin refused the key], as Week.update stored them
    //! (ApiState.updateGlance); [0, 0] without a key.
    function apiGlance() as Array<Number> {
        var value = Store.get(Store.KEY_API_GLANCE);
        return value instanceof Array && value.size() == 2 ? value as Array<Number> : [0, 0] as Array<Number>;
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
