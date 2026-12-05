import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;

//! Settling a tentative session with the user's yes/no answers (D-033, ROADMAP #029).
//!
//! Every session row has a **window** of average HRs it could have had: its band (D-036), or,
//! with too few samples or none, everything from FLOOR_BPM up. A question names a line inside the
//! window, found by probing Classifier, never by tier arithmetic: "was its average 128 or more?".
//! Yes keeps the window from 128 up, no keeps it below 128, and the row is re-scored over what's
//! left. When the low and high points meet, the session is confirmed.
//!
//! Answers are kept in Store.KEY_ANSWERS, which only the foreground writes. The background
//! rewrites the session rows, so a row can lose its answer; reapply() puts it back.
module Confirm {

    //! The bottom of the window when the average isn't known or isn't trusted: low enough to
    //! score nothing on heart rate, so the window's low end is the session's no-HR score.
    const FLOOR_BPM = 40;
    //! The top of an unknown session's window: above any max HR, where the score is the same as
    //! at 100%. Not the max HR itself, which a stored answer would keep after it changed
    //! (ROADMAP #036).
    const CEILING_BPM = 240;

    function answers() as Array<Array<Number>> {
        var value = Store.get(Store.KEY_ANSWERS);
        return value != null ? value as Array<Array<Number>> : [] as Array<Array<Number>>;
    }

    function answerIn(answers as Array<Array<Number>>, start as Number) as Array<Number>? {
        for (var i = 0; i < answers.size(); i++) {
            if (answers[i][Store.A_START] == start) {
                return answers[i];
            }
        }
        return null;
    }

    //! The row's session as Classifier takes it, with no heart rate set.
    function session(row as Array<Number>) as SessionSummary {
        return ApiState.session(row);
    }

    //! The window a rebuilt row's range came from (D-033, D-036): its band, or from FLOOR_BPM
    //! when the samples were too few to trust (its low end is the no-HR score) or there was no
    //! heart rate at all.
    function rebuiltWindow(row as Array<Number>) as Array<Number> {
        var avgX10 = row[Store.S_AVG_X10];
        var band = Rebuild.band(row[Store.S_DURATION] / 60);
        if (row[Store.S_HR_SOURCE] == Store.HR_NONE || avgX10 < 0) {
            return [FLOOR_BPM, CEILING_BPM] as Array<Number>;
        }
        // Rounded as Rebuild.scoreRow rounds the average it scored.
        var avg = (avgX10 + 5) / 10;
        if ((row[Store.S_FLAGS] & Store.FLAG_SPARSE) != 0) {
            return [FLOOR_BPM, avg + band] as Array<Number>;
        }
        return [avg - band, avg + band] as Array<Number>;
    }

    //! The row as it was rebuilt: the answer's saved fields put back.
    function rebuiltRow(row as Array<Number>, answer as Array<Number>?) as Array<Number> {
        if (answer == null) {
            return row;
        }
        var rebuilt = row.slice(0, null);
        rebuilt[Store.S_LOW] = answer[Store.A_LOW];
        rebuilt[Store.S_EST] = answer[Store.A_EST];
        rebuilt[Store.S_HIGH] = answer[Store.A_HIGH];
        rebuilt[Store.S_FLAGS] = answer[Store.A_FLAGS];
        rebuilt[Store.S_HR_SOURCE] = answer[Store.A_SOURCE];
        return rebuilt;
    }

    //! A new answer for a row as rebuilt, its window not yet narrowed.
    function freshAnswer(rebuilt as Array<Number>) as Array<Number> {
        var window = rebuiltWindow(rebuilt);
        return [rebuilt[Store.S_START], window[0], window[1], rebuilt[Store.S_LOW], rebuilt[Store.S_EST],
                rebuilt[Store.S_HIGH], rebuilt[Store.S_FLAGS], rebuilt[Store.S_HR_SOURCE], 0] as Array<Number>;
    }

    //! The answer a yes or no to `line` leaves: yes, the window starts at the line; no, it ends
    //! just below it. `restart` drops earlier answers first ("Answer again").
    function narrowed(row as Array<Number>, old as Array<Number>?, yes as Boolean, line as Number,
                      restart as Boolean) as Array<Number> {
        var answer = old != null && !restart ? old.slice(0, null) : freshAnswer(rebuiltRow(row, old));
        if (yes) {
            answer[Store.A_FROM] = line;
        } else {
            answer[Store.A_TO] = line - 1;
        }
        answer[Store.A_AT] = Clock.now().value();
        return answer;
    }

