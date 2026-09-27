import Toybox.Activity;
import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.UserProfile;

//! The spike itself: rebuild a finished activity from the watch's activity history and
//! heart-rate history, score it with the field's own Classifier, and log the result so
//! tools/spike_reconstruct.py can put it next to the field's SESSION line and the FIT file.
//!
//! Every estimator is computed for every session, so which one to trust is decided by the data
//! and not here (ROADMAP #027's tuning/holdout split).
//!
//! **Rewritten 27 Sep 2026 after the first wear week, which recorded nothing usable:**
//! - The history iterator returns **oldest first**, and the old code stopped after 25 entries,
//!   so it only ever saw May–Jul 2025 and reported the gate as failed. The history does move:
//!   each new activity pushed the oldest entry off the front. Now every entry is walked and only
//!   the newest few are kept.
//! - During an activity the HR history holds about one sample a second, and walking thousands
//!   of samples in one wake trips the watchdog, which kills the wake and everything it logged.
//!   A session is now rebuilt as a **job**: at most HrHistory.CHUNK_SAMPLES per wake, its state
//!   saved in Storage, with the temporal event brought forward to 5 minutes until it is done.
//!   A chunk that crashes is retried at half the size, then abandoned as unknown, so one bad
//!   session can never stall the spike.
(:background)
module Reconstruct {

    //! HR source and averaging. The ids match the spec's table and the PC tool's --estimator.
    const ESTIMATORS = ["SH-M", "SH-T", "AM-M", "AM-T"] as Array<String>;
    //! Which estimator's points the glance and the week total use. A display choice only: the
    //! verdict is taken on the PC from all four (and must not be read off the watch).
    const DISPLAY_ESTIMATOR = "SH-T";
    //! Sources in the order a job reads them. SensorHistory first, because the display
    //! estimator comes from it and the glance shouldn't wait for the second source.
    const SOURCES = ["sh", "am"] as Array<String>;

    //! Read history from a little before the session, so a sample that was already holding when
    //! the session started can be clipped into the window (HrWindow.timeWeighted).
    const PRE_WINDOW_SEC = 300;
    //! How far back the periodic probe asks for samples, to measure retention (Q3).
    const PROBE_SEC = 24 * 3600;
    //! The newest history entries kept per read. The watch keeps many more (all of them are
    //! walked, and UAHN logs how many), but only recent ones can still be rebuilt.
    const KEEP_NEWEST = 5;
    //! A bound on the history walk, so an unexpectedly long history can't trip the watchdog.
    //! UAHN's last column says when it was reached.
    const MAX_HISTORY_WALK = 400;
    //! Older activities can't have HR history left and aren't in this week anyway.
    const MAX_AGE_SEC = 7 * 86400;
    //! A chunk that fails this many times in a row is abandoned.
    const MAX_TRIES = 2;
    //! Minutes between wakes: normally, and while a job is part done.
    const TEMPORAL_MINUTES = 60;
    const JOB_MINUTES = 5;

    const TRIGGER_COMPLETED = "completed";
    const TRIGGER_CATCHUP = "catchup";

    const KEY_JOB = "job";

    //! Q1: does this fire for every saved activity, and does it fire for a discarded one? The
    //! sport and sub-sport it carries are logged to compare with the FIT file.
    function onActivityCompleted(sport as Number?, subSport as Number?) as Void {
        SpikeLog.line("COMPLETED," + Time.now().value() + ","
            + (sport != null ? sport : -1) + "," + (subSport != null ? subSport : -1));
        wake(TRIGGER_COMPLETED, false);
    }

    //! The periodic wake: carry on with a job or catch up on anything the trigger missed (Q7),
    //! then, when nothing is pending, measure the HR history (Q3) and log the day's steps (Q8).
    function onTemporalEvent() as Void {
        wake(TRIGGER_CATCHUP, true);
    }

    //! Everything a wake does, **most important first**, with the log flushed before anything
    //! that walks the HR history for measurement only: a watchdog kill there must not take the
    //! findings with it.
    function wake(trigger as String, periodic as Boolean) as Void {
        var pending = hasJob();
        if (!pending) {
            pending = startNextJob(trigger);
        }
        if (pending) {
            pending = workOnJob();
        }
        WeekTally.update();
        if (periodic) {
            Steps.logDaily();
        }
        SpikeLog.flush();
        scheduleNext(pending);
        if (periodic && !pending) {
            HrHistory.logProbe(nextProbeSource(), PROBE_SEC);
            SpikeLog.flush();
        }
    }

