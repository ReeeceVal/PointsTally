import Toybox.Activity;
import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;

//! Rebuilds each finished activity from the watch's activity history and heart-rate history,
//! scores it with the shared Classifier, and keeps the result as a session row (ROADMAP #016,
//! D-032). Every wake does the same thing, whatever woke it: carry on with the current job or
//! start one, refresh the week, and reschedule.
//!
//! A session is rebuilt as a **job**: at most HrHistory.CHUNK_SAMPLES per wake, its state in
//! Storage, the temporal event at 5 minutes while one is pending. A chunk that dies is retried
//! at half the size, then abandoned as unknown, so one bad session can never stall the queue.
//! Each step is safe to be killed after: an activity counts as done only once its row exists,
//! and a job whose row already exists is simply dropped.
(:background)
module Rebuild {

    //! The estimator, named as in #027's tables: SensorHistory, plain mean. D-033's band was
    //! measured on exactly this (minute samples, averaged).
    const ESTIMATOR = "SH-M";
    //! Read history from a little before the session, as the spike did.
    const PRE_WINDOW_SEC = 300;
    //! Unrebuilt history entries kept per read, newest first.
    const KEEP_NEWEST = 5;
    //! A bound on the history walk, so an unexpectedly long history can't trip the watchdog.
    //! The history lists the activity files on the watch, which watches cap at about 200
    //! (history-walk-cap, PLATFORM.md). The iterator is oldest first, so a walk cut short here
    //! never reaches the newest: noteWalk says so rather than failing silently.
    const MAX_HISTORY_WALK = 400;
    //! Older activities can't have HR history left, and their week has frozen.
    const MAX_AGE_SEC = 8 * 86400;
    //! A chunk that fails this many times in a row is abandoned.
    const MAX_TRIES = 2;
    //! Spike rows migrated per wake, so the first wake stays well inside the watchdog.
    const MIGRATE_PER_WAKE = 4;
    //! Minutes between wakes while a rebuild is pending (normally Registration.TEMPORAL_MINUTES).
    const JOB_MINUTES = 5;
    //! How far either side of the average the tier-boundary probe looks.
    const BOUNDARY_SEARCH_BPM = 40;
    //! A wake mark younger than this isn't counted as a killed wake (markWaking).
    const KILL_GRACE_SEC = 60;

    //! Tests only: history entries to use instead of the watch's activity history.
    var historyForTest as Array<Array<Number>>? = null;
    //! How many entries the last readHistory found with no row, not just the ones it kept.
    var unrebuilt as Number = 0;

    enum {
        TRIGGER_COMPLETED,
        TRIGGER_TEMPORAL,
        TRIGGER_OPENED,
        TRIGGER_STEPS     // a steps event at a new step tier (ROADMAP #043)
    }

    function onActivityCompleted(sport as Number?, subSport as Number?) as Void {
        Journal.diag("COMPLETED," + Clock.now().value() + "," + (sport != null ? sport : -1) + ","
            + (subSport != null ? subSport : -1));
        wake(TRIGGER_COMPLETED);
    }

    function wake(trigger as Number) as Void {
        wakeWith(trigger, new SensorSource());
    }

    //! One wake, most important first. Returns whether a rebuild is still pending.
    function wakeWith(trigger as Number, source as HrSource) as Boolean {
        var startedMs = System.getTimer();
        markWaking();
        Health.set(Health.H_LAST_WAKE, Clock.now().value());
        Health.set(Health.H_TRIGGER, trigger);
        Health.bump(Health.H_WAKES);

        migrate();
        var notBefore = installCutoff();
        if (Store.get(Store.KEY_JOB) == null) {
            startNextJob(notBefore);
        }
        var pending = workOnJob(source);
        if (!pending) {
            pending = startNextJob(notBefore);
        }
        // Garmin's averages saved by the last wake's read, scored before the week (api-heart-rate).
        AppTraits.settleApi();
        Week.update();
        var opened = trigger == TRIGGER_OPENED;
        StepAlert.checkAfter(opened, Alerts.check(opened));

        if (trigger != TRIGGER_OPENED) {
            Health.atLeast(Health.H_BG_PEAK, System.getSystemStats().usedMemory);
            Health.atLeast(Health.H_BG_MS, System.getTimer() - startedMs);
        }
        Health.save();
        Journal.flush();
        // An unsure workout waiting for Garmin wakes it every 5 minutes too (api-heart-rate,
        // decided 7 and 8 Dec).
        scheduleNext(pending || ApiState.asksSoon(Store.sessions(), Clock.now().value(),
            System.getDeviceSettings().phoneConnected));
        setWaking(null);
        return pending;
    }