    //! The row scored over the answer's window. Confirmed once the window gives one score;
    //! until then it keeps its rebuilt source, so an unknown session still shows its "+?".
    function applied(row as Array<Number>, answer as Array<Number>, maxHr as Number, schema as Schema) as Array<Number> {
        var scored = row.slice(0, null);
        var range = Classifier.hrRangeIn(session(row), maxHr, answer[Store.A_FROM], answer[Store.A_TO], schema);
        scored[Store.S_LOW] = range[0];
        scored[Store.S_EST] = range[0];
        scored[Store.S_HIGH] = range[1];
        if (range[0] == range[1]) {
            scored[Store.S_HR_SOURCE] = Store.HR_CONFIRMED;
            scored[Store.S_FLAGS] = answer[Store.A_FLAGS] & ~Store.FLAG_TENTATIVE;
        } else {
            scored[Store.S_HR_SOURCE] = answer[Store.A_SOURCE];
            scored[Store.S_FLAGS] = answer[Store.A_FLAGS] | Store.FLAG_TENTATIVE;
        }
        scored[Store.S_AT] = answer[Store.A_AT];
        return scored;
    }

    //! Every whole bpm from fromBpm + 1 to toBpm where the session's points change, as
    //! [bpm, points just below, points from there], lowest first. Found by asking classify,
    //! never by tier arithmetic, and by halving the window: a higher average never earns fewer
    //! points (see Classifier.hrRangeIn), so a stretch whose ends score the same has no line in
    //! it. That is about 8 questions per line instead of one per bpm: walking every bpm of an
    //! unknown session's window, several times over, tripped the watchdog in the simulator.
    //! Only the glance app needs it, so it lives here and not in the shared rules the field
    //! compiles.
    function hrLines(session as SessionSummary, maxHr as Number, fromBpm as Number, toBpm as Number,
                     schema as Schema) as Array<Array<Number>> {
        var lines = [] as Array<Array<Number>>;
        if (toBpm <= fromBpm) {
            return lines;
        }
        var avgHr = session.avgHr;
        var low = pointsAt(session, fromBpm, maxHr, schema);
        var high = pointsAt(session, toBpm, maxHr, schema);
        // Stretches still to search, as [from, to, points at from, points at to], lowest first.
        var stack = [[fromBpm, toBpm, low, high]] as Array<Array<Number>>;
        while (stack.size() > 0) {
            var part = stack[stack.size() - 1];
            stack = stack.slice(0, stack.size() - 1);
            if (part[2] == part[3]) {
                continue;
            }
            if (part[1] - part[0] == 1) {
                lines.add([part[1], part[2], part[3]] as Array<Number>);
                continue;
            }
            var mid = (part[0] + part[1]) / 2;
            var points = pointsAt(session, mid, maxHr, schema);
            // The upper half first, so the lower half comes off the stack first.
            stack.add([mid, part[1], points, part[3]] as Array<Number>);
            stack.add([part[0], mid, part[2], points] as Array<Number>);
        }
        session.avgHr = avgHr;
        return lines;
    }

    function pointsAt(session as SessionSummary, bpm as Number, maxHr as Number, schema as Schema) as Number {
        session.avgHr = bpm;
        return Classifier.classify(session, maxHr, schema).points;
    }

    //! The local midnight starting the day that holds `at`, from today's (as Week does).
    function dayOf(at as Number, today as Number) as Number {
        if (at >= today) {
            return today + (at - today) / Week.DAY * Week.DAY;
        }
        return today - (today - at + Week.DAY - 1) / Week.DAY * Week.DAY;
    }

    //! Days that can still change, newest first: today back to the week's Saturday, then last
    //! week's days until it freezes (Week.FREEZE_SEC). Manual entries go on these days, and only
    //! sessions on them are asked about.
    function editableDays() as Array<Number> {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var today = Clock.today().value();
        var start = Week.weekStart(today, schema);
        var days = [] as Array<Number>;
        for (var day = today; day >= start; day -= Week.DAY) {
            days.add(day);
        }
        if (Clock.now().value() < start + Week.FREEZE_SEC) {
            for (var day = start - Week.DAY; day >= start - 7 * Week.DAY; day -= Week.DAY) {
                days.add(day);
            }
        }
        return days;
    }

