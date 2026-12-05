import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! The Saturday-to-Friday week, day by day (ROADMAP #016). Each day earns the single best of
//! its step points, its sessions and its manual entries (D-027, D-034), separately for the low
//! and high end of each session's range (D-033); the week counts the low ends.
//!
//! update() runs at every rebuild wake and writes the glance's summary and the past weeks
//! (D-035). The app's views call day() directly, with today's live step count.
//!
//! Days are local midnights found by arithmetic from today's, which is exact where there is no
//! daylight saving; a DST week would shift one hour of one day.
(:background)
module Week {

    const DAY = 86400;
    //! A finished week can still change for this long after it ends (agreed 1 Oct 2026): a
    //! late rebuild, or a #029 confirmation. After that it never changes.
    const FREEZE_SEC = 5 * DAY;
    const KEEP_WEEKS = 12;
    const DEFAULT_GOAL = 600;

    //! Tests only: [day start, steps, ...] to use instead of the watch's step counts.
    var stepsForTest as Array<Number>? = null;

    //! What earned a day its points.
    enum {
        C_NONE,
        C_STEPS,
        C_SESSION,
        C_MANUAL
    }
    //! Added to a day code: the day is a range, or has an unknown session that could raise it.
    const F_TENTATIVE = 4;
    const F_UNKNOWN = 8;

    //! A day's model, from day().
    enum {
        D_LOW,
        D_HIGH,
        D_UNKNOWN,       // 1 if an unknown session could raise the day
        D_CODE,          // C_* | F_*
        D_BEST_LOW,      // the best session or manual entry, without steps
        D_BEST_HIGH,
        D_STEPS,
        D_STEP_POINTS,
        D_MANUAL,        // the best manual entry
        D_SIZE
    }

    //! The local midnight that starts the week holding `today` (itself a local midnight).
    function weekStart(today as Number, schema as Schema) as Number {
        var dayOfWeek = Gregorian.info(new Time.Moment(today + DAY / 2), Time.FORMAT_SHORT).day_of_week as Number;
        return today - ((dayOfWeek - schema.weekStartDay + 7) % 7) * DAY;
    }

    //! The day a session counts on: the day it ends in (D-008, Schema.sessionDayByEnd).
    function sessionDay(row as Array<Number>, schema as Schema) as Number {
        return row[Store.S_START] + (schema.sessionDayByEnd ? row[Store.S_DURATION] : 0);
    }

    function day(dayStart as Number, rows as Array<Array<Number>>, steps as Number,
                 manual as Array<Array<Number>>, schema as Schema) as Array<Number> {
        var lows = [] as Array<Number>;
        var highs = [] as Array<Number>;
        var unknownHigh = 0;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i];
            var at = sessionDay(row, schema);
            if (at < dayStart || at >= dayStart + DAY) {
                continue;
            }
            lows.add(row[Store.S_LOW]);
            if (row[Store.S_HR_SOURCE] == Store.HR_NONE) {
                // Unknown: its high end is not pending points but a "+?".
                highs.add(row[Store.S_LOW]);
                if (row[Store.S_HIGH] > unknownHigh) {
                    unknownHigh = row[Store.S_HIGH];
                }
            } else {
                highs.add(row[Store.S_HIGH]);
            }
        }
        var manualPoints = [] as Array<Number>;
        var bestManual = 0;
        for (var i = 0; i < manual.size(); i++) {
            if (manual[i][0] == dayStart) {
                manualPoints.add(manual[i][1]);
                if (manual[i][1] > bestManual) {
                    bestManual = manual[i][1];
                }
            }
        }
        var stepPoints = Classifier.stepPoints(steps, schema);
        var range = Classifier.dayRange(stepPoints, lows, highs, manualPoints);
        var best = Classifier.dayRange(0, lows, highs, manualPoints);
        var low = range[0];
        var bestSession = Classifier.dayRange(0, lows, lows, [] as Array<Number>)[0];

        // On a tie, a session is named before a manual entry, and both before steps: the
        // most specific answer to "what earned this?".
        var code = C_NONE;
        if (low > 0) {
            code = bestSession == low ? C_SESSION : (bestManual == low ? C_MANUAL : C_STEPS);
        }
        var unknown = unknownHigh > low ? 1 : 0;
        if (range[1] > low) {
            code |= F_TENTATIVE;
        }
        if (unknown == 1) {
            code |= F_UNKNOWN;
        }
        return [low, range[1], unknown, code, best[0], best[1], steps, stepPoints, bestManual] as Array<Number>;
    }

    //! The rebuild's last step: brings the step store up to date, writes the glance's summary
    //! of this week, and writes last week to the past weeks until it freezes.
    function update() as Void {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var today = Clock.today().value();
        var start = weekStart(today, schema);
        var rows = Store.sessions();
        var manual = Store.manual();
        var steps = refreshSteps(today);

        var summary = [start, 0, 0, 0, today, 0, 0, 0, 0, Clock.now().value()] as Array<Number>;
        for (var dayStart = start; dayStart < today; dayStart += DAY) {
            var model = day(dayStart, rows, stepsOn(steps, dayStart), manual, schema);
            summary[Store.W_PREV_LOW] += model[D_LOW];
            summary[Store.W_PREV_HIGH] += model[D_HIGH];
            summary[Store.W_PREV_UNKNOWN] += model[D_UNKNOWN];
        }
        var todayModel = day(today, rows, stepsOn(steps, today), manual, schema);
        summary[Store.W_TODAY_STEPS] = todayModel[D_STEPS];
        summary[Store.W_TODAY_LOW] = todayModel[D_BEST_LOW];
        summary[Store.W_TODAY_HIGH] = todayModel[D_BEST_HIGH];
        summary[Store.W_TODAY_UNKNOWN] = todayModel[D_UNKNOWN];
        for (var i = 0; i < schema.stepTiers.size(); i++) {
            summary.add(schema.stepTiers[i].minSteps);
            summary.add(schema.stepTiers[i].points);
        }
        if (!Store.put(Store.KEY_WEEK, summary as Array<Storage.ValueType>)) {
            Rebuild.storeFail("week");
        }
        updatePastWeek(start - 7 * DAY, rows, steps, manual, schema);
        ApiState.updateGlance(rows);
    }

    //! Writes the week starting `start` (last week) to the past weeks: the first time it's
    //! seen, and again whenever it changes until FREEZE_SEC after it ends. Weeks that ended
    //! before v1 was installed are skipped, because their sessions were never rebuilt.
    function updatePastWeek(start as Number, rows as Array<Array<Number>>, steps as Array<Number>,
                            manual as Array<Array<Number>>, schema as Schema) as Void {
        var end = start + 7 * DAY;
        if (end <= Store.number(Store.KEY_INSTALLED, end)) {
            return;
        }
        var weeks = Store.weeks();
        var index = -1;
        for (var i = 0; i < weeks.size(); i++) {
            if (weeks[i][Store.P_WEEK_START] == start) {
                index = i;
            }
        }
        if (index >= 0 && Clock.now().value() >= end + FREEZE_SEC) {
            return;
        }
        var goal = index >= 0 ? weeks[index][Store.P_GOAL] : currentGoal();
        var record = record(start, goal, rows, steps, manual, schema);
        if (index >= 0) {
            if (same(weeks[index], record)) {
                return;
            }
            weeks[index] = record;
        } else {
            weeks.add(record);
            // Newest first, and only the last KEEP_WEEKS.
            for (var i = weeks.size() - 1; i > 0 && weeks[i][Store.P_WEEK_START] > weeks[i - 1][Store.P_WEEK_START]; i--) {
                var swap = weeks[i];
                weeks[i] = weeks[i - 1];
                weeks[i - 1] = swap;
            }
            if (weeks.size() > KEEP_WEEKS) {
                weeks = weeks.slice(0, KEEP_WEEKS);
            }
        }
        if (Store.put(Store.KEY_WEEKS, weeks as Array<Storage.ValueType>)) {
            var line = "WEEK," + start + "," + goal + "," + record[Store.P_LOW] + "," + record[Store.P_HIGH];
            for (var i = 0; i < 7; i++) {
                line += "," + record[Store.P_DAYS + i];
            }
            Journal.result(line + "," + record[Store.P_MANUAL]);
        } else {
            Rebuild.storeFail("weeks");
        }
    }

    function record(start as Number, goal as Number, rows as Array<Array<Number>>, steps as Array<Number>,
                    manual as Array<Array<Number>>, schema as Schema) as Array<Number> {
        var record = [start, goal, 0, 0, 0, 0] as Array<Number>;
        var codes = [] as Array<Number>;
        for (var i = 0; i < 7; i++) {
            var dayStart = start + i * DAY;
            var model = day(dayStart, rows, stepsOn(steps, dayStart), manual, schema);
            record[Store.P_LOW] += model[D_LOW];
            record[Store.P_HIGH] += model[D_HIGH];
            record[Store.P_UNKNOWN_DAYS] += model[D_UNKNOWN];
            if ((model[D_CODE] & 3) == C_MANUAL) {
                record[Store.P_MANUAL] += model[D_LOW];
            }
            record.add(model[D_LOW]);
            codes.add(model[D_CODE]);
        }
        record.addAll(codes);
        return record;
    }

    function same(a as Array<Number>, b as Array<Number>) as Boolean {
        if (a.size() != b.size()) {
            return false;
        }
        for (var i = 0; i < a.size(); i++) {
            if (a[i] != b[i]) {
                return false;
            }
        }
        return true;
    }

    //! Every day's steps, kept for 16 days as [day start, steps, ...], because the watch's own
    //! history only reaches 7 days back and last week has to be rewritable until it freezes.
    //! The watch's figures overwrite stored ones; today is the live count. A past day's final
    //! count is journalled once, for the step checks (#018, spike Q8).
    function refreshSteps(today as Number) as Array<Number> {
        var fake = stepsForTest;
        if (fake != null) {
            Store.put(Store.KEY_STEPS, fake as Array<Storage.ValueType>);
            return fake;
        }
        var stored = Store.get(Store.KEY_STEPS);
        var steps = stored != null ? stored as Array<Number> : [] as Array<Number>;
        var history = ActivityMonitor.getHistory();
        if (history != null) {
            for (var i = 0; i < history.size(); i++) {
                var startOfDay = history[i].startOfDay;
                var daySteps = history[i].steps;
                if (startOfDay != null && daySteps != null && startOfDay.value() < today) {
                    if (stepsOn(steps, startOfDay.value()) < 0) {
                        Journal.result("STEPS," + Clock.now().value() + "," + startOfDay.value() + "," + daySteps);
                    }
                    setSteps(steps, startOfDay.value(), daySteps);
                }
            }
        }
        var live = ActivityMonitor.getInfo().steps;
        setSteps(steps, today, live != null ? live : 0);
        var kept = [] as Array<Number>;
        for (var i = 0; i + 1 < steps.size(); i += 2) {
            if (steps[i] > today - Store.KEEP_SEC) {
                kept.add(steps[i]);
                kept.add(steps[i + 1]);
            }
        }
        Store.put(Store.KEY_STEPS, kept as Array<Storage.ValueType>);
        return kept;
    }

    //! The stored steps for a day, or -1 when unknown (which scores as no step points).
    function stepsOn(steps as Array<Number>, dayStart as Number) as Number {
        for (var i = 0; i + 1 < steps.size(); i += 2) {
            if (steps[i] == dayStart) {
                return steps[i + 1];
            }
        }
        return -1;
    }

    //! Today's step count so far.
    function liveSteps(today as Number) as Number {
        var fake = stepsForTest;
        if (fake != null) {
            var steps = stepsOn(fake, today);
            return steps > 0 ? steps : 0;
        }
        var live = ActivityMonitor.getInfo().steps;
        return live != null ? live : 0;
    }

    function setSteps(steps as Array<Number>, dayStart as Number, count as Number) as Void {
        for (var i = 0; i + 1 < steps.size(); i += 2) {
            if (steps[i] == dayStart) {
                steps[i + 1] = count;
                return;
            }
        }
        steps.add(dayStart);
        steps.add(count);
    }

    function currentGoal() as Number {
        try {
            var value = Properties.getValue("weeklyGoal");
            if (value instanceof Number && value > 0) {
                return value;
            }
        } catch (e) {
        }
        return DEFAULT_GOAL;
    }
}