    //! The watch-side stand-in for CIQ_LOG, which apps can't read (ROADMAP #032): a wake marks
    //! Storage as it starts and clears the mark as it ends, so a mark that's still there means
    //! the last wake never finished. One left within KILL_GRACE_SEC may be a wake still running
    //! in the other process (the app opened during a background wake), so it isn't counted.
    function markWaking() as Void {
        var now = Clock.now().value();
        var marked = Store.number(Store.KEY_WAKING, 0);
        if (marked > 0 && now - marked > KILL_GRACE_SEC) {
            Journal.problem("KILLED," + now + "," + marked);
            Health.bump(Health.H_KILLED);
        }
        setWaking(now);
    }

    //! Written past Store.put, so the mark isn't one of the writes a test kill counts.
    function setWaking(value as Number?) as Void {
        try {
            if (value != null) {
                Storage.setValue(Store.KEY_WAKING, value);
            } else {
                Storage.deleteValue(Store.KEY_WAKING);
            }
        } catch (e) {
            // Losing the mark loses one killed-wake count, nothing else.
        }
    }

    //! Starts a job for the newest activity that has no row yet and doesn't end before
    //! `notBefore` (installCutoff). Returns whether one started.
    function startNextJob(notBefore as Number) as Boolean {
        var entries = readHistory(Store.sessions(), MAX_AGE_SEC, KEEP_NEWEST, notBefore);
        // The health screen's "Waiting", counted here because only the background reads the
        // history. It holds while a job runs, since the job's activity is still waiting.
        Health.set(Health.H_WAITING, unrebuilt);
        if (entries.size() == 0) {
            return false;
        }
        var entry = entries[0];
        Journal.diag("UAH," + Clock.now().value() + "," + entry[0] + "," + entry[1] + "," + entry[2]
            + "," + entry[3]);
        if (entry[1] <= 0) {
            // Nothing to rebuild and nothing to score, but it is done.
            if (writeRow(scoreRow(entry, null, 0, 0))) {
                Health.set(Health.H_WAITING, unrebuilt - 1);
            }
            return false;
        }
        var job = {"e" => entry, "try" => 0, "n" => 0, "c" => 0};
        if (!Store.put(Store.KEY_JOB, job as Dictionary<Storage.KeyType, Storage.ValueType>)) {
            storeFail("job");
            return false;
        }
        return true;
    }

