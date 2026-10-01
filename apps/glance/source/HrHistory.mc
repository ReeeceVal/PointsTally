import Toybox.ActivityMonitor;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.Time;

//! Reads the watch's two all-day heart-rate histories (ROADMAP #027 Q3). Neither guarantees a
//! sample interval or a range, and both stop at the last power cycle, so everything here is
//! measured rather than assumed. Invalid readings are dropped, never turned into zeros.
//!
//! Measured on the VA5, 20 Sep 2026 (and the reason this file was rewritten): the first probe
//! asked for 8 hours **oldest first** and stopped at a 400-sample cap, so it always kept the
//! *oldest* 400 of the window and reported a span of exactly 6.65 h with a "newest" sample
//! about 81 minutes old. That was the cap, not the watch: retention and freshness were
//! unmeasurable. The probe now reads **newest first**, streams rather than collecting, and says
//! when it hit its own cap, so every number it prints is the watch's and not ours (Q12).
(:background)
module HrHistory {

    const SOURCE_SENSOR = "sh";   // SensorHistory.getHeartRateHistory
    const SOURCE_MONITOR = "am";  // ActivityMonitor.getHeartRateHistory

    //! The most samples one wake walks, for a window chunk or a probe. Measured on the VA5,
    //! 27 Sep 2026: the watchdog ("Code Executed Too Long") killed a probe after about 700
    //! samples of one source plus part of the next, and the history keeps one sample a minute
    //! even during an activity. So a whole session is normally one chunk (500 samples is over
    //! 8 hours), and the probe stops well short of the limit.
    const CHUNK_SAMPLES = 500;
    const PROBE_MAX_SAMPLES = 600;

    enum {
        STREAM_DONE,  // reached the window's end, or the end of the history
        STREAM_MORE   // stopped at the sample limit; resume from the accumulator's lastAt
    }

    //! Samples walked by the last stream() call, for the CHUNK line.
    var streamed as Number = 0;

    //! Feeds the valid samples of [from, acc.end] into `acc`, oldest first, stopping after
    //! `limit` samples. Samples at or before acc.lastAt were fed by an earlier chunk and are
    //! skipped, so a resumed read picks up exactly where the last one stopped.
    function stream(source as String, from as Number, acc as HrAccumulator, limit as Number) as Number {
        streamed = 0;
        var to = acc.end;
        var secondsBack = Time.now().value() - from + 1;
        if (to < from || secondsBack <= 0) {
            return STREAM_DONE;
        }
        if (source.equals(SOURCE_SENSOR)) {
            var iterator = sensorIterator(secondsBack, false);
            if (iterator == null) {
                return STREAM_DONE;
            }
            var sample = iterator.next();
            while (sample != null) {
                var when = sample.when;
                var data = sample.data;
                if (when != null && data != null && data > 0) {
                    var at = when.value();
                    if (at > to) {
                        return STREAM_DONE;
                    }
                    if (at >= from && at > acc.lastAt) {
                        acc.add(at, data.toNumber());
                        streamed++;
                        if (streamed >= limit) {
                            return STREAM_MORE;
                        }
                    }
                }
                sample = iterator.next();
            }
            return STREAM_DONE;
        }

        var monitorIter = monitorIterator(secondsBack, false);
        if (monitorIter == null) {
            return STREAM_DONE;
        }
        var monitorSample = monitorIter.next();
        while (monitorSample != null) {
            var when = monitorSample.when;
            var bpm = monitorSample.heartRate;
            // 255 (INVALID_HR_SAMPLE) means the watch had no reading, not a heart rate of 255.
            if (when != null && bpm != null && bpm > 0 && bpm != ActivityMonitor.INVALID_HR_SAMPLE) {
                var at = when.value();
                if (at > to) {
                    return STREAM_DONE;
                }
                if (at >= from && at > acc.lastAt) {
                    acc.add(at, bpm);
                    streamed++;
                    if (streamed >= limit) {
                        return STREAM_MORE;
                    }
                }
            }
            monitorSample = monitorIter.next();
        }
        return STREAM_DONE;
    }

