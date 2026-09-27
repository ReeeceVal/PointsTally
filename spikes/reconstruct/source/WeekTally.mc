import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! This week's points, Saturday to today, for the glance: each day earns the better of its step
//! points and its best rebuilt session (D-027), scored by the shared Classifier. Written to
//! Storage by the background (hourly and after each session) and by the app when it opens, so
//! the glance only draws numbers and loads no rule code (Q9).
//!
//! Added 27 Sep 2026 at the user's request, so the spike is useful to wear while it measures.
//! The workout part is only as good as reconstruction, which is what #027 is deciding: a
//! session whose heart rate couldn't be rebuilt is counted as **unknown**, never as 0.
(:background)
module WeekTally {

    const SECONDS_PER_DAY = 86400;

    function update() as Void {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var today = Time.today().value();
        var dayOfWeek = Gregorian.info(Time.now(), Time.FORMAT_SHORT).day_of_week as Number;
        var todayIndex = (dayOfWeek - schema.weekStartDay + 7) % 7;
        var weekStart = today - todayIndex * SECONDS_PER_DAY;

        var steps = [0, 0, 0, 0, 0, 0, 0] as Array<Number>;
        var best = [0, 0, 0, 0, 0, 0, 0] as Array<Number>;

        var history = ActivityMonitor.getHistory();
        if (history != null) {
            for (var i = 0; i < history.size(); i++) {
                var startOfDay = history[i].startOfDay;
                var daySteps = history[i].steps;
                if (startOfDay == null || daySteps == null) {
                    continue;
                }
                var index = dayIndex(startOfDay.value(), weekStart);
                if (index >= 0 && index < todayIndex) {
                    steps[index] = daySteps;
                }
            }
        }
        var todaySteps = ActivityMonitor.getInfo().steps;
        steps[todayIndex] = todaySteps != null ? todaySteps : 0;

        var unknown = 0;
        var unknownDays = [0, 0, 0, 0, 0, 0, 0] as Array<Number>;
        var results = SpikeStore.resultList();
        for (var i = 0; i < results.size(); i++) {
            var row = results[i];
            var duration = row.size() > SpikeStore.R_DURATION ? row[SpikeStore.R_DURATION] as Number : 0;
            // A session belongs to the day it ends in (Schema.sessionDayByEnd).
            var at = (row[SpikeStore.R_START] as Number) + (schema.sessionDayByEnd ? duration : 0);
            var index = dayIndex(at, weekStart);
            if (index < 0 || index > todayIndex) {
                continue;
            }
            var points = row[SpikeStore.R_POINTS] as Number;
            if (points < 0) {
                unknown++;
                unknownDays[index]++;
            } else if (points > best[index]) {
                best[index] = points;
            }
        }

        var prevSteps = 0;
        for (var i = 0; i < todayIndex; i++) {
            prevSteps += steps[i];
        }
        var summary = [weekStart, sumWeek(steps, best, todayIndex + 1, schema), prevSteps, today,
                       best[todayIndex], steps[todayIndex], unknown, Time.now().value()] as Array<Number>;
        for (var i = 0; i < schema.stepTiers.size(); i++) {
            summary.add(schema.stepTiers[i].minSteps);
            summary.add(schema.stepTiers[i].points);
        }
        if (!SpikeStore.put("week", summary as Array<Storage.ValueType>)) {
            SpikeLog.line("STOREFAIL," + Time.now().value() + ",week");
        }
        // Per day, for the app's week view: 7 step totals, 7 best sessions, 7 unknown counts.
        var days = [] as Array<Number>;
        days.addAll(steps);
        days.addAll(best);
        days.addAll(unknownDays);
        SpikeStore.put("weekDays", days as Array<Storage.ValueType>);
    }

    //! Which day of the week (0 = the week's first day) an epoch falls in. Plain arithmetic on
    //! local midnights, which is exact where there's no daylight saving (the only place this
    //! spike is worn); a DST week would shift one hour of one day.
    function dayIndex(epoch as Number, weekStart as Number) as Number {
        if (epoch < weekStart) {
            return -1;
        }
        return (epoch - weekStart) / SECONDS_PER_DAY;
    }

    //! The week's points over its first `days` days: each day the better of its step points
    //! and its best session, never both (D-027), and never capped.
    function sumWeek(steps as Array<Number>, best as Array<Number>, days as Number, schema as Schema) as Number {
        var total = 0;
        for (var i = 0; i < days; i++) {
            total += Classifier.dayPoints(Classifier.stepPoints(steps[i], schema), best[i]);
        }
        return total;
    }
}
