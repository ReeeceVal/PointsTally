import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.Time;

//! Where a rebuild's heart-rate samples come from. Tests substitute their own source, which is
//! how a wake killed halfway through a session is simulated.
(:background)
class HrSource {

    //! Samples fed by the last stream() call, for the CHUNK line.
    var streamed as Number = 0;

    public function initialize() {
    }

    //! Feeds the valid samples of [from, acc.end] into `acc`, oldest first, stopping after
    //! `limit` samples. Samples at or before acc.lastAt were fed by an earlier chunk and are
    //! skipped, so a resumed read picks up exactly where the last one stopped. Returns
    //! HrHistory.STREAM_DONE or STREAM_MORE.
    public function stream(from as Number, acc as HrAccumulator, limit as Number) as Number {
        streamed = 0;
        return HrHistory.STREAM_DONE;
    }
}

//! The watch's all-day heart-rate history (SensorHistory). Measured on the VA5 (#027): one sample
//! every 60 s, during activities too. ActivityMonitor's history gave identical samples in every
//! probe, so it isn't read: one source is half the work. Invalid readings are dropped, never
//! turned into zeros.
(:background)
class SensorSource extends HrSource {

    public function initialize() {
        HrSource.initialize();
    }

    public function stream(from as Number, acc as HrAccumulator, limit as Number) as Number {
        streamed = 0;
        var to = acc.end;
        var secondsBack = Clock.now().value() - from + 1;
        if (to < from || secondsBack <= 0 || !(SensorHistory has :getHeartRateHistory)) {
            return HrHistory.STREAM_DONE;
        }
        var iterator = SensorHistory.getHeartRateHistory(
            {:period => new Time.Duration(secondsBack), :order => SensorHistory.ORDER_OLDEST_FIRST});
        if (iterator == null) {
            return HrHistory.STREAM_DONE;
        }
        var sample = iterator.next();
        while (sample != null) {
            var when = sample.when;
            var data = sample.data;
            if (when != null && data != null && data > 0) {
                var at = when.value();
                if (at > to) {
                    return HrHistory.STREAM_DONE;
                }
                if (at >= from && at > acc.lastAt) {
                    acc.add(at, data.toNumber());
                    streamed++;
                    if (streamed >= limit) {
                        return HrHistory.STREAM_MORE;
                    }
                }
            }
            sample = iterator.next();
        }
        return HrHistory.STREAM_DONE;
    }
}

(:background)
module HrHistory {

    //! The most samples one wake walks. Measured on the VA5, 27 Sep 2026: the watchdog ("Code
    //! Executed Too Long") killed a probe after about 700 samples. At one sample a minute, 500
    //! is over 8 hours, so a whole session is normally one chunk. The spike's hourly probe,
    //! which walked thousands and crashed five times, is gone.
    const CHUNK_SAMPLES = 500;

    enum {
        STREAM_DONE,  // reached the window's end, or the end of the history
        STREAM_MORE   // stopped at the sample limit; resume from the accumulator's lastAt
    }
}
