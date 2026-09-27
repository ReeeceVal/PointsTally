import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! The glance: this week's points against the weekly goal, as a bar that turns green once the
//! goal is reached, with the week's steps beside it. Redesigned 27 Sep 2026 at the user's
//! request, so the spike is worth wearing while it measures.
//!
//! It draws the summary WeekTally stored and brings today up to date with the live step count,
//! so it loads no rule code (Q9): today's step points apply the tier thresholds WeekTally
//! stored from PointsConfig, never numbers of its own. A session whose heart rate couldn't be
//! rebuilt shows as "+?", not as 0.
//!
//! Being shown is also when the log buffer is dumped to the log file, so the spike's findings
//! are recovered without the app ever being opened.
(:glance)
class ReconGlance extends WatchUi.GlanceView {

    const COLOR_BAR_BG = 0x333333;
    const COLOR_BAR = 0x00AAFF;
    const COLOR_DONE = 0x00CC44;
    const DEFAULT_GOAL = 600;
    const SECONDS_PER_DAY = 86400;

    //! One GLANCE line and one dump per launch; onUpdate runs on every redraw.
    private var _logged as Boolean = false;

    public function initialize() {
        GlanceView.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_TRANSPARENT, Graphics.COLOR_BLACK);
        dc.clear();

        var goal = weeklyGoal();
        var tally = currentTally();
        var total = tally[0];
        var weekSteps = tally[1];
        var unknown = tally[2];
        var reached = goal > 0 && total >= goal;

        var width = dc.getWidth();
        var height = dc.getHeight();
        var font = Graphics.FONT_GLANCE;
        var textY = height / 2 - 2;

        var points = total.format("%d") + (unknown > 0 ? "+?" : "") + " / " + goal.format("%d");
        dc.setColor(reached ? COLOR_DONE : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, textY, font, points, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(width, textY, font, thousands(weekSteps) + " steps",
            Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);

        var barHeight = 8;
        var barY = textY + dc.getFontHeight(font) / 2 + 4;
        if (barY + barHeight > height) {
            barY = height - barHeight;
        }
        dc.setColor(COLOR_BAR_BG, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(0, barY, width, barHeight, barHeight / 2);
        var filled = goal > 0 ? (width * (total < goal ? total : goal)) / goal : 0;
        if (filled > 0) {
            dc.setColor(reached ? COLOR_DONE : COLOR_BAR, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(0, barY, filled < barHeight ? barHeight : filled, barHeight, barHeight / 2);
        }

        if (!_logged) {
            _logged = true;
            try {
                SpikeLog.dump();
            } catch (e) {
                System.println("STOREFAIL," + Time.now().value() + ",glance_dump");
            }
            // Peak glance memory, the number Q9 asks for.
            System.println("GLANCE," + Time.now().value() + "," + System.getSystemStats().usedMemory);
        }
    }

    //! [points this week, steps this week, sessions of unknown score], brought up to date with
    //! today's live step count. Before the first background run there's nothing stored, and the
    //! week shows today's steps only.
    function currentTally() as Array<Number> {
        var info = ActivityMonitor.getInfo();
        var liveSteps = info.steps != null ? info.steps as Number : 0;
        var week = SpikeStore.week();
        if (week == null) {
            return [0, liveSteps, 0] as Array<Number>;
        }
        var today = Time.today().value();
        var weekStart = week[SpikeStore.W_WEEK_START];
        if (today < weekStart || today - weekStart >= 7 * SECONDS_PER_DAY) {
            // A new week began after the last update: so far it is just today.
            return [stepPoints(liveSteps, week), liveSteps, 0] as Array<Number>;
        }
        var todayBest = week[SpikeStore.W_TODAY_BEST];
        var liveToday = max(stepPoints(liveSteps, week), todayBest);
        if (week[SpikeStore.W_TODAY_START] == today) {
            var storedToday = max(stepPoints(week[SpikeStore.W_TODAY_STEPS], week), todayBest);
            return [week[SpikeStore.W_TOTAL] - storedToday + liveToday,
                    week[SpikeStore.W_PREV_STEPS] + liveSteps, week[SpikeStore.W_UNKNOWN]] as Array<Number>;
        }
        // A new day since the last update: the stored total covers the days before it.
        return [week[SpikeStore.W_TOTAL] + stepPoints(liveSteps, week),
                week[SpikeStore.W_PREV_STEPS] + week[SpikeStore.W_TODAY_STEPS] + liveSteps,
                week[SpikeStore.W_UNKNOWN]] as Array<Number>;
    }

    //! The step tier a day's total reaches, from the thresholds WeekTally stored.
    function stepPoints(steps as Number, week as Array<Number>) as Number {
        var best = 0;
        for (var i = SpikeStore.W_STEP_TIERS; i + 1 < week.size(); i += 2) {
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
            if (value != null && (value as Number) > 0) {
                return value as Number;
            }
        } catch (e) {
        }
        return DEFAULT_GOAL;
    }

    //! 41230 -> "41,230".
    function thousands(n as Number) as String {
        if (n < 1000) {
            return n.format("%d");
        }
        return thousands(n / 1000) + "," + (n % 1000).format("%03d");
    }
}