    //! One chunk of the pending job. Returns whether the job still has work left.
    function workOnJob(source as HrSource) as Boolean {
        var stored = Store.get(Store.KEY_JOB);
        if (stored == null) {
            return false;
        }
        var job = stored as Dictionary<String, Storage.ValueType>;
        var entry = job["e"] as Array<Number>;
        var start = entry[0];
        if (Store.sessionAt(Store.sessions(), start) != null) {
            // Finished by a wake that was killed before it could drop the job.
            Store.remove(Store.KEY_JOB);
            return false;
        }
        var tries = job["try"] as Number;
        if (tries >= MAX_TRIES) {
            // The last attempts never came back: the watchdog, most likely. Unknown, not lost.
            Journal.problem("ABANDON," + start + ",sh," + (job["n"] as Number));
            Health.bump(Health.H_ABANDONS);
            if (writeRow(scoreRow(entry, null, 0, Store.FLAG_ABANDONED))) {
                Store.remove(Store.KEY_JOB);
            }
            return false;
        }
        // Counted before the work, so a kill inside it is visible to the next wake.
        job["try"] = tries + 1;
        if (!Store.put(Store.KEY_JOB, job as Dictionary<Storage.KeyType, Storage.ValueType>)) {
            storeFail("job");
        }

        var startedMs = System.getTimer();
        var state = job["a"];
        var acc = state != null
            ? HrAccumulator.fromArray(state as Array<Number or Float>)
            : new HrAccumulator(start, start + entry[1]);
        var from = acc.lastAt >= 0 ? acc.lastAt : start - PRE_WINDOW_SEC;
        var status = source.stream(from, acc, HrHistory.CHUNK_SAMPLES / (1 + tries));
        Health.bump(Health.H_CHUNKS);
        job["n"] = (job["n"] as Number) + source.streamed;
        job["c"] = (job["c"] as Number) + 1;
        Journal.diag("CHUNK," + start + ",sh," + source.streamed + ","
            + (status == HrHistory.STREAM_MORE ? 1 : 0) + "," + System.getSystemStats().usedMemory + ","
            + (System.getTimer() - startedMs));

        if (status == HrHistory.STREAM_MORE) {
            job["a"] = acc.toArray();
            job["try"] = 0;
            if (!Store.put(Store.KEY_JOB, job as Dictionary<Storage.KeyType, Storage.ValueType>)) {
                storeFail("job");
            }
            return true;
        }

        acc.finish();
        if (!writeRow(scoreRow(entry, acc.mean(), acc.count, 0))) {
            return true;  // the job stays, and the next wake reads the last chunk again
        }
        Store.remove(Store.KEY_JOB);
        return false;
    }

    //! The session row for a history entry ([start, duration s, distance m, sport]) and a
    //! rebuilt average HR (null when unknown), with its range (D-033, D-036), and its RECON line.
    function scoreRow(entry as Array<Number>, avgHr as Float?, samples as Number, flags as Number) as Array<Number> {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var start = entry[0];
        var duration = entry[1] > 0 ? entry[1] : 0;
        // By the age on the session's day, as Rescore (ROADMAP #036), even when it's rebuilt after
        // a birthday's midnight.
        var maxHr = resolveMaxHr(start + (schema.sessionDayByEnd ? duration : 0));
        var distance = entry[2] >= 0 ? entry[2].toFloat() : null;
        var sport = entry[3] >= 0 ? entry[3] : null;
        // Rounded to the nearest bpm, the shape of the number the FIT file records. The log
        // keeps the unrounded value.
        var avgBpm = avgHr != null ? (avgHr + 0.5).toNumber() : null;

        // The history gives one duration, which is the timer time (measured 1 Oct 2026). Used
        // as both timer and elapsed time, so a paused session can be under-scored, never over.
        var session = new SessionSummary(start, duration, duration, avgBpm, distance, sport);
        var result = Classifier.classify(session, maxHr, schema);
        var scored = score(session, samples, maxHr, flags, schema);
        var low = scored[0];
        var est = scored[1];
        var high = scored[2];
        flags = scored[4];
        var avgX10 = avgHr != null ? (avgHr * 10).toNumber() : -1;

        Journal.result("RECON," + start + "," + ESTIMATOR + "," + samples + "," + avgX10 + ","
            + duration + "," + (distance != null ? distance.toNumber() : -1) + ","
            + (sport != null ? sport : -1) + "," + maxHr + "," + est + "," + result.reason + ","
            + boundaryBpmX10(session, maxHr, schema, false) + ","
            + boundaryBpmX10(session, maxHr, schema, true) + "," + low + "," + high + "," + flags);
        return [start, duration, distance != null ? distance.toNumber() : -1, sport != null ? sport : -1,
                avgX10, samples, low, est, high, scored[3], flags,
                Clock.now().value()] as Array<Number>;
    }

