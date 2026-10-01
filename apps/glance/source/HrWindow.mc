import Toybox.Lang;

//! The two candidate ways to average heart-rate history samples over a session's window
//! (ROADMAP #027's estimators). Pure: no device, Storage or UI access, so the unit tests in
//! test/HrWindowTest.mc cover it completely.
//!
//! A sample is [epoch seconds, bpm]. Callers filter invalid readings out first, so every
//! sample here is valid. Both ends of the window are inclusive. An empty window is unknown
//! (null), never zero: a session with no samples must not look like a session at 0 bpm
//! (VISION principle 5).
//!
//! The arithmetic lives in HrAccumulator, which takes one sample at a time. Measured on the VA5,
//! 27 Sep 2026: during an activity the history holds about one sample a **second**, so an
//! 80-minute session is some 4,800 samples per source — too many to hold in a 64 KB background
//! process, and too many to walk in one wake without tripping the watchdog. The accumulator
//! keeps a handful of numbers instead, and can be saved and resumed across wakes.
(:background)
module HrWindow {

    //! How long one sample may stand for. Beyond that the reading is stale and the time is left
    //! uncovered rather than filled in. Without this limit a sample from hours before the
    //! session would "hold" right through it, and a window with no samples at all would get an
    //! average instead of an honest unknown.
    const MAX_HOLD_SEC = 300;

    //! The plain mean of the samples inside the window, ignoring how long each one held.
    function mean(samples as Array<Array<Number>>, start as Number, end as Number) as Float? {
        return feed(samples, start, end).mean();
    }

    //! The time-weighted mean: each sample holds until the next one (or MAX_HOLD_SEC, whichever
    //! comes first), clipped to the window. A sample from before the window that is still
    //! holding when it opens counts for the overlapping part. Time no sample stands for is left
    //! out of the average rather than guessed at.
    function timeWeighted(samples as Array<Array<Number>>, start as Number, end as Number) as Float? {
        if (end < start) {
            return null;
        }
        return feed(samples, start, end).timeWeighted();
    }

    function feed(samples as Array<Array<Number>>, start as Number, end as Number) as HrAccumulator {
        var sorted = sortByTime(samples);
        var acc = new HrAccumulator(start, end);
        for (var i = 0; i < sorted.size(); i++) {
            acc.add(sorted[i][0], sorted[i][1]);
        }
        acc.finish();
        return acc;
    }

    //! Oldest first. The history iterators default to newest first, so no order is assumed.
    function sortByTime(samples as Array<Array<Number>>) as Array<Array<Number>> {
        var sorted = [] as Array<Array<Number>>;
        for (var i = 0; i < samples.size(); i++) {
            sorted.add(samples[i]);
        }
        // Insertion sort: stable and allocation-free, and only the tests pass arrays here.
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

//! Both estimators over one window, one sample at a time, **oldest first**. Fixed memory
//! whatever the session's length, and its whole state fits in one Storage array (toArray /
//! fromArray), so a long session can be averaged over several wakes.
(:background)
class HrAccumulator {

    var start as Number;
    var end as Number;
    //! Plain mean: sum and count of the samples inside the window.
    var sum as Number = 0;
    var count as Number = 0;
    //! Time-weighted mean: bpm x seconds, and the seconds some sample stood for.
    var weighted as Float = 0.0;
    var seconds as Number = 0;
    //! The last sample seen, which holds until the next one arrives. -1 before the first.
    var lastAt as Number = -1;
    var lastBpm as Number = 0;

    public function initialize(start as Number, end as Number) {
        self.start = start;
        self.end = end;
    }

    public function add(at as Number, bpm as Number) as Void {
        if (lastAt >= 0) {
            hold(at);
        }
        if (at >= start && at <= end) {
            sum += bpm;
            count++;
        }
        lastAt = at;
        lastBpm = bpm;
    }

    //! The last sample holds to the window's end (within MAX_HOLD_SEC). Call once, after the
    //! last sample.
    public function finish() as Void {
        if (lastAt >= 0) {
            hold(-1);
            lastAt = -1;
        }
    }

    //! Credits the last sample with the part of [lastAt, next) that falls in the window, capped
    //! at MAX_HOLD_SEC. `next` is -1 when there is no next sample.
    private function hold(next as Number) as Void {
        var until = lastAt + HrWindow.MAX_HOLD_SEC;
        if (next >= 0 && next < until) {
            until = next;
        }
        var from = lastAt > start ? lastAt : start;
        var to = until < end + 1 ? until : end + 1;
        var held = to - from;
        if (held > 0) {
            weighted += lastBpm * held;
            seconds += held;
        }
    }

    public function mean() as Float? {
        return count > 0 ? sum.toFloat() / count : null;
    }

    public function timeWeighted() as Float? {
        return seconds > 0 ? weighted / seconds : null;
    }

    public function toArray() as Array<Number or Float> {
        return [start, end, sum, count, weighted, seconds, lastAt, lastBpm] as Array<Number or Float>;
    }

    public static function fromArray(state as Array<Number or Float>) as HrAccumulator {
        var acc = new HrAccumulator(state[0] as Number, state[1] as Number);
        acc.sum = state[2] as Number;
        acc.count = state[3] as Number;
        acc.weighted = (state[4] as Number or Float).toFloat();
        acc.seconds = state[5] as Number;
        acc.lastAt = state[6] as Number;
        acc.lastBpm = state[7] as Number;
        return acc;
    }
}
