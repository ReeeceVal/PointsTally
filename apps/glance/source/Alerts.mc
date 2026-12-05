import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;

//! The points alerts beside the step alerts (ROADMAP #020, spec 020-goal-notifications): last
//! week's recap on Saturday morning, goal reached, a nudge when the goal or a workout hangs on
//! an answer, and a workout's points.
//!
//! It runs at the end of every wake, after Week.update(), just before StepAlert. One wake shows
//! at most one alert: the candidates are taken in order (recap, goal, goal nudge, workouts),
//! the first is shown and the rest are marked as skipped, never sent later. Every alert reads
//! the low ends the week counts (D-033), so a "+100" is never one a workout might not earn; an
//! unsure workout gets the nudge instead. The step alerts' switch and foreground rule cover
//! these too.
(:background)
module Alerts {

    //! The state in Store.KEY_ALERTS, then the session starts already handled.
    enum {
        AL_GOAL,         // the week start the goal alert went out for
        AL_GOAL_NUDGE,   // ... and the goal nudge
        AL_RECAP,        // the week start of the last week recapped
        AL_STARTS
    }

    //! A workout's points while Garmin's exact heart rate waits for the phone (decided 5 Dec).
    const PENDING = "Points pending\nphone sync";

    //! The recap comes at the first wake from this many seconds into the week's first day.
    const RECAP_FROM_SEC = 9 * 3600;

    //! Whether an alert was shown (or failed) this wake, so the ones after it, step alerts
    //! included, are only marked.
    var _taken as Boolean = false;
    var _foreground as Boolean = false;
    //! What save() writes, held for the length of check().
    var _state as Array<Number>? = null;
    var _handled as Array<Number>? = null;
    var _rows as Array<Array<Number>>? = null;
    //! Garmin's answers and whether the key works (api-heart-rate), read once per check().
    var _apiSeen as Array<Array<Number>> = [] as Array<Array<Number>>;
    var _apiWorking as Boolean = false;

    //! Returns whether this wake already used its one alert. Never throws: it must not cost a
    //! wake its health counters and journal flush.
    function check(foreground as Boolean) as Boolean {
        begin(foreground);
        try {
            var summary = Store.week();
            var today = Clock.today().value();
            if (summary == null || summary[Store.W_TODAY_START] != today) {
                return false;
            }
            var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
            var start = summary[Store.W_WEEK_START];
            var rows = Store.sessions();
            var stored = Store.get(Store.KEY_ALERTS);
            if (!(stored instanceof Array) || stored.size() < AL_STARTS) {
                firstRun(summary, rows, schema);
                return false;
            }
            var state = stored as Array<Number>;
            var handled = state.slice(AL_STARTS, null);
            _state = state;
            _handled = handled;
            _rows = rows;

            _apiSeen = ApiState.seen();
            _apiWorking = ApiState.working();
            apiKey();
            recap(state, start, today, Clock.now().value());
            goal(state, summary, start, schema);
            workouts(rows, handled, today, schema);
            save();
        } catch (e) {
            Journal.problem("NOTIFY_FAIL," + Clock.now().value() + "," + e.getErrorMessage());
        }
        _state = null;
        _handled = null;
        _rows = null;
        return _taken;
    }

    //! Writes the marks made so far. offer() calls it just before showing an alert, so a wake the
    //! watch kills while showing one loses that alert rather than repeating it on every wake;
    //! check() calls it at the end. Does nothing outside check(), where tests call recap() and
    //! goal() directly.
    function save() as Void {
        var state = _state;
        var marked = _handled;
        var rows = _rows;
        if (state == null || marked == null || rows == null) {
            return;
        }
        // A mark is kept while its row is: rows past KEEP_SEC are dropped only when the next
        // row is written, and an aged row without its mark alerted again on every wake.
        var cutoff = Clock.now().value() - Store.KEEP_SEC;
        var inRows = [] as Array<Number>;
        for (var i = 0; i < rows.size(); i++) {
            inRows.add(rows[i][Store.S_START]);
        }
        var next = [state[AL_GOAL], state[AL_GOAL_NUDGE], state[AL_RECAP]] as Array<Number>;
        for (var i = 0; i < marked.size(); i++) {
            if (marked[i] >= cutoff || inRows.indexOf(marked[i]) >= 0) {
                next.add(marked[i]);
            }
        }
        if (!Store.put(Store.KEY_ALERTS, next as Array<Storage.ValueType>)) {
            Rebuild.storeFail("alerts");
        }
    }