    //! [low, est, high, HR_*, flags], in the row's order from S_LOW, for a session with its
    //! rebuilt average (null when unknown): its range over the band (D-033, D-036). Rescore uses
    //! it too, so a session scored again can't differ from one rebuilt with that max HR.
    function score(session as SessionSummary, samples as Number, maxHr as Number, flags as Number,
                   schema as Schema) as Array<Number> {
        var avgBpm = session.avgHr;
        var duration = session.elapsedSec;
        var range = Classifier.hrRange(session, maxHr, band(duration / 60), schema);
        var low = range[0];
        var high = range[1];
        var known = avgBpm != null && maxHr > 0;
        if (known && samples * 100 * AppTraits.HR_SAMPLE_SEC < PointsConfig.REBUILT_MIN_COVERAGE_PCT * duration) {
            // Too few samples to trust the average at all (D-033): the low end is the score
            // without heart rate.
            flags |= Store.FLAG_SPARSE;
            session.avgHr = null;
            low = Classifier.classify(session, maxHr, schema).points;
            session.avgHr = avgBpm;
        }
        if (high > low) {
            flags |= Store.FLAG_TENTATIVE;
        }
        var est = known ? Classifier.classify(session, maxHr, schema).points : low;
        return [low, est, high, known ? Store.HR_REBUILT : Store.HR_NONE, flags] as Array<Number>;
    }

    //! Writes a rebuilt row, with Garmin's exact average over it if there is one, as every path
    //! that writes a row does (api-heart-rate).
    function writeRow(row as Array<Number>) as Boolean {
        var all = ApiState.seen();
        if (all.size() > 0) {
            var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
            row = ApiState.apply(row, all, resolveMaxHr(Week.sessionDay(row, schema)), schema);
        }
        if (Store.upsertSession(row)) {
            return true;
        }
        storeFail("sessions");
        return false;
    }

    //! The local midnight that starts the week the app was installed in (install-cutoff): a
    //! new user isn't asked about the weeks before it. 0 (no cutoff) for an install older than
    //! MAX_AGE_SEC, which cuts off nothing more, for an install time in the future (the clock
    //! was wrong at the first wake), and before migrate() has stored the install time.
    function installCutoff() as Number {
        var installed = Store.number(Store.KEY_INSTALLED, 0);
        var now = Clock.now().value();
        if (installed <= 0 || installed > now || now - installed > MAX_AGE_SEC) {
            return 0;
        }
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        // From the install day itself, not stepped back from today, so a DST change since the
        // install can't move it; snapped to midnight in case one fell inside the install week.
        var installDay = installed - secondsIntoDay(installed);
        var start = Week.weekStart(installDay, schema);
        var into = secondsIntoDay(start);
        return into < Week.DAY / 2 ? start - into : start + Week.DAY - into;
    }

    //! Seconds since the local midnight before `epoch`.
    function secondsIntoDay(epoch as Number) as Number {
        var info = Gregorian.info(new Time.Moment(epoch), Time.FORMAT_SHORT);
        return (info.hour as Number) * 3600 + (info.min as Number) * 60 + (info.sec as Number);
    }

    //! Whether a history entry started at most `maxAge` ago (`cutoff`), counts on a day at or
    //! after `notBefore` (by its end when `byEnd`, Schema.sessionDayByEnd, else by its start;
    //! by its start when the duration is unknown), and has no row in `rows`.
    function wanted(rows as Array<Array<Number>>?, start as Number, duration as Number, cutoff as Number,
                    notBefore as Number, byEnd as Boolean) as Boolean {
        return start >= cutoff && start + (byEnd && duration > 0 ? duration : 0) >= notBefore
            && (rows == null || Store.sessionAt(rows, start) == null);
    }

