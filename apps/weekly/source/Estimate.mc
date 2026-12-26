import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.UserProfile;

//! A finished workout's likely points before Garmin has it (weekly-alerts): the watch's activity
//! history gives its length and distance, its minute heart-rate samples an average. The estimate is
//! an activity row like Garmin's, kept apart under KEY_ROWS, and it counts until Garmin's own row
//! for the workout comes. Garmin's figure always replaces it, and nothing is ever asked.
(:background)
module Estimate {

    //! The estimates Garmin hasn't answered: A_* rows, then the points each was worth, and when a
    //! complete list first lacked it (0 for not yet).
    const KEY_ROWS = "estimates";
    const E_POINTS = Data.A_NAME + 1;
    const E_MISSED = Data.A_NAME + 2;

    //! The minute samples read low: by 0.4 to 4.4 bpm, 1.8 on average, over 14 workouts of one
    //! person (the quality ledger, 27 Sep to 21 Oct 2026). Added back; the ALERT lines measure it.
    const ADD_BPM = 2;
    //! At most this many samples in a wake: the watchdog ends one at about 700 (docs/PLATFORM.md).
    const MOST_SAMPLES = 500;
    //! The history's walk, oldest first; watches keep about 200 activities.
    const MOST_WALKED = 400;
    //! A history entry that ended longer ago than this isn't the workout just finished: read
    //! late, the samples are wrong.
    const FRESH_SEC = 3 * 3600;
    //! How far Garmin's start may be from the watch's for the same workout.
    const SAME_SEC = 60;
    //! A workout that complete lists have lacked for this long was deleted. Counted from the first
    //! such list, not the workout: the phone may be back before the watch has uploaded it.
    const GONE_SEC = 6 * 3600;
    //! Rows are kept while a screen shows their week, and more than this never.
    const KEEP_SEC = 15 * 86400;
    const MOST_ROWS = 24;
    //! A workout saved this much later than its timer ran was paused, or saved late.
    const PAUSED_SEC = 120;

    //! [Garmin's start or 0 for one deleted, the points estimated, the moment it counted at] of each
    //! estimate this wake's settle() dropped.
    var answered as Array<Array<Number> > = [];

    //! Tests only: [start, seconds, metres, sport], the workout just finished.
    var entryForTest as Array<Number>? = null;

    //! The estimates that still count: those `acts`, Garmin's rows, has no answer to.
    function pending(acts as Array) as Array {
        var rows = Data.list(KEY_ROWS);
        var out = [] as Array;
        for (var i = 0; i < rows.size(); i++) {
            if (match(acts, (rows[i] as Array)[Data.A_START] as Number) < 0) {
                out.add(rows[i] as Array);
            }
        }
        return out;
    }

    //! The place in `acts` of the workout that started at `start`, or -1.
    function match(acts as Array, start as Number) as Number {
        for (var i = 0; i < acts.size(); i++) {
            if ((((acts[i] as Array)[Data.A_START] as Number) - start).abs() <= SAME_SEC) {
                return i;
            }
        }
        return -1;
    }

    //! The points this wake's answer replaced for the workout that started at `start`, or 0.
    function wasWorth(start as Number) as Number {
        for (var i = 0; i < answered.size(); i++) {
            if (answered[i][0] == start) {
                return answered[i][1];
            }
        }
        return 0;
    }

    //! Estimates the workout just finished and stores it. Returns its row, or null when there is
    //! none to estimate: a discarded workout never reaches the history.
    function add(now as Number) as Array? {
        var fake = entryForTest;
        var entry = fake != null ? fake : newest();
        if (entry == null || entry[1] <= 0 || entry[0] + entry[1] < now - FRESH_SEC) {
            Data.alert("workout,none," + (entry != null ? entry[0] : 0));
            return null;
        }
        var rows = Data.list(KEY_ROWS);
        if (match(rows, entry[0]) >= 0 || match(Data.list(Data.KEY_ACTS), entry[0]) >= 0) {
            Data.alert("workout,known," + entry[0]);
            return null;
        }
        // The history doesn't say where the pauses were, so a paused workout is averaged to now, or the
        // pause would push its end, often the easy part, out of the average.
        var end = entry[0] + entry[1];
        var read = average(entry[0], now - end > PAUSED_SEC ? now : end, now);
        var row = rowOf(entry, read[0], read[1]);
        var kept = [] as Array;
        for (var i = 0; i < rows.size(); i++) {
            if (((rows[i] as Array)[Data.A_START] as Number) > now - KEEP_SEC && rows.size() - i < MOST_ROWS) {
                kept.add(rows[i] as Array);
            }
        }
        kept.add(row);
        rows = kept;
        Data.put(KEY_ROWS, rows as Array<Storage.ValueType>);
        Data.alert("workout," + entry[0] + "," + entry[1] + "," + entry[2] + "," + entry[3] + "," + read[0] + ","
            + read[1] + "," + (row[Data.A_AVG] as Number) + "," + (row[E_POINTS] as Number));
        return row;
    }