    function hasJob() as Boolean {
        return SpikeStore.get(KEY_JOB) != null;
    }

    //! Starts a job for the newest activity not yet processed. Returns whether one started.
    function startNextJob(trigger as String) as Boolean {
        var entries = readHistory(trigger.equals(TRIGGER_COMPLETED));
        var now = Time.now().value();
        for (var i = 0; i < entries.size(); i++) {
            var entry = entries[i];
            var start = entry[0];
            if (start <= 0 || SpikeStore.isDone(start)) {
                continue;
            }
            if (start + entry[1] < now - MAX_AGE_SEC) {
                continue;
            }
            storeDone(start);
            if (entry[1] <= 0) {
                SpikeLog.line("SKIP," + start + ",no_duration");
                continue;
            }
            if (trigger.equals(TRIGGER_CATCHUP)) {
                SpikeLog.line("CATCHUP," + now + "," + start);
            }
            var job = {"e" => entry, "s" => 0, "try" => 0, "n" => 0, "c" => 0};
            if (!SpikeStore.put(KEY_JOB, job as Dictionary<Storage.KeyType, Storage.ValueType>)) {
                SpikeLog.line("STOREFAIL," + now + ",job");
                return false;
            }
            return true;
        }
        return false;
    }

    //! One chunk of the pending job. Returns whether the job still has work left.
    function workOnJob() as Boolean {
        var job = SpikeStore.get(KEY_JOB) as Dictionary<String, Storage.ValueType>;
        var entry = job["e"] as Array<Number>;
        var start = entry[0];
        var end = start + entry[1];
        var sourceIndex = job["s"] as Number;
        var source = SOURCES[sourceIndex];
        var tries = job["try"] as Number;

        if (tries >= MAX_TRIES) {
            // The last attempts never came back: the watchdog, most likely. Give up on this
            // source rather than crash on it every wake.
            SpikeLog.line("ABANDON," + start + "," + source + "," + (job["n"] as Number));
            if (sourceIndex == 0) {
                storeResult([start, -1, -1, 0, DISPLAY_ESTIMATOR, Time.now().value(), entry[1]]
                    as SpikeStore.Result);
            }
            return nextSource(job, sourceIndex);
        }
        // Counted before the work, so a crash inside it is visible to the next wake.
        job["try"] = tries + 1;
        SpikeStore.put(KEY_JOB, job as Dictionary<Storage.KeyType, Storage.ValueType>);

        var startedMs = System.getTimer();
        var state = job["a"];
        var acc = state != null
            ? HrAccumulator.fromArray(state as Array<Number or Float>)
            : new HrAccumulator(start, end);
        var from = acc.lastAt >= 0 ? acc.lastAt : start - PRE_WINDOW_SEC;
        var limit = HrHistory.CHUNK_SAMPLES / (1 + tries);
        var status = HrHistory.stream(source, from, acc, limit);
        job["n"] = (job["n"] as Number) + HrHistory.streamed;
        job["c"] = (job["c"] as Number) + 1;
        SpikeLog.line("CHUNK," + start + "," + source + "," + HrHistory.streamed + ","
            + (status == HrHistory.STREAM_MORE ? 1 : 0) + "," + usedBytes() + ","
            + (System.getTimer() - startedMs));

        if (status == HrHistory.STREAM_MORE) {
            job["a"] = acc.toArray();
            job["try"] = 0;
            if (!SpikeStore.put(KEY_JOB, job as Dictionary<Storage.KeyType, Storage.ValueType>)) {
                SpikeLog.line("STOREFAIL," + Time.now().value() + ",job");
            }
            return true;
        }

        acc.finish();
        var maxHr = resolveMaxHr();
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var prefix = sourceIndex == 0 ? "SH" : "AM";
        emitRecon(prefix + "-M", entry, acc.mean(), acc.count, maxHr, schema);
        var display = emitRecon(prefix + "-T", entry, acc.timeWeighted(), acc.count, maxHr, schema);
        // Mean seconds between samples inside the window: whether the watch samples faster
        // during an activity than at rest, which sets the ceiling on accuracy (Q3, Q4).
        SpikeLog.line("WINDOW," + start + "," + source + "," + acc.count + "," + entry[1] + ","
            + (job["c"] as Number));
        SpikeLog.line("BUDGET," + start + "," + usedBytes() + "," + usedBytes() + ","
            + (System.getTimer() - startedMs));
        if (sourceIndex == 0) {
            storeResult(display);
        }
        return nextSource(job, sourceIndex);
    }