    //! Answers a question about the session that started at `start`: yes, its average was `line`
    //! or more. Writes the answer before the row, so a kill in between is mended by reapply().
    function answer(start as Number, yes as Boolean, line as Number, restart as Boolean) as Boolean {
        var checks = new Checks();
        var row = Store.sessionAt(checks.rows, start);
        // A frozen week never changes (Week.FREEZE_SEC), whatever the screens offer, and
        // Garmin's exact average is never answered over (api-heart-rate).
        if (row == null || !checks.editable(row) || checks.apiAverage(start) > 0) {
            return false;
        }
        var maxHr = checks.maxHrFor(row);
        if (maxHr <= 0) {
            return false;
        }
        var answer = narrowed(row, checks.answerFor(start), yes, line, restart);
        if (!putAnswer(checks.answers, answer, start)) {
            return false;
        }
        var scored = ApiState.apply(applied(row, answer, maxHr, checks.schema), checks.apiSeen, maxHr, checks.schema);
        if (!Store.upsertSession(scored)) {
            Rebuild.storeFail("sessions");
        }
        Week.update();
        journal(yes ? "yes" : "no", line, answer, row, scored, maxHr);
        finish();
        return true;
    }

    //! Puts the session back as it was rebuilt and forgets its answers. The row goes first, so
    //! a kill in between leaves an answer that reapply() makes good again, never a row that no
    //! answer explains.
    function clear(start as Number) as Boolean {
        var rows = Store.sessions();
        var row = Store.sessionAt(rows, start);
        var all = answers();
        var answer = answerIn(all, start);
        var checks = new Checks();
        // A session Garmin settled offers no "Answer again" (decided 5 Dec): clearing would only
        // drop the hand answer under it.
        if (row == null || answer == null || !checks.editable(row) || checks.apiAverage(start) > 0) {
            return false;
        }
        var restored = rebuiltRow(row, answer);
        restored[Store.S_AT] = Clock.now().value();
        if (!Store.upsertSession(restored)) {
            Rebuild.storeFail("sessions");
            return false;
        }
        all.remove(answer);
        if (!Store.put(Store.KEY_ANSWERS, all as Array<Storage.ValueType>)) {
            Rebuild.storeFail("answers");
        }
        Week.update();
        journal("clear", -1, answer, row, restored, Store.number(Store.KEY_MAX_HR, 0));
        finish();
        return true;
    }

    //! Applies every stored answer, and every average Garmin gave (api-heart-rate), whose row
    //! doesn't show it: after a kill between two writes, or a wake that wrote the rows back
    //! without it. Garmin's average goes last, over any answer. Runs at every app open. Returns
    //! how many rows it mended. A frozen week's rows are left alone, or a new max HR would move
    //! them.
    function reapply() as Number {
        var checks = new Checks();
        var mended = 0;
        for (var i = 0; i < checks.rows.size(); i++) {
            var row = checks.rows[i];
            var start = row[Store.S_START];
            var answer = checks.answerFor(start);
            var avg = checks.apiAverage(start);
            if ((answer == null && avg <= 0) || !checks.editable(row)) {
                continue;
            }
            var maxHr = checks.maxHrFor(row);
            if (maxHr <= 0) {
                continue;
            }
            var scored = answer != null ? applied(row, answer, maxHr, checks.schema) : row;
            scored = ApiState.apply(scored, checks.apiSeen, maxHr, checks.schema);
            if (shows(row, scored)) {
                continue;
            }
            if (Store.upsertSession(scored)) {
                if (answer != null) {
                    journal("heal", -1, answer, row, scored, maxHr);
                }
                if (avg > 0) {
                    Journal.result("APIHR," + Clock.now().value() + "," + start + "," + avg + ","
                        + row[Store.S_LOW] + "," + row[Store.S_HIGH] + "," + scored[Store.S_LOW] + ","
                        + scored[Store.S_HIGH] + "," + maxHr);
                }
                mended++;
            } else {
                Rebuild.storeFail("sessions");
            }
        }
        if (mended > 0) {
            Week.update();
            finish();
        }
        return mended;
    }

    //! Whether the row already scores as `scored` does (when it was written doesn't matter).
    function shows(row as Array<Number>, scored as Array<Number>) as Boolean {
        for (var i = Store.S_LOW; i <= Store.S_FLAGS; i++) {
            if (row[i] != scored[i]) {
                return false;
            }
        }
        return true;
    }