    //! The row for a history entry, with `samples` samples that add up to `sum`. The history has
    //! only the timer's time, so a paused workout's length is taken low.
    function rowOf(entry as Array<Number>, samples as Number, sum as Number) as Array {
        // Too few samples to stand for the workout: no heart rate, so only its speed can score.
        var known = samples > 0 && samples * 60 * 100 >= PointsConfig.REBUILT_MIN_COVERAGE_PCT * entry[1];
        var avg = known ? (sum + samples / 2) / samples + ADD_BPM : -1;
        var row = [entry[0], entry[1], entry[1], entry[2] > 0 ? entry[2] : 0, entry[3], avg, "Workout"] as Array;
        row.add(Tally.points(row, Tally.schema()));
        row.add(0);
        return row;
    }

    //! The newest activity in the watch's history as [start, seconds, metres, sport], or null.
    function newest() as Array<Number>? {
        if (!(UserProfile has :getUserActivityHistory)) {
            return null;
        }
        // Null has been seen where the documentation says there is always one.
        var history = UserProfile.getUserActivityHistory() as UserProfile.UserActivityHistoryIterator?;
        if (history == null) {
            return null;
        }
        var last = null as Array<Number>?;
        var item = history.next();
        for (var i = 0; item != null && i < MOST_WALKED; i++) {
            var start = item.startTime;
            var length = item.duration;
            if (start != null && length != null && (last == null || start.value() > last[0])) {
                var distance = item.distance;
                var type = item.type;
                last = [start.value(), length.value(), distance != null ? distance.toNumber() : 0,
                    type != null ? type as Number : -1] as Array<Number>;
            }
            item = history.next();
        }
        return last;
    }

    //! [samples, their sum] of the heart rate from `from` to `to`; no samples when it can't be
    //! read, or there are more than one wake can walk.
    function average(from as Number, to as Number, now as Number) as Array<Number> {
        var none = [0, 0] as Array<Number>;
        if (!(Toybox has :SensorHistory) || !(SensorHistory has :getHeartRateHistory) || (to - from) / 60 > MOST_SAMPLES) {
            return none;
        }
        var samples = SensorHistory.getHeartRateHistory({:period => new Time.Duration(now - from + 1),
            :order => SensorHistory.ORDER_OLDEST_FIRST}) as SensorHistory.SensorHistoryIterator?;
        if (samples == null) {
            return none;
        }
        var count = 0;
        var sum = 0;
        var sample = samples.next();
        for (var i = 0; sample != null; i++) {
            if (i >= MOST_SAMPLES) {
                return none;
            }
            var when = sample.when;
            var bpm = sample.data;
            if (when != null && when.value() > to) {
                break;
            }
            if (when != null && bpm != null && bpm > 0 && when.value() >= from) {
                count++;
                sum += bpm.toNumber();
            }
            sample = samples.next();
        }
        return [count, sum] as Array<Number>;
    }

    //! After Garmin's rows are stored: drops the estimates they answer, logging how each did, and
    //! those of workouts that were deleted. `complete`: Garmin's list was read from its top to its
    //! end, or to an activity the app had.
    function settle(acts as Array, complete as Boolean, now as Number) as Void {
        answered = [] as Array<Array<Number> >;
        var rows = Data.list(KEY_ROWS);
        if (rows.size() == 0) {
            return;
        }
        var changed = false;
        var left = [] as Array;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i] as Array;
            var start = row[Data.A_START] as Number;
            var at = match(acts, start);
            if (at >= 0) {
                var real = acts[at] as Array;
                Data.alert("garmin," + start + "," + (real[Data.A_AVG] as Number) + "," + (real[Data.A_ELAPSED] as Number) + ","
                    + Tally.points(real, Tally.schema()) + "," + (row[Data.A_AVG] as Number) + "," + (row[E_POINTS] as Number));
                answered.add([real[Data.A_START] as Number, row[E_POINTS] as Number, Tally.countsAt(row, Tally.schema())] as Array<Number>);
                changed = true;
                continue;
            }
            if (complete) {
                var missed = row[E_MISSED] as Number;
                if (missed > 0 && now - missed > GONE_SEC) {
                    Data.alert("gone," + start);
                    answered.add([0, row[E_POINTS] as Number, Tally.countsAt(row, Tally.schema())] as Array<Number>);
                    changed = true;
                    continue;
                }
                if (missed == 0) {
                    row[E_MISSED] = now;
                    changed = true;
                }
            }
            left.add(row);
        }
        if (changed) {
            Data.put(KEY_ROWS, left as Array<Storage.ValueType>);
        }
    }
}

//! How often the background asks Garmin: every 30 minutes, and sooner for a while after a workout,
//! so an estimate doesn't stand for long.
(:background, :glance)
module Wakes {

    const USUAL_MINUTES = 30;
    //! The least the watch allows.
    const SOON_MINUTES = 5;
    //! How many sooner wakes a workout gets before the usual ones return.
    const SOON_WAKES = 3;
    const KEY_LEFT = "soon";

    function register(minutes as Number) as Void {
        var seconds = minutes * 60;
        var set = Background.getTemporalEventRegisteredTime();
        if (!(set instanceof Time.Duration) || set.value() != seconds) {
            Background.registerForTemporalEvent(new Time.Duration(seconds));
        }
    }

    function soon() as Void {
        Data.put(KEY_LEFT, SOON_WAKES);
        register(SOON_MINUTES);
    }

    //! As a wake begins, before anything that could end it early.
    function count() as Void {
        var left = Data.number(KEY_LEFT, 0);
        if (left > 0) {
            Data.put(KEY_LEFT, left - 1);
        }
        if (left <= 1) {
            register(USUAL_MINUTES);
        }
    }
}