    //! The newest `keep` history entries that pass wanted(), as [start epoch, duration s,
    //! distance m, sport], newest first, with -1 for anything the watch didn't give. The
    //! iterator is oldest first (measured on the VA5), so every entry is walked, up to
    //! MAX_HISTORY_WALK.
    function readHistory(rows as Array<Array<Number>>?, maxAge as Number, keep as Number,
                         notBefore as Number) as Array<Array<Number>> {
        var kept = [] as Array<Array<Number>>;
        var cutoff = Clock.now().value() - maxAge;
        // The schema only matters, and is only loaded, when there is a cutoff (a new install).
        var byEnd = notBefore > 0 && PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID).sessionDayByEnd;
        unrebuilt = 0;
        var fake = historyForTest;
        if (fake != null) {
            // The same cap as the watch's walk below.
            var n = fake.size() < MAX_HISTORY_WALK ? fake.size() : MAX_HISTORY_WALK;
            for (var i = 0; i < n; i++) {
                if (wanted(rows, fake[i][0], fake[i][1], cutoff, notBefore, byEnd)) {
                    unrebuilt++;
                    keepNewest(kept, fake[i], keep);
                }
            }
            noteWalk(n, fake.size() > n);
            return kept;
        }
        if (!(UserProfile has :getUserActivityHistory)) {
            return kept;
        }
        var iterator = UserProfile.getUserActivityHistory();
        if (iterator == null) {  // documented as non-null, but reported otherwise on the forum
            return kept;
        }
        var walked = 0;
        var activity = iterator.next();
        while (activity != null && walked < MAX_HISTORY_WALK) {
            walked++;
            var startTime = activity.startTime;
            var start = startTime != null ? startTime.value() : -1;
            if (start > 0) {
                Health.atLeast(Health.H_NEWEST, start);
            }
            var duration = activity.duration;
            var seconds = duration != null ? duration.value() : -1;
            if (wanted(rows, start, seconds, cutoff, notBefore, byEnd)) {
                unrebuilt++;
                var distance = activity.distance;
                var type = activity.type;
                keepNewest(kept, [
                    start,
                    seconds,
                    distance != null ? distance : -1,
                    type != null ? type : -1
                ] as Array<Number>, keep);
            }
            activity = iterator.next();
        }
        // At the cap, `activity` is already the entry after the last one walked.
        noteWalk(walked, activity != null);
        return kept;
    }

    //! Records how many entries the walk saw (Health.H_HISTORY): the entries walked, plus the
    //! one past the cap when the walk was `cutShort`, so a value over MAX_HISTORY_WALK means the
    //! newest activities weren't reached. Journalled once when that starts, not every wake.
    function noteWalk(walked as Number, cutShort as Boolean) as Void {
        var before = Health.values()[Health.H_HISTORY];
        Health.set(Health.H_HISTORY, cutShort ? walked + 1 : walked);
        if (cutShort && before <= MAX_HISTORY_WALK) {
            Journal.problem("HISTCAP," + Clock.now().value() + "," + walked);
        }
    }

    //! Inserts `row` into `kept` (newest start first) and drops the oldest past `limit`.
    function keepNewest(kept as Array<Array<Number>>, row as Array<Number>, limit as Number) as Void {
        var at = kept.size();
        while (at > 0 && kept[at - 1][0] < row[0]) {
            at--;
        }
        if (at >= limit) {
            return;
        }
        if (kept.size() >= limit) {
            kept.remove(kept[kept.size() - 1]);
        }
        kept.add(row);
        for (var i = kept.size() - 1; i > at; i--) {
            kept[i] = kept[i - 1];
        }
        kept[at] = row;
    }

    //! The average HR (x10) at which the session would move down or up a tier, found by asking
    //! Classifier with every other input held, for #032's distance-to-boundary report. -1 when
    //! there's no such tier within BOUNDARY_SEARCH_BPM, or no heart rate.
    function boundaryBpmX10(session as SessionSummary, maxHr as Number, schema as Schema, up as Boolean) as Number {
        var avgHr = session.avgHr;
        if (avgHr == null || maxHr <= 0) {
            return -1;
        }
        var basePoints = Classifier.classify(session, maxHr, schema).points;
        var found = -1;
        var step = up ? 1 : -1;
        for (var bpm = avgHr + step; bpm > 0 && (bpm - avgHr) * step <= BOUNDARY_SEARCH_BPM; bpm += step) {
            session.avgHr = bpm;
            var points = Classifier.classify(session, maxHr, schema).points;
            if (up ? points > basePoints : points < basePoints) {
                found = bpm * 10;
                break;
            }
        }
        session.avgHr = avgHr;
        return found;
    }

    //! The ± bpm band for a rebuilt session this many minutes long: PointsConfig's (D-036),
    //! scaled for this app's watches (AppTraits.BAND_PERCENT) and rounded up, so a scaled band
    //! never narrows.
    function band(minutes as Number) as Number {
        return (Classifier.rebuiltBand(minutes) * AppTraits.BAND_PERCENT + 99) / 100;
    }

    //! The field's max HR rule on the day of `at`, with the foreground's last resolved value as the fallback in
    //! case the background can't read Properties.
    function resolveMaxHr(at as Number) as Number {
        var maxHr = 0;
        try {
            maxHr = MaxHr.on(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID), new Time.Moment(at));
        } catch (e) {
            maxHr = 0;
        }
        if (maxHr > 0) {
            return maxHr;
        }
        maxHr = Store.number(Store.KEY_MAX_HR, 0);
        Journal.diag("MAXHR," + Clock.now().value() + "," + maxHr + "," + (maxHr > 0 ? "stored" : "none"));
        return maxHr;
    }

    //! Every 5 minutes while a rebuild is pending, hourly otherwise. Checked against the
    //! registration itself, not a stored copy: the spike's copy went stale when a registration
    //! was lost, and then a pending job waited an hour.
    function scheduleNext(pending as Boolean) as Void {
        var seconds = (pending ? JOB_MINUTES : Registration.TEMPORAL_MINUTES) * 60;
        try {
            var registered = Background.getTemporalEventRegisteredTime();
            if (registered instanceof Time.Duration && registered.value() == seconds) {
                return;
            }
            Background.registerForTemporalEvent(new Time.Duration(seconds));
        } catch (e) {
            Journal.problem("REGISTER_FAIL," + Clock.now().value() + "," + e.getErrorMessage());
            Journal.flush();
        }
    }

    function storeFail(what as String) as Void {
        Journal.problem("STOREFAIL," + Clock.now().value() + "," + what);
        Health.bump(Health.H_STORE_FAILS);
    }

    //! Once, over the first wakes after v1 replaces the spike: the spike's result rows become
    //! session rows, re-scored with their range from the average HR they hold and the distance
    //! and sport the history still lists, so the current week carries over without reading the
    //! HR history again. Unknown rows are left for an ordinary rebuild. Then the spike's keys go.
    function migrate() as Void {
        if (Store.get(Store.KEY_VERSION) != null) {
            return;
        }
        var old = Store.get("results") as Array<Array<Number or String>>?;
        if (old != null) {
            var rows = Store.sessions();
            var entries = readHistory(null, Store.KEEP_SEC, 20, 0);
            var written = 0;
            for (var i = 0; i < old.size(); i++) {
                var start = old[i][0] as Number;
                var avgX10 = old[i][2] as Number;
                var samples = old[i][3] as Number;
                if (avgX10 < 0 || Store.sessionAt(rows, start) != null) {
                    continue;
                }
                var entry = null as Array<Number>?;
                for (var j = 0; j < entries.size(); j++) {
                    if (entries[j][0] == start) {
                        entry = entries[j];
                    }
                }
                if (entry == null) {
                    continue;
                }
                if (written >= MIGRATE_PER_WAKE) {
                    return;  // the rest on the next wake
                }
                writeRow(scoreRow(entry, avgX10 / 10.0, samples, 0));
                written++;
            }
        }
        var spikeKeys = ["results", "done", "buf", "dropped", "week", "weekDays", "tmin", "probe",
                         "stepsDay", "uahNewest", "steps"] as Array<String>;
        for (var i = 0; i < spikeKeys.size(); i++) {
            Store.remove(spikeKeys[i]);
        }
        Store.put(Store.KEY_INSTALLED, Clock.now().value());
        Store.put(Store.KEY_VERSION, Store.VERSION);
        Journal.diag("MIGRATE," + Clock.now().value() + "," + (old != null ? old.size() : 0));
    }
}