    //! A new wake's one alert, still unused. Tests call it before recap() and goal().
    function begin(foreground as Boolean) as Void {
        _taken = false;
        _foreground = foreground;
    }

    //! The first wake on this version: everything already due is marked, so nothing old fires.
    function firstRun(summary as Array<Number>, rows as Array<Array<Number>>, schema as Schema) as Void {
        var start = summary[Store.W_WEEK_START];
        var state = [start, start, start - 7 * Week.DAY] as Array<Number>;
        var goal = Week.currentGoal();
        if (weekTotal(summary, false, schema) < goal) {
            state[AL_GOAL] = 0;
        }
        if (weekTotal(summary, true, schema) < goal) {
            state[AL_GOAL_NUDGE] = 0;
        }
        for (var i = 0; i < rows.size(); i++) {
            state.add(rows[i][Store.S_START]);
        }
        Store.put(Store.KEY_ALERTS, state as Array<Storage.ValueType>);
        Journal.diag("NOTIFY," + Clock.now().value() + ",first," + start + "," + rows.size() + ",0,first");
    }

    //! Last week's recap, on the week's first day from 09:00, from its stored record.
    function recap(state as Array<Number>, start as Number, today as Number, now as Number) as Void {
        var last = start - 7 * Week.DAY;
        if (state[AL_RECAP] == last || today != start || now < start + RECAP_FROM_SEC) {
            return;
        }
        state[AL_RECAP] = last;
        var weeks = Store.weeks();
        for (var i = 0; i < weeks.size(); i++) {
            var week = weeks[i];
            if (week[Store.P_WEEK_START] == last) {
                var low = week[Store.P_LOW];
                var target = week[Store.P_GOAL];
                var met = low >= target;
                offer("recap", last, low, target,
                    (met ? "Last week: goal met\n" : "Last week: missed\n") + total(low, target),
                    met ? StepAlert.ICON_RECAP_MET : StepAlert.ICON_RECAP_MISSED);
                return;
            }
        }
        // A week that ended before the install has no record, and nothing to recap.
        journal("recap", last, 0, 0, "none");
    }

    //! Goal reached on the low end, once a week; or, when only the high end reaches it, a nudge.
    function goal(state as Array<Number>, summary as Array<Number>, start as Number, schema as Schema) as Void {
        var target = Week.currentGoal();
        var low = weekTotal(summary, false, schema);
        if (low >= target) {
            if (state[AL_GOAL] != start) {
                state[AL_GOAL] = start;
                // The nudge is moot once the goal is reached.
                state[AL_GOAL_NUDGE] = start;
                offer("goal", start, low, target, "Goal reached!\n" + total(low, target), StepAlert.ICON_GOAL);
            }
            return;
        }
        if (state[AL_GOAL_NUDGE] != start && weekTotal(summary, true, schema) >= target) {
            state[AL_GOAL_NUDGE] = start;
            // With a working key the answer comes from Garmin, not from the user (api-heart-rate).
            offer("goalnudge", start, low, target,
                "Goal in reach\n" + (_apiWorking ? PENDING : "Check your workouts"), StepAlert.ICON_NUDGE);
        }
    }

    //! Each session row not yet handled, newest first: its points if it raises its day, a nudge
    //! if it's unsure and its answer could, or only a mark. Returns every start now handled.
    function workouts(rows as Array<Array<Number>>, handled as Array<Number>, today as Number,
                      schema as Schema) as Array<Number> {
        var fresh = [] as Array<Array<Number>>;
        for (var i = rows.size() - 1; i >= 0; i--) {
            if (handled.indexOf(rows[i][Store.S_START]) < 0) {
                fresh.add(rows[i]);
            }
        }
        if (fresh.size() == 0) {
            return handled;
        }
        var stored = Store.get(Store.KEY_STEPS);
        var steps = stored != null ? stored as Array<Number> : [] as Array<Number>;
        var manual = Store.manual();
        for (var i = 0; i < fresh.size(); i++) {
            var row = fresh[i];
            var start = row[Store.S_START];
            handled.add(start);
            var day = dayOf(Week.sessionDay(row, schema), today);
            var daySteps = Week.stepsOn(steps, day);
            var dayLow = Week.day(day, rows, daySteps, manual, schema)[Week.D_LOW];
            if (unsure(row)) {
                // Answering can only raise the day: its low end is already counted. A row waiting
                // for Garmin gets its range at once, with no question (decided 5 Dec).
                if (row[Store.S_HIGH] > dayLow) {
                    var waits = ApiState.waits(row, _apiSeen, _apiWorking, Clock.now().value());
                    offer(waits ? "pending" : "nudge", start, row[Store.S_LOW], row[Store.S_HIGH],
                        "+" + row[Store.S_LOW] + " or +" + row[Store.S_HIGH] + "?\n"
                        + (waits ? PENDING : "Check your workout"), StepAlert.ICON_NUDGE);
                } else {
                    journal("nudge", start, row[Store.S_LOW], row[Store.S_HIGH], "none");
                }
                continue;
            }
            var others = [] as Array<Array<Number>>;
            for (var j = 0; j < rows.size(); j++) {
                if (rows[j][Store.S_START] != start) {
                    others.add(rows[j]);
                }
            }
            var gain = dayLow - Week.day(day, others, daySteps, manual, schema)[Week.D_LOW];
            var minutes = row[Store.S_DURATION] / 60;
            if (gain > 0) {
                offer("workout", start, gain, minutes, "+" + gain + " points\n" + minutes + " min workout", StepAlert.ICON_WORKOUT);
            } else {
                journal("workout", start, 0, minutes, "none");
            }
        }
        return handled;
    }

