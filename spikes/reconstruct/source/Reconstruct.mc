import Toybox.Activity;
import Toybox.Application;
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
(:background)
module Reconstruct {

    //! HR source and averaging. The ids match the spec's table and the PC tool's --estimator.
    const ESTIMATORS = ["SH-M", "SH-T", "AM-M", "AM-T"] as Array<String>;
    //! Which estimator's points the glance and the foreground list show. It is a display choice
    //! only: the verdict is taken on the PC from all four (and must not be read off the watch).
    const DISPLAY_ESTIMATOR = "SH-T";

    //! Read history from a little before the session, so a sample that was already holding when
    //! the session started can be clipped into the window (HrWindow.timeWeighted).
    const PRE_WINDOW_SEC = 300;
    //! How far back the periodic probe asks for samples, to measure retention (Q3). A day: the
    //! first 8-hour probe came back with its own cap, so it could never show where the watch's
    //! own limit is. The probe streams, so asking for more costs time rather than memory.
    const PROBE_SEC = 24 * 3600;
    //! A wake has 30 s; two sessions is plenty for a catch-up and keeps the worst case bounded.
    const MAX_PER_WAKE = 2;
    //! Generous, because how many the watch keeps is itself Q2: the VA5 returned exactly 8, and
    //! a cap of 8 could not tell "the watch keeps 8" from "we stopped asking at 8". Anything
    //! beyond this is reported as capped rather than passed over.
    const MAX_HISTORY_ENTRIES = 25;
    //! Raw samples are logged to see where an error comes from, but capped: a log line per
    //! sample per source is the biggest thing a wake writes.
    const MAX_LOGGED_SAMPLES = 150;

    const TRIGGER_COMPLETED = "completed";
    const TRIGGER_CATCHUP = "catchup";

    //! Q1: does this fire for every saved activity, and does it fire for a discarded one? The
    //! sport and sub-sport it carries are logged to compare with the FIT file.
    function onActivityCompleted(sport as Number?, subSport as Number?) as Void {
        SpikeLog.line("COMPLETED," + Time.now().value() + ","
            + (sport != null ? sport : -1) + "," + (subSport != null ? subSport : -1));
        process(TRIGGER_COMPLETED);
    }

    //! The hourly wake: catch up on anything the trigger missed (Q7), then measure the history
    //! sources (Q3) and the step data (Q8).
    function onTemporalEvent() as Void {
        process(TRIGGER_CATCHUP);
        HrHistory.logProbe(HrHistory.SOURCE_SENSOR, PROBE_SEC);
        HrHistory.logProbe(HrHistory.SOURCE_MONITOR, PROBE_SEC);
        Steps.log();
    }

    //! Reconstructs up to MAX_PER_WAKE activities that haven't been processed yet, newest first.
    function process(trigger as String) as Void {
        var entries = readHistory();
        var processed = 0;
        for (var i = 0; i < entries.size() && processed < MAX_PER_WAKE; i++) {
            var start = entries[i][0];
            if (start <= 0 || SpikeStore.isDone(start)) {
                continue;
            }
            reconstruct(entries[i], trigger);
            processed++;
        }
    }

    //! The activity history as [start epoch, duration s, distance m, sport] rows, **newest
    //! first**, with -1 for anything the watch didn't give us. Each row is logged as a UAH line
    //! in the order the iterator gave it, so the log records the watch's order and not ours,
    //! and a UAHN line says how many there were (Q2).
    //!
    //! Measured on the VA5, 20 Sep 2026: the iterator returns **oldest first**, the opposite of
    //! what this function used to assume. process() takes the first few unprocessed entries, so
    //! the assumption mattered — it would have reconstructed the oldest pending activity rather
    //! than the one that just finished. The rows are sorted here instead of trusted.
    function readHistory() as Array<Array<Number>> {
        var entries = [] as Array<Array<Number>>;
        if (!(UserProfile has :getUserActivityHistory)) {
            SpikeLog.line("UAHN," + Time.now().value() + ",-1,0");
            return entries;
        }
        var iterator = UserProfile.getUserActivityHistory();
        if (iterator == null) {  // documented as non-null, but reported otherwise on the forum
            SpikeLog.line("UAHN," + Time.now().value() + ",-1,0");
            return entries;
        }
        var now = Time.now().value();
        var activity = iterator.next();
        var index = 0;
        while (activity != null && index < MAX_HISTORY_ENTRIES) {
            var startTime = activity.startTime;
            var duration = activity.duration;
            var distance = activity.distance;
            var type = activity.type;
            var row = [
                startTime != null ? startTime.value() : -1,
                duration != null ? duration.value() : -1,
                distance != null ? distance : -1,
                type != null ? type : -1
            ] as Array<Number>;
            entries.add(row);
            SpikeLog.line("UAH," + now + "," + index + "," + row[0] + "," + row[1] + ","
                + row[2] + "," + row[3]);
            activity = iterator.next();
            index++;
        }
        SpikeLog.line("UAHN," + now + "," + index + "," + (activity != null ? 1 : 0));
        return sortNewestFirst(entries);
    }

