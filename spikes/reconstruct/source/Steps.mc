import Toybox.ActivityMonitor;
import Toybox.Lang;
import Toybox.Time;

//! Step history, for ROADMAP #018 (Q8). Nothing is scored here: the spike only records what the
//! watch reports, so the daily totals can be compared with Garmin Connect and with the days the
//! programme actually paid step points.
(:background)
module Steps {

    //! Once a day is enough for Q8, and logging all eight days every hour filled the log buffer
    //! with the same numbers (27 Sep 2026).
    function logDaily() as Void {
        var today = Time.today().value();
        var last = SpikeStore.get("stepsDay");
        if (last != null && (last as Number) == today) {
            return;
        }
        log();
        SpikeStore.put("stepsDay", today);
    }

    //! "STEPS,<now>,<start_of_day>,<steps>,<step_goal>,<is_today 0|1>" for today and every day
    //! ActivityMonitor keeps (up to 7 previous days, most recent first). Whether the history
    //! ever includes today is one of the things this answers.
    function log() as Void {
        var now = Time.now().value();
        var info = ActivityMonitor.getInfo();
        var steps = info.steps;
        var goal = info.stepGoal;
        SpikeLog.line("STEPS," + now + "," + Time.today().value() + ","
            + (steps != null ? steps : -1) + "," + (goal != null ? goal : -1) + ",1");
        if (steps != null && !SpikeStore.setSteps(steps, goal != null ? goal : -1, now)) {
            SpikeLog.line("STOREFAIL," + now + ",steps");
        }

        var history = ActivityMonitor.getHistory();
        if (history == null) {
            return;
        }
        for (var i = 0; i < history.size(); i++) {
            var day = history[i];
            var startOfDay = day.startOfDay;
            SpikeLog.line("STEPS," + now + "," + (startOfDay != null ? startOfDay.value() : -1) + ","
                + (day.steps != null ? day.steps : -1) + ","
                + (day.stepGoal != null ? day.stepGoal : -1) + ",0");
        }
    }
}