    //! Moves the job on to the next source, or ends it. Returns whether work is left.
    function nextSource(job as Dictionary<String, Storage.ValueType>, sourceIndex as Number) as Boolean {
        if (sourceIndex + 1 >= SOURCES.size()) {
            SpikeStore.remove(KEY_JOB);
            return false;
        }
        job["s"] = sourceIndex + 1;
        job["try"] = 0;
        job["n"] = 0;
        job["c"] = 0;
        job.remove("a");
        if (!SpikeStore.put(KEY_JOB, job as Dictionary<Storage.KeyType, Storage.ValueType>)) {
            SpikeLog.line("STOREFAIL," + Time.now().value() + ",job");
            SpikeStore.remove(KEY_JOB);
            return false;
        }
        return true;
    }

    //! Wake every 5 minutes while a job is part done, hourly otherwise. Registration is only
    //! touched when the mode changes, because re-registering restarts the interval.
    function scheduleNext(pending as Boolean) as Void {
        var minutes = pending ? JOB_MINUTES : TEMPORAL_MINUTES;
        var current = SpikeStore.get("tmin");
        if (current != null && (current as Number) == minutes) {
            return;
        }
        try {
            Background.registerForTemporalEvent(new Time.Duration(minutes * 60));
            SpikeStore.put("tmin", minutes);
            SpikeLog.line("REGISTER," + Time.now().value() + "," + minutes);
        } catch (e) {
            SpikeLog.line("REGISTER_FAIL," + Time.now().value() + "," + e.getErrorMessage());
        }
    }

    //! The two sources were identical in every probe so far, so the probe alternates between
    //! them instead of walking both in one wake.
    function nextProbeSource() as String {
        var last = SpikeStore.get("probe");
        var source = (last != null && (last as String).equals(HrHistory.SOURCE_SENSOR))
            ? HrHistory.SOURCE_MONITOR : HrHistory.SOURCE_SENSOR;
        SpikeStore.put("probe", source);
        return source;
    }