    //! Newest start first. Insertion sort: the history is tens of rows at most, and it allocates
    //! nothing in a 64 KB process.
    function sortNewestFirst(entries as Array<Array<Number>>) as Array<Array<Number>> {
        for (var i = 1; i < entries.size(); i++) {
            var row = entries[i];
            var j = i - 1;
            while (j >= 0 && entries[j][0] < row[0]) {
                entries[j + 1] = entries[j];
                j--;
            }
            entries[j + 1] = row;
        }
        return entries;
    }

    //! One activity: read both HR histories over its window, score it with each estimator, and
    //! record what it cost.
    function reconstruct(entry as Array<Number>, trigger as String) as Void {
        var start = entry[0];
        var durationSec = entry[1];
        if (trigger.equals(TRIGGER_CATCHUP)) {
            SpikeLog.line("CATCHUP," + Time.now().value() + "," + start);
        }
        if (durationSec <= 0) {
            SpikeLog.line("SKIP," + start + ",no_duration");
            storeDone(start);
            return;
        }

        var startedMs = System.getTimer();
        var peakBytes = usedBytes();
        var end = start + durationSec;

        var maxHr = resolveMaxHr();
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var display = null as SpikeStore.Result?;

        var sources = [HrHistory.SOURCE_SENSOR, HrHistory.SOURCE_MONITOR] as Array<String>;
        for (var s = 0; s < sources.size(); s++) {
            var source = sources[s];
            // Bounded by the session's own window, so what a reconstruction costs follows the
            // session's length rather than how late the catch-up ran.
            var samples = HrHistory.readWindow(source, start - PRE_WINDOW_SEC, end);
            if (HrHistory.truncated) {
                // A window cut short is an honest unknown, not an average of its first part.
                SpikeLog.line("TRUNC," + start + "," + source + "," + samples.size());
            }
            logSamples(source, start, end, samples);
            var inside = HrWindow.countInside(samples, start, end);
            var means = [HrWindow.mean(samples, start, end),
                         HrWindow.timeWeighted(samples, start, end)] as Array<Float?>;
            var suffixes = ["-M", "-T"] as Array<String>;
            for (var m = 0; m < means.size(); m++) {
                var estimator = (source.equals(HrHistory.SOURCE_SENSOR) ? "SH" : "AM") + suffixes[m];
                var result = emitRecon(estimator, entry, means[m], inside, maxHr, schema);
                if (estimator.equals(DISPLAY_ESTIMATOR)) {
                    display = result;
                }
            }
            var used = usedBytes();
            if (used > peakBytes) {
                peakBytes = used;
            }
        }

        SpikeLog.line("BUDGET," + start + "," + usedBytes() + "," + peakBytes + ","
            + (System.getTimer() - startedMs));
        storeDone(start);
        if (display != null && !SpikeStore.addResult(display)) {
            SpikeLog.line("STOREFAIL," + Time.now().value() + ",results");
        }
    }

    //! One RECON line, and the [start, points, avg HR x10, samples, estimator, when] row the
    //! glance shows. The reconstructed average is rounded to the nearest bpm before scoring,
    //! because that is the shape of the number the FIT file records; the unrounded value is
    //! logged so the PC tool can see the rounding.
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
        return [start, result.points, avgHrX10, samples, estimator, Time.now().value()]
            as SpikeStore.Result;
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

    //! HRS lines for the samples inside the window, so the PC report can show where an error
    //! comes from. Capped, and the cap itself is logged rather than passed over in silence.
    function logSamples(source as String, start as Number, end as Number,
                        samples as Array<Array<Number>>) as Void {
        var logged = 0;
        for (var i = 0; i < samples.size(); i++) {
            var at = samples[i][0];
            if (at < start || at > end) {
                continue;
            }
            if (logged >= MAX_LOGGED_SAMPLES) {
                SpikeLog.line("HRS," + start + "," + source + ",-1,-1");  // truncated here
                return;
            }
            SpikeLog.line("HRS," + start + "," + source + "," + at + "," + samples[i][1]);
            logged++;
        }
    }

    //! The field's max HR rule, in the background. Whether Properties and UserProfile can be
    //! read here is one of the spec's open questions, so the source is logged either way and
    //! the foreground's last resolved value is the fallback.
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

    //! A Storage write that throws would otherwise end the wake and lose everything in it,
    //! including the reconstruction just made. A failed markDone means the activity is
    //! reconstructed again next wake, which shows up as a duplicate rather than as silence.
    function storeDone(start as Number) as Void {
        if (!SpikeStore.markDone(start)) {
            SpikeLog.line("STOREFAIL," + Time.now().value() + ",done");
        }
    }

    function usedBytes() as Number {
        return System.getSystemStats().usedMemory;
    }
}