    //! Stores `answer` in place of any earlier one for the session, dropping answers whose rows
    //! have aged out of Storage.
    function putAnswer(all as Array<Array<Number>>, answer as Array<Number>, start as Number) as Boolean {
        var cutoff = Clock.now().value() - Store.KEEP_SEC;
        var kept = [] as Array<Array<Number>>;
        for (var i = 0; i < all.size(); i++) {
            if (all[i][Store.A_START] != start && all[i][Store.A_START] >= cutoff) {
                kept.add(all[i]);
            }
        }
        kept.add(answer);
        if (Store.put(Store.KEY_ANSWERS, kept as Array<Storage.ValueType>)) {
            return true;
        }
        Rebuild.storeFail("answers");
        return false;
    }

    //! CONFIRM,<now>,<start>,<kind>,<line>,<from>,<to>,<rebuilt_x10>,<old_low>,<old_high>,<low>,<high>,<max_hr>
    function journal(kind as String, line as Number, answer as Array<Number>, before as Array<Number>,
                     after as Array<Number>, maxHr as Number) as Void {
        Journal.result("CONFIRM," + Clock.now().value() + "," + answer[Store.A_START] + "," + kind + "," + line
            + "," + answer[Store.A_FROM] + "," + answer[Store.A_TO] + "," + before[Store.S_AVG_X10] + ","
            + before[Store.S_LOW] + "," + before[Store.S_HIGH] + "," + after[Store.S_LOW] + ","
            + after[Store.S_HIGH] + "," + maxHr);
    }

    //! The new journal lines to Storage and, since this is the foreground, to the log file.
    function finish() as Void {
        try {
            Journal.flush();
            Journal.printNew();
        } catch (e) {
            System.println("STOREFAIL," + Clock.now().value() + ",journal");
        }
    }

    //! "128+ bpm", "under 128 bpm" or "128-131 bpm": what the answers say about the average.
    //! Without `unit`, the same without " bpm", where the round screen is short of room.
    function answerText(row as Array<Number>, answer as Array<Number>, unit as Boolean) as String {
        var text = answerWindow(row, answer);
        return unit ? text + " bpm" : text;
    }

    function answerWindow(row as Array<Number>, answer as Array<Number>) as String {
        var rebuilt = rebuiltWindow(rebuiltRow(row, answer));
        var from = answer[Store.A_FROM];
        var to = answer[Store.A_TO];
        if (from > rebuilt[0] && to < rebuilt[1]) {
            return from.format("%d") + "-" + to.format("%d");
        }
        if (to < rebuilt[1]) {
            return "under " + (to + 1).format("%d");
        }
        return from.format("%d") + "+";
    }
}

//! Everything a question needs, read once: the rows, the answers, the manual entries, the
//! steps and max HR. Foreground only.
class Checks {

    var schema as Schema;
    var today as Number;
    var rows as Array<Array<Number>>;
    var answers as Array<Array<Number>>;
    var manual as Array<Array<Number>>;
    var steps as Array<Number>;
    var live as Number;
    //! Garmin's answers (KEY_API_SEEN), and whether a key is set that Garmin hasn't refused.
    var apiSeen as Array<Array<Number>>;
    var apiWorking as Boolean;
    var now as Number;

    public function initialize() {
        schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        today = Clock.today().value();
        rows = Store.sessions();
        answers = Confirm.answers();
        manual = Store.manual();
        var stored = Store.get(Store.KEY_STEPS);
        steps = stored != null ? stored as Array<Number> : [] as Array<Number>;
        live = Week.liveSteps(today);
        apiSeen = ApiState.seen();
        apiWorking = ApiState.working();
        now = Clock.now().value();
    }

    //! Garmin's average for the session, or -1.
    function apiAverage(start as Number) as Number {
        return ApiState.averageIn(apiSeen, start);
    }

    //! Whether the row still waits for Garmin, and so gets no question (decided 5 Dec).
    function apiWaits(row as Array<Number>) as Boolean {
        return ApiState.waits(row, apiSeen, apiWorking, now);
    }

    function answerFor(start as Number) as Array<Number>? {
        return Confirm.answerIn(answers, start);
    }