    //! The newest KEEP_NEWEST history entries as [start epoch, duration s, distance m, sport],
    //! **newest first**, with -1 for anything the watch didn't give. Every entry is walked,
    //! because the iterator is oldest first (measured on the VA5), and a UAHN line records how
    //! many there were. The kept rows are logged as UAH lines only when the newest entry has
    //! changed since the last read, or when asked: the Q11 evidence without an hourly flood.
    function readHistory(logRows as Boolean) as Array<Array<Number>> {
        var kept = [] as Array<Array<Number>>;
        if (!(UserProfile has :getUserActivityHistory)) {
            SpikeLog.line("UAHN," + Time.now().value() + ",-1,0");
            return kept;
        }
        var iterator = UserProfile.getUserActivityHistory();
        if (iterator == null) {  // documented as non-null, but reported otherwise on the forum
            SpikeLog.line("UAHN," + Time.now().value() + ",-1,0");
            return kept;
        }
        var total = 0;
        var activity = iterator.next();
        while (activity != null && total < MAX_HISTORY_WALK) {
            var startTime = activity.startTime;
            var duration = activity.duration;
            var distance = activity.distance;
            var type = activity.type;
            keepNewest(kept, [
                startTime != null ? startTime.value() : -1,
                duration != null ? duration.value() : -1,
                distance != null ? distance : -1,
                type != null ? type : -1
            ] as Array<Number>, KEEP_NEWEST);
            total++;
            activity = iterator.next();
        }

        var now = Time.now().value();
        var newest = kept.size() > 0 ? kept[0][0] : -1;
        var lastNewest = SpikeStore.get("uahNewest");
        if (logRows || lastNewest == null || (lastNewest as Number) != newest) {
            for (var i = 0; i < kept.size(); i++) {
                var row = kept[i];
                SpikeLog.line("UAH," + now + "," + i + "," + row[0] + "," + row[1] + "," + row[2]
                    + "," + row[3]);
            }
            SpikeLog.line("UAHN," + now + "," + total + "," + (activity != null ? 1 : 0));
            SpikeStore.put("uahNewest", newest);
        }
        return kept;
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
            kept.remove(kept[kept.size() - 1]);  // the oldest kept row
        }
        kept.add(row);
        for (var i = kept.size() - 1; i > at; i--) {
            kept[i] = kept[i - 1];
        }
        kept[at] = row;
    }

    //! One RECON line, and the Result row the glance and week total use. The reconstructed
    //! average is rounded to the nearest bpm before scoring, because that is the shape of the
    //! number the FIT file records; the unrounded value is logged so the PC tool can see it.
    function emitRecon(estimator as String, entry as Array<Number>, avgHr as Float?, samples as Number,
                       maxHr as Number, schema as Schema) as SpikeStore.Result {
        var start = entry[0];
        var durationSec = entry[1];
        var distanceM = entry[2] >= 0 ? entry[2].toFloat() : null;
        var sport = entry[3] >= 0 ? entry[3] : null;
        var avgBpm = avgHr != null ? (avgHr + 0.5).toNumber() : null;
        var avgHrX10 = avgHr != null ? (avgHr * 10).toNumber() : -1;

        // Duration counts as both timer and elapsed time: the history gives one number, and
        // which one it is is Q2. The HR tiers use elapsed and the speed tiers timer, so a
        // paused session can only be under-scored here, never over-scored.
        var session = new SessionSummary(start, durationSec, durationSec, avgBpm, distanceM, sport);
        var result = Classifier.classify(session, maxHr, schema);
        SpikeLog.line("RECON," + start + "," + estimator + "," + samples + "," + avgHrX10 + ","
            + durationSec + "," + (distanceM != null ? distanceM.toNumber() : -1) + ","
            + (sport != null ? sport : -1) + "," + maxHr + "," + result.points + ","
            + result.reason + "," + boundaryBpmX10(session, maxHr, schema, false) + ","
            + boundaryBpmX10(session, maxHr, schema, true));
        // No heart rate or no max HR is an unknown score, not a zero one — unless the session
        // scored on speed anyway, which needs neither.
        var unknown = result.points == 0
            && (result.reason.equals("no_hr") || result.reason.equals("no_max_hr"));
        return [start, unknown ? -1 : result.points, avgHrX10, samples, estimator,
                Time.now().value(), durationSec] as SpikeStore.Result;
    }

    //! The average HR (x10) at which this session would move up or down a tier, found by asking
    //! Classifier with every other input held. The PC tool therefore never works out tiers
    //! itself (D-015), and the report can say how close to a boundary a session was. -1 when
    //! there is no tier in that direction, or when there is no heart rate to move.
    function boundaryBpmX10(session as SessionSummary, maxHr as Number, schema as Schema,
                            up as Boolean) as Number {
        var avgHr = session.avgHr;
        if (avgHr == null || maxHr <= 0) {
            return -1;
        }
        var basePoints = Classifier.classify(session, maxHr, schema).points;
        var found = -1;
        // One session object, mutated, so the probe allocates nothing in a 64 KB process.
        for (var bpm = up ? avgHr + 1 : avgHr - 1; bpm >= 30 && bpm <= 250; bpm += up ? 1 : -1) {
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

    //! The field's max HR rule, in the background, with the foreground's last resolved value as
    //! the fallback. The source is logged either way.
    function resolveMaxHr() as Number {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var maxHr = 0;
        var source = "live";
        try {
            maxHr = MaxHr.current(schema);
        } catch (e) {
            maxHr = 0;
        }
        if (maxHr <= 0) {
            maxHr = SpikeStore.storedMaxHr();
            source = maxHr > 0 ? "stored" : "none";
        }
        SpikeLog.line("MAXHR," + Time.now().value() + "," + maxHr + "," + source);
        return maxHr;
    }

    function storeResult(result as SpikeStore.Result) as Void {
        if (!SpikeStore.addResult(result)) {
            SpikeLog.line("STOREFAIL," + Time.now().value() + ",results");
        }
    }

    //! A failed markDone means the activity is started again next wake, which shows up as a
    //! duplicate rather than as silence.
    function storeDone(start as Number) as Void {
        if (!SpikeStore.markDone(start)) {
            SpikeLog.line("STOREFAIL," + Time.now().value() + ",done");
        }
    }

    function usedBytes() as Number {
        return System.getSystemStats().usedMemory;
    }
}
