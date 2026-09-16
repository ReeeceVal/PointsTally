import Toybox.ActivityMonitor;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.Time;

//! Reads the watch's two all-day heart-rate histories (ROADMAP #027 Q3). Neither guarantees a
//! sample interval or a range, and both stop at the last power cycle, so everything here is
//! measured rather than assumed. Invalid readings are dropped, never turned into zeros.
(:background)
module HrHistory {

    const SOURCE_SENSOR = "sh";   // SensorHistory.getHeartRateHistory
    const SOURCE_MONITOR = "am";  // ActivityMonitor.getHeartRateHistory

    //! A hard cap, so a long window can never blow the background memory or time budget. A
    //! 90-minute session at one sample every 2 minutes is about 45 samples, so this is roomy.
    const MAX_SAMPLES = 400;

    //! Valid [epoch, bpm] pairs from the given source, covering roughly the last secondsBack
    //! seconds. Oldest first is requested where the API allows it, but callers must not rely on
    //! the order (HrWindow sorts).
    function read(source as String, secondsBack as Number) as Array<Array<Number>> {
        var samples = [] as Array<Array<Number>>;
        if (secondsBack <= 0) {
            return samples;
        }
        var period = new Time.Duration(secondsBack);
        if (source.equals(SOURCE_SENSOR)) {
            if (!(SensorHistory has :getHeartRateHistory)) {
                return samples;
            }
            var iterator = SensorHistory.getHeartRateHistory(
                {:period => period, :order => SensorHistory.ORDER_OLDEST_FIRST});
            if (iterator == null) {
                return samples;
            }
            var sample = iterator.next();
            while (sample != null && samples.size() < MAX_SAMPLES) {
                var data = sample.data;
                var when = sample.when;
                if (data != null && when != null && data > 0) {
                    samples.add([when.value(), data.toNumber()] as Array<Number>);
                }
                sample = iterator.next();
            }
            return samples;
        }

        if (!(ActivityMonitor has :getHeartRateHistory)) {
            return samples;
        }
        var iterator = ActivityMonitor.getHeartRateHistory(period, false);
        if (iterator == null) {
            return samples;
        }
        var sample = iterator.next();
        while (sample != null && samples.size() < MAX_SAMPLES) {
            var bpm = sample.heartRate;
            var when = sample.when;
            // 255 (INVALID_HR_SAMPLE) means the watch had no reading, not a heart rate of 255.
            if (bpm != null && when != null && bpm > 0 && bpm != ActivityMonitor.INVALID_HR_SAMPLE) {
                samples.add([when.value(), bpm] as Array<Number>);
            }
            sample = iterator.next();
        }
        return samples;
    }

    //! "HRPROBE,<now>,<source>,<count>,<oldest>,<newest>,<median_interval_s>": how far back this
    //! source reaches and how often it samples. Logged every catch-up, so retention can be read
    //! off the log rather than guessed (Q3).
    function logProbe(source as String, secondsBack as Number) as Void {
        var samples = HrWindow.sortByTime(read(source, secondsBack));
        var count = samples.size();
        var oldest = count > 0 ? samples[0][0] : -1;
        var newest = count > 0 ? samples[count - 1][0] : -1;
        SpikeLog.line("HRPROBE," + Time.now().value() + "," + source + "," + count + ","
            + oldest + "," + newest + "," + medianInterval(samples));
    }

    //! The median gap between consecutive samples in seconds, or -1 with fewer than two samples.
    //! Median rather than mean, because one power cycle or gap would swamp a mean.
    function medianInterval(sorted as Array<Array<Number>>) as Number {
        if (sorted.size() < 2) {
            return -1;
        }
        var gaps = [] as Array<Number>;
        for (var i = 1; i < sorted.size(); i++) {
            gaps.add(sorted[i][0] - sorted[i - 1][0]);
        }
        gaps = sortNumbers(gaps);
        return gaps[gaps.size() / 2];
    }

    function sortNumbers(values as Array<Number>) as Array<Number> {
        for (var i = 1; i < values.size(); i++) {
            var value = values[i];
            var j = i - 1;
            while (j >= 0 && values[j] > value) {
                values[j + 1] = values[j];
                j--;
            }
            values[j + 1] = value;
        }
        return values;
    }
}
