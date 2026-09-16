import Toybox.Lang;

//! The two candidate ways to average heart-rate history samples over a session's window
//! (ROADMAP #027's estimators). Pure: no device, Storage or UI access, so the unit tests in
//! test/HrWindowTest.mc cover it completely.
//!
//! A sample is [epoch seconds, bpm]. Callers filter invalid readings out first, so every
//! sample here is valid. Both ends of the window are inclusive. An empty window is unknown
//! (null), never zero: a session with no samples must not look like a session at 0 bpm
//! (VISION principle 5).
(:background)
module HrWindow {

    //! How long one sample may stand for. The watch samples every couple of minutes (Q3
    //! measures it), so 5 minutes is generous; beyond that the reading is stale and the time is
    //! left uncovered rather than filled in. Without this limit a sample from hours before the
    //! session would "hold" right through it, and a window with no samples at all would get an
    //! average instead of an honest unknown.
    const MAX_HOLD_SEC = 300;

    //! The plain mean of the samples inside the window, ignoring how long each one held.
    function mean(samples as Array<Array<Number>>, start as Number, end as Number) as Float? {
        var sum = 0;
        var n = 0;
        for (var i = 0; i < samples.size(); i++) {
            var at = samples[i][0];
            if (at >= start && at <= end) {
                sum += samples[i][1];
                n++;
            }
        }
        return n > 0 ? sum.toFloat() / n : null;
    }

    //! The time-weighted mean: each sample holds until the next one (or MAX_HOLD_SEC, whichever
    //! comes first), clipped to the window. A sample from before the window that is still
    //! holding when it opens counts for the overlapping part, which matters when the watch
    //! samples every couple of minutes and the session is short. Time no sample stands for is
    //! left out of the average rather than guessed at.
    function timeWeighted(samples as Array<Array<Number>>, start as Number, end as Number) as Float? {
        if (end < start) {
            return null;
        }
        var sorted = sortByTime(samples);
        var weighted = 0.0;
        var seconds = 0;
        for (var i = 0; i < sorted.size(); i++) {
            var from = sorted[i][0];
            // The sample holds until the next one, but never longer than MAX_HOLD_SEC: a gap in
            // the history is a gap, not a plateau.
            var until = from + MAX_HOLD_SEC;
            if (i + 1 < sorted.size() && sorted[i + 1][0] < until) {
                until = sorted[i + 1][0];
            }
            var overlapFrom = from > start ? from : start;
            var overlapTo = until < end + 1 ? until : end + 1;
            var held = overlapTo - overlapFrom;
            if (held > 0) {
                weighted += sorted[i][1] * held;
                seconds += held;
            }
        }
        return seconds > 0 ? weighted / seconds : null;
    }

    //! Oldest first. The history iterators default to newest first, and the ActivityMonitor one
    //! is asked oldest first, so neither order can be assumed.
    function sortByTime(samples as Array<Array<Number>>) as Array<Array<Number>> {
        var sorted = [] as Array<Array<Number>>;
        for (var i = 0; i < samples.size(); i++) {
            sorted.add(samples[i]);
        }
        // Insertion sort: the arrays are tens of samples, and it is stable and allocation-free.
        for (var i = 1; i < sorted.size(); i++) {
            var sample = sorted[i];
            var j = i - 1;
            while (j >= 0 && sorted[j][0] > sample[0]) {
                sorted[j + 1] = sorted[j];
                j--;
            }
            sorted[j + 1] = sample;
        }
        return sorted;
    }

    //! Samples inside the window, for the sample count each RECON line logs.
    function countInside(samples as Array<Array<Number>>, start as Number, end as Number) as Number {
        var n = 0;
        for (var i = 0; i < samples.size(); i++) {
            var at = samples[i][0];
            if (at >= start && at <= end) {
                n++;
            }
        }
        return n;
    }
}