    //! "HRPROBE,<now>,<source>,<count>,<oldest>,<newest>,<median_interval_s>,<requested_s>,
    //! <capped 0|1>" and "HRGAPS,<now>,<source>,<counts per bucket>": how far back this source
    //! reaches, how fresh its newest sample is, and the shape of its sampling interval. Read
    //! newest first and streamed, so the numbers are the watch's limits and not this module's.
    //! The gap buckets answer the question the median hides: whether the interval tightens
    //! during an activity (Q3, and the ceiling on Q4's accuracy).
    function logProbe(source as String, secondsBack as Number) as Void {
        var gaps = new HrGaps();
        if (source.equals(SOURCE_SENSOR)) {
            var iterator = sensorIterator(secondsBack, true);
            if (iterator != null) {
                var sample = iterator.next();
                while (sample != null && !gaps.capped) {
                    var when = sample.when;
                    var data = sample.data;
                    if (when != null && data != null && data > 0) {
                        gaps.add(when.value());
                    }
                    sample = iterator.next();
                }
            }
        } else {
            var monitorIter = monitorIterator(secondsBack, true);
            if (monitorIter != null) {
                var monitorSample = monitorIter.next();
                while (monitorSample != null && !gaps.capped) {
                    var when = monitorSample.when;
                    var bpm = monitorSample.heartRate;
                    if (when != null && bpm != null && bpm > 0
                            && bpm != ActivityMonitor.INVALID_HR_SAMPLE) {
                        gaps.add(when.value());
                    }
                    monitorSample = monitorIter.next();
                }
            }
        }

        var now = Time.now().value();
        SpikeLog.line("HRPROBE," + now + "," + source + "," + gaps.count + "," + gaps.oldest + ","
            + gaps.newest + "," + gaps.median() + "," + secondsBack + ","
            + (gaps.capped ? 1 : 0));
        SpikeLog.line("HRGAPS," + now + "," + source + "," + gaps.bucketText());
    }

    function sensorIterator(secondsBack as Number, newestFirst as Boolean) as SensorHistory.SensorHistoryIterator? {
        if (!(SensorHistory has :getHeartRateHistory) || secondsBack <= 0) {
            return null;
        }
        var order = newestFirst ? SensorHistory.ORDER_NEWEST_FIRST : SensorHistory.ORDER_OLDEST_FIRST;
        return SensorHistory.getHeartRateHistory(
            {:period => new Time.Duration(secondsBack), :order => order});
    }

    function monitorIterator(secondsBack as Number, newestFirst as Boolean) as ActivityMonitor.HeartRateIterator? {
        if (!(ActivityMonitor has :getHeartRateHistory) || secondsBack <= 0) {
            return null;
        }
        return ActivityMonitor.getHeartRateHistory(new Time.Duration(secondsBack), newestFirst);
    }
}

//! Streaming statistics for one probe: how many samples, the span they cover, and a histogram of
//! the gaps between them. Fixed memory whatever the history holds, because a background process
//! has 64 KB and an array of every gap in a day would not fit at a one-second interval.
(:background)
class HrGaps {

    //! Upper bounds, in seconds, of every bucket but the last (which is "more than 300").
    static const EDGES = [1, 2, 5, 10, 15, 30, 60, 120, 300] as Array<Number>;

    var count as Number = 0;
    var oldest as Number = -1;
    var newest as Number = -1;
    var capped as Boolean = false;
    var buckets as Array<Number> = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0] as Array<Number>;

    private var _previous as Number = -1;

    public function initialize() {
    }

    //! One sample's time. The order the iterator gives is not assumed: the gap is the absolute
    //! difference from the previous sample, and oldest/newest are tracked as a min and a max.
    public function add(epoch as Number) as Void {
        count++;
        if (oldest < 0 || epoch < oldest) {
            oldest = epoch;
        }
        if (epoch > newest) {
            newest = epoch;
        }
        if (_previous >= 0) {
            var gap = epoch - _previous;
            if (gap < 0) {
                gap = -gap;
            }
            buckets[bucketFor(gap)]++;
        }
        _previous = epoch;
        if (count >= HrHistory.PROBE_MAX_SAMPLES) {
            capped = true;
        }
    }

    public function bucketFor(gap as Number) as Number {
        for (var i = 0; i < EDGES.size(); i++) {
            if (gap <= EDGES[i]) {
                return i;
            }
        }
        return EDGES.size();
    }

    //! The upper bound of the bucket holding the middle gap, or -1 with fewer than two samples.
    //! A bound rather than an exact median, because the buckets are what is kept; at a steady
    //! cadence the two are the same number anyway.
    public function median() as Number {
        var total = 0;
        for (var i = 0; i < buckets.size(); i++) {
            total += buckets[i];
        }
        if (total < 1) {
            return -1;
        }
        var seen = 0;
        for (var i = 0; i < buckets.size(); i++) {
            seen += buckets[i];
            if (seen * 2 > total) {
                return i < EDGES.size() ? EDGES[i] : -1;
            }
        }
        return -1;
    }

    public function bucketText() as String {
        var text = "";
        for (var i = 0; i < buckets.size(); i++) {
            text += (i > 0 ? "," : "") + buckets[i];
        }
        return text;
    }
}