    //! A row the user could still settle: a band across a tier line, or no heart rate at all.
    function unsure(row as Array<Number>) as Boolean {
        return ApiState.unsure(row);
    }

    //! Once per key that Garmin refused (decided 5 Dec): the questions are back, and the user
    //! needs a new key. Marked in KEY_API_STATE before it's offered, as every alert is.
    function apiKey() as Void {
        if (ApiState.key() == null) {
            return;
        }
        var state = ApiState.state();
        if (state[ApiState.K_EXPIRED] == 0 || state[ApiState.K_ALERTED] == state[ApiState.K_KEY]) {
            return;
        }
        state[ApiState.K_ALERTED] = state[ApiState.K_KEY];
        ApiState.putState(state);
        offer("apikey", state[ApiState.K_EXPIRED], 0, 0, "API key expired\nPaste a new one in\nphone settings",
            StepAlert.ICON_NUDGE);
    }

    //! The week's total on its low (or high) end: the days before today, and today's best of
    //! its steps, sessions and manual entries, as the glance adds it up.
    function weekTotal(summary as Array<Number>, high as Boolean, schema as Schema) as Number {
        var stepPoints = Classifier.stepPoints(summary[Store.W_TODAY_STEPS], schema);
        var best = summary[high ? Store.W_TODAY_HIGH : Store.W_TODAY_LOW];
        return summary[high ? Store.W_PREV_HIGH : Store.W_PREV_LOW] + (stepPoints > best ? stepPoints : best);
    }

    //! Shows the alert if this wake hasn't shown one, the app is closed and alerts are on;
    //! otherwise only journals it. The caller has already marked it.
    function offer(kind as String, key as Number, a as Number, b as Number, body as String, icon as Number) as Void {
        var outcome;
        if (_foreground) {
            outcome = "silent";
        } else if (!StepAlert.enabled()) {
            outcome = "off";
        } else if (_taken) {
            outcome = "skipped";
        } else {
            save();
            outcome = StepAlert.show(body, icon);
            _taken = outcome.equals("sent") || outcome.equals("fail");
        }
        journal(kind, key, a, b, outcome);
    }

    //! NOTIFY,<epoch>,<kind>,<key>,<a>,<b>,<outcome>: the step alert's tag, with the kind where
    //! its line has the day.
    function journal(kind as String, key as Number, a as Number, b as Number, outcome as String) as Void {
        var line = "NOTIFY," + Clock.now().value() + "," + kind + "," + key + "," + a + "," + b + "," + outcome;
        if (outcome.equals("fail")) {
            Journal.problem(line);
        } else if (outcome.equals("sent")) {
            Journal.result(line);
        } else {
            Journal.diag(line);
        }
    }

    //! The local midnight starting the day that holds `at`, from today's (as Confirm.dayOf,
    //! which is foreground only).
    function dayOf(at as Number, today as Number) as Number {
        if (at >= today) {
            return today + (at - today) / Week.DAY * Week.DAY;
        }
        return today - (today - at + Week.DAY - 1) / Week.DAY * Week.DAY;
    }

    //! A body's second line for the goal alerts: "612 / 600 points". At most 20 characters at
    //! four-figure totals, the most the vivoactive 5 fits on a line.
    function total(low as Number, target as Number) as String {
        return thousands(low) + " / " + thousands(target) + " points";
    }

    function thousands(n as Number) as String {
        return n < 0 ? "-" + StepAlert.thousands(-n) : StepAlert.thousands(n);
    }
}
