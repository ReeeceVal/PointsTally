import Toybox.Lang;

//! One way to earn points: at least minHrPct of max HR for at least minMinutes.
class Tier {
    public var minHrPct as Number;
    public var minMinutes as Number;
    public var points as Number;

    public function initialize(minHrPct as Number, minMinutes as Number, points as Number) {
        self.minHrPct = minHrPct;
        self.minMinutes = minMinutes;
        self.points = points;
    }
}

//! A complete points ruleset. Instances live only in PointsConfig.
class Schema {
    public var id as String;
    public var tiers as Array<Tier>;
    public var maxHrFormula as Number;
    public var durationSource as Number;
    //! Average-speed sanity limits in m/s; null disables the check.
    public var minAvgSpeedMps as Float?;
    public var maxAvgSpeedMps as Float?;
    //! Gregorian.DAY_* value; the week starts at 00:00 on this day.
    public var weekStartDay as Number;
    //! When true only the highest-scoring session each day counts.
    public var bestSessionPerDay as Boolean;
    //! When true a session belongs to the day (and week) it ends in, so one that
    //! runs past midnight counts towards the next day.
    public var sessionDayByEnd as Boolean;

    public function initialize(
        id as String,
        tiers as Array<Tier>,
        maxHrFormula as Number,
        durationSource as Number,
        minAvgSpeedMps as Float?,
        maxAvgSpeedMps as Float?,
        weekStartDay as Number,
        bestSessionPerDay as Boolean,
        sessionDayByEnd as Boolean
    ) {
        self.id = id;
        self.tiers = tiers;
        self.maxHrFormula = maxHrFormula;
        self.durationSource = durationSource;
        self.minAvgSpeedMps = minAvgSpeedMps;
        self.maxAvgSpeedMps = maxAvgSpeedMps;
        self.weekStartDay = weekStartDay;
        self.bestSessionPerDay = bestSessionPerDay;
        self.sessionDayByEnd = sessionDayByEnd;
    }
}

//! What the data field captured for one recorded activity.
class SessionSummary {
    public var startEpoch as Number;
    public var timerSec as Number;
    public var elapsedSec as Number;
    public var avgHr as Number?;
    public var distanceM as Float?;

    public function initialize(startEpoch as Number, timerSec as Number, elapsedSec as Number, avgHr as Number?, distanceM as Float?) {
        self.startEpoch = startEpoch;
        self.timerSec = timerSec;
        self.elapsedSec = elapsedSec;
        self.avgHr = avgHr;
        self.distanceM = distanceM;
    }
}

class ClassifyResult {
    public var points as Number;
    public var hrPct as Float;
    //! Short code logged alongside the points so mismatches can be diagnosed.
    public var reason as String;

    public function initialize(points as Number, hrPct as Float, reason as String) {
        self.points = points;
        self.hrPct = hrPct;
        self.reason = reason;
    }
}

//! Pure scoring logic. No device, UI or Storage access here, so that (:test)
//! functions can cover it completely. All numbers come from the Schema.
module Classifier {

    function classify(session as SessionSummary, maxHr as Number, schema as Schema) as ClassifyResult {
        var durationSec = session.timerSec;
        if (schema.durationSource == PointsConfig.DURATION_ELAPSED) {
            durationSec = session.elapsedSec;
        }

        if (maxHr <= 0) {
            return new ClassifyResult(0, 0.0, "no_max_hr");
        }
        var avgHr = session.avgHr;
        if (avgHr == null || avgHr <= 0) {
            return new ClassifyResult(0, 0.0, "no_hr");
        }
        var hrPct = avgHr * 100.0 / maxHr;

        var distanceM = session.distanceM;
        if (distanceM != null && distanceM > 0 && durationSec > 0) {
            var speedMps = distanceM / durationSec;
            var minSpeed = schema.minAvgSpeedMps;
            if (minSpeed != null && speedMps < minSpeed) {
                return new ClassifyResult(0, hrPct, "too_slow");
            }
            var maxSpeed = schema.maxAvgSpeedMps;
            if (maxSpeed != null && speedMps > maxSpeed) {
                return new ClassifyResult(0, hrPct, "too_fast");
            }
        }

        // Best qualifying tier wins, so tiers can be listed in any order.
        var minutes = durationSec / 60;
        var best = 0;
        for (var i = 0; i < schema.tiers.size(); i++) {
            var tier = schema.tiers[i];
            if (hrPct >= tier.minHrPct && minutes >= tier.minMinutes && tier.points > best) {
                best = tier.points;
            }
        }
        return new ClassifyResult(best, hrPct, best > 0 ? "ok" : "below_tiers");
    }

    //! Weekly total. Deliberately uncapped: the programme's caps only limit how far
    //! the dynamic weekly goal can rise, not the points a user can earn.
    //! dayKeys[i] identifies the day of session i (equal for sessions on the same day).
    function sumSessions(dayKeys as Array<Number>, points as Array<Number>, bestSessionPerDay as Boolean) as Number {
        var sum = 0;
        if (!bestSessionPerDay) {
            for (var i = 0; i < points.size(); i++) {
                sum += points[i];
            }
            return sum;
        }
        var bestByDay = {} as Dictionary<Number, Number>;
        for (var i = 0; i < points.size(); i++) {
            var best = bestByDay[dayKeys[i]];
            if (best == null || points[i] > best) {
                bestByDay[dayKeys[i]] = points[i];
            }
        }
        var values = bestByDay.values();
        for (var i = 0; i < values.size(); i++) {
            sum += values[i];
        }
        return sum;
    }
}