    //! The max HR on the session's own day (MaxHr.on), or the last one resolved; 0 for none.
    function maxHrFor(row as Array<Number>) as Number {
        var maxHr = 0;
        try {
            maxHr = MaxHr.on(schema, new Time.Moment(Week.sessionDay(row, schema)));
        } catch (e) {
            maxHr = 0;
        }
        return maxHr > 0 ? maxHr : Store.number(Store.KEY_MAX_HR, 0);
    }

    function dayOfRow(row as Array<Number>) as Number {
        return Confirm.dayOf(Week.sessionDay(row, schema), today);
    }

    function stepsOn(day as Number) as Number {
        return day == today ? live : Week.stepsOn(steps, day);
    }

    //! The day's model with `row` in place of the stored row with its start, or left out.
    function dayWith(row as Array<Number>, leaveOut as Boolean) as Array<Number> {
        var day = dayOfRow(row);
        var others = [] as Array<Array<Number>>;
        for (var i = 0; i < rows.size(); i++) {
            if (rows[i][Store.S_START] != row[Store.S_START]) {
                others.add(rows[i]);
            }
        }
        if (!leaveOut) {
            others.add(row);
        }
        return Week.day(day, others, stepsOn(day), manual, schema);
    }

    //! The line to ask about, as [bpm, points below, points from there], or null when no answer
    //! could change the day: the lowest line in the window whose points beat the best low of
    //! everything else that day (D-033). `answer` is the window so far, null for none.
    function questionWith(row as Array<Number>, answer as Array<Number>?) as Array<Number>? {
        // A row waiting for Garmin's exact average gets no question until it stops waiting
        // (api-heart-rate); a row Garmin settled is firm, so it has none either.
        if (row[Store.S_HIGH] <= row[Store.S_LOW] || apiWaits(row)) {
            return null;
        }
        var maxHr = maxHrFor(row);
        if (maxHr <= 0) {
            return null;
        }
        var rest = dayWith(row, true)[Week.D_LOW];
        if (row[Store.S_HIGH] <= rest) {
            return null;
        }
        var window = answer != null ? [answer[Store.A_FROM], answer[Store.A_TO]] as Array<Number>
                                    : Confirm.rebuiltWindow(row);
        var lines = Confirm.hrLines(Confirm.session(row), maxHr, window[0], window[1], schema);
        for (var i = 0; i < lines.size(); i++) {
            if (lines[i][2] > rest) {
                return lines[i];
            }
        }
        return null;
    }

    //! The question for the stored row: from its answers so far, or, with `restart`, from the
    //! row as rebuilt.
    function question(row as Array<Number>, restart as Boolean) as Array<Number>? {
        var answer = answerFor(row[Store.S_START]);
        if (restart) {
            return questionWith(Confirm.rebuiltRow(row, answer), null);
        }
        return questionWith(row, answer);
    }

    function editable(row as Array<Number>) as Boolean {
        return Confirm.editableDays().indexOf(dayOfRow(row)) >= 0;
    }

    //! What answering would do: [the day's low points after it, 1 if another question follows].
    function preview(row as Array<Number>, yes as Boolean, line as Number, restart as Boolean) as Array<Number> {
        var answer = Confirm.narrowed(row, answerFor(row[Store.S_START]), yes, line, restart);
        var scored = Confirm.applied(row, answer, maxHrFor(row), schema);
        // The day as it would be, then the question as it would be on that day.
        var saved = rows;
        rows = [] as Array<Array<Number>>;
        for (var i = 0; i < saved.size(); i++) {
            rows.add(saved[i][Store.S_START] == row[Store.S_START] ? scored : saved[i]);
        }
        var low = dayWith(scored, false)[Week.D_LOW];
        var more = questionWith(scored, answer) != null ? 1 : 0;
        rows = saved;
        return [low, more] as Array<Number>;
    }

    //! The sessions waiting for an answer in the weeks that can still change, newest first.
    function pending() as Array<Array<Number>> {
        var found = [] as Array<Array<Number>>;
        for (var i = rows.size() - 1; i >= 0; i--) {
            if (editable(rows[i]) && question(rows[i], false) != null) {
                found.add(rows[i]);
            }
        }
        return found;
    }

    //! The answered sessions in the weeks that can still change, newest first.
    function answered() as Array<Array<Number>> {
        var found = [] as Array<Array<Number>>;
        for (var i = rows.size() - 1; i >= 0; i--) {
            if (answerFor(rows[i][Store.S_START]) != null && editable(rows[i])) {
                found.add(rows[i]);
            }
        }
        return found;
    }
}
