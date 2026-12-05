import Toybox.Application;
import Toybox.Lang;
import Toybox.System;

//! Scores the stored sessions again after the max HR or birth date changes (ROADMAP #036), so a
//! week is never scored against two different max HRs, and no session stays "to check" on an
//! old max HR with no question left to ask. Only sessions on days that can still change
//! (Confirm.editableDays): a frozen week stays as it is.
//!
//! Each session uses the max HR for its own day, so a birthday doesn't move the workouts before
//! it. The user's answers are kept: an answer is a window of bpm, true whatever the max HR.
//! Nothing records which max HR the rows were scored with. run() changes only rows that score
//! differently, so it runs on every app open, which is how a change made with the app closed
//! (on the phone, or in the Garmin profile) is picked up. Foreground only, like every other
//! writer of answers.
module Rescore {

    //! run(), then whatever menus are open rebuilt. Never throws: the setting itself is saved.
    function apply() as Void {
        try {
            if (run() > 0) {
                Refresh.all();
            }
        } catch (e) {
            System.println("STOREFAIL," + Clock.now().value() + ",rescore");
        }
    }

    //! Returns how many sessions changed. The answers are written before the rows: a kill in
    //! between leaves rows the next run puts right.
    function run() as Number {
        var checks = new Checks();
        var days = Confirm.editableDays();
        var rows = checks.rows;
        var answersChanged = false;
        var lines = [] as Array<String>;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i];
            if (days.indexOf(checks.dayOfRow(row)) < 0) {
                continue;
            }
            var maxHr = checks.maxHrFor(row);
            if (maxHr <= 0) {
                continue;  // nothing to score with: the points it has stand
            }
            var answer = checks.answerFor(row[Store.S_START]);
            var scored = rebuilt(Confirm.rebuiltRow(row, answer), maxHr, checks.schema);
            if (answer != null) {
                // Clear puts these back, so they follow the max HR too.
                answersChanged = saveRebuilt(answer, scored) || answersChanged;
                scored = Confirm.applied(scored, answer, maxHr, checks.schema);
            }
            // Garmin's exact average goes over everything (api-heart-rate).
            scored = ApiState.apply(scored, checks.apiSeen, maxHr, checks.schema);
            if (Confirm.shows(row, scored)) {
                continue;
            }
            rows[i] = scored;
            // RESCORE,<now>,<start>,<old_low>,<old_high>,<low>,<high>,<max_hr>
            lines.add("RESCORE," + Clock.now().value() + "," + row[Store.S_START] + "," + row[Store.S_LOW] + ","
                + row[Store.S_HIGH] + "," + scored[Store.S_LOW] + "," + scored[Store.S_HIGH] + "," + maxHr);
        }
        if (answersChanged && !Store.put(Store.KEY_ANSWERS, checks.answers as Array<Storage.ValueType>)) {
            Rebuild.storeFail("answers");
            return 0;
        }
        if (lines.size() == 0) {
            return 0;
        }
        if (!Store.put(Store.KEY_SESSIONS, rows as Array<Storage.ValueType>)) {
            Rebuild.storeFail("sessions");
            return 0;
        }
        Week.update();
        for (var i = 0; i < lines.size(); i++) {
            Journal.result(lines[i]);
        }
        Confirm.finish();
        return lines.size();
    }

    //! The row as Rebuild.scoreRow would score it with this max HR, from its stored average.
    function rebuilt(row as Array<Number>, maxHr as Number, schema as Schema) as Array<Number> {
        var session = Confirm.session(row);
        var avgX10 = row[Store.S_AVG_X10];
        session.avgHr = avgX10 >= 0 ? (avgX10 + 5) / 10 : null;
        var score = Rebuild.score(session, row[Store.S_SAMPLES], maxHr, row[Store.S_FLAGS] & Store.FLAG_ABANDONED, schema);
        var scored = row.slice(0, null);
        for (var i = 0; i < score.size(); i++) {
            scored[Store.S_LOW + i] = score[i];
        }
        return scored;
    }

    //! Copies the rebuilt score into the answer, and returns whether anything changed. Both
    //! hold low, est and high first, then the source and flags, in opposite orders.
    function saveRebuilt(answer as Array<Number>, scored as Array<Number>) as Boolean {
        var from = [Store.S_LOW, Store.S_EST, Store.S_HIGH, Store.S_FLAGS, Store.S_HR_SOURCE] as Array<Number>;
        var changed = false;
        for (var i = 0; i < from.size(); i++) {
            if (answer[Store.A_LOW + i] != scored[from[i]]) {
                answer[Store.A_LOW + i] = scored[from[i]];
                changed = true;
            }
        }
        return changed;
    }
}
