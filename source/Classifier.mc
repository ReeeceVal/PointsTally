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
    //! PointsConfig.HR_PCT_*: how the HR percentage is rounded before the tier comparison.
    public var hrPctRounding as Number;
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
        hrPctRounding as Number,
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
        self.hrPctRounding = hrPctRounding;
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
    //! The raw percentage of max HR, as logged.
    public var hrPct as Float;
    //! The percentage compared with tier thresholds (Schema.hrPctRounding applied). Anything
    //! that shows or compares against a threshold uses this, so it never disagrees with points.
    public var tierPct as Float;
    //! Short code logged alongside the points so mismatches can be diagnosed.
    public var reason as String;

    public function initialize(points as Number, hrPct as Float, tierPct as Float, reason as String) {
        self.points = points;
        self.hrPct = hrPct;
        self.tierPct = tierPct;
        self.reason = reason;
    }
}

//! What a session in progress is worth right now, and what would earn it more.
class LivePreview {
    //! The session's own tier, scored exactly as the committed session will be.
    public var result as ClassifyResult;
    //! What the session adds to the week (see Classifier.weeklyGain).
    public var gain as Number;
    //! The next tier reached by keeping the current average up; null when none pays more.
    public var nextTier as Tier? = null;
    public var secToNextTier as Number = 0;

    public function initialize(result as ClassifyResult, gain as Number) {
        self.result = result;
        self.gain = gain;
    }
}

//! Pure scoring logic. No device, UI or Storage access here, so that (:test)
//! functions can cover it completely. All numbers come from the Schema.
module Classifier {

    function durationSec(session as SessionSummary, schema as Schema) as Number {
        return schema.durationSource == PointsConfig.DURATION_ELAPSED ? session.elapsedSec : session.timerSec;
    }

    function classify(session as SessionSummary, maxHr as Number, schema as Schema) as ClassifyResult {
        var durationSec = durationSec(session, schema);

        if (maxHr <= 0) {
            return new ClassifyResult(0, 0.0, 0.0, "no_max_hr");
        }
        var avgHr = session.avgHr;
        if (avgHr == null || avgHr <= 0) {
            return new ClassifyResult(0, 0.0, 0.0, "no_hr");
        }
        var hrPct = avgHr * 100.0 / maxHr;
        var tierPct = tierPct(avgHr, maxHr, schema);

        var distanceM = session.distanceM;
        if (distanceM != null && distanceM > 0 && durationSec > 0) {
            var speedMps = distanceM / durationSec;
            var minSpeed = schema.minAvgSpeedMps;
            if (minSpeed != null && speedMps < minSpeed) {
                return new ClassifyResult(0, hrPct, tierPct, "too_slow");
            }
            var maxSpeed = schema.maxAvgSpeedMps;
            if (maxSpeed != null && speedMps > maxSpeed) {
                return new ClassifyResult(0, hrPct, tierPct, "too_fast");
            }
        }

        // Best qualifying tier wins, so tiers can be listed in any order.
        var minutes = durationSec / 60;
        var best = 0;
        for (var i = 0; i < schema.tiers.size(); i++) {
            var tier = schema.tiers[i];
            if (tierPct >= tier.minHrPct && minutes >= tier.minMinutes && tier.points > best) {
                best = tier.points;
            }
        }
        return new ClassifyResult(best, hrPct, tierPct, best > 0 ? "ok" : "below_tiers");
    }

    //! The percentage of max HR that tiers are compared against. HR_PCT_CEIL uses integer
    //! ceiling division, so a whole percentage is exact and never bumped to the next one.
    function tierPct(avgHr as Number, maxHr as Number, schema as Schema) as Float {
        if (schema.hrPctRounding == PointsConfig.HR_PCT_CEIL) {
            return ((avgHr * 100 + maxHr - 1) / maxHr).toFloat();
        }
        return avgHr * 100.0 / maxHr;
    }

    //! Scores a session still in progress. todayBest is the most points already logged
    //! for the day the session counts towards.
    function preview(session as SessionSummary, maxHr as Number, todayBest as Number, schema as Schema) as LivePreview {
        var result = classify(session, maxHr, schema);
        var preview = new LivePreview(result, weeklyGain(result.points, todayBest, schema.bestSessionPerDay));
        var avgHr = session.avgHr;
        if (maxHr <= 0 || avgHr == null || avgHr <= 0) {
            return preview;
        }

        // A session failing the speed checks won't score by carrying on.
        if (result.reason.equals("ok") || result.reason.equals("below_tiers")) {
            var durationSec = durationSec(session, schema);
            var tier = nextTimeTier(result.tierPct, durationSec, result.points, schema);
            if (tier != null) {
                preview.nextTier = tier;
                preview.secToNextTier = tier.minMinutes * 60 - durationSec;
            }
        }
        return preview;
    }

    //! What a session adds to the week. With best-session-per-day only the part above
    //! the day's best logged session counts.
    function weeklyGain(sessionPoints as Number, todayBest as Number, bestSessionPerDay as Boolean) as Number {
        if (!bestSessionPerDay) {
            return sessionPoints;
        }
        return sessionPoints > todayBest ? sessionPoints - todayBest : 0;
    }

    //! Every distinct tier heart-rate threshold, lowest first (60, 70, 80 in 2026).
    function hrThresholds(schema as Schema) as Array<Number> {
        var thresholds = [] as Array<Number>;
        var pct = nextHrPct(0.0, schema);
        while (pct > 0) {
            thresholds.add(pct);
            pct = nextHrPct(pct.toFloat(), schema);
        }
        return thresholds;
    }

    //! The lowest tier heart-rate threshold above hrPct, or 0 if there isn't one.
    function nextHrPct(hrPct as Float, schema as Schema) as Number {
        var next = 0;
        for (var i = 0; i < schema.tiers.size(); i++) {
            var pct = schema.tiers[i].minHrPct;
            if (pct > hrPct && (next == 0 || pct < next)) {
                next = pct;
            }
        }
        return next;
    }

    //! The soonest tier worth more than currentPoints that the session reaches at its
    //! current heart rate, or null. Ties go to the higher-scoring tier.
    function nextTimeTier(hrPct as Float, durationSec as Number, currentPoints as Number, schema as Schema) as Tier? {
        var next = null as Tier?;
        for (var i = 0; i < schema.tiers.size(); i++) {
            var tier = schema.tiers[i];
            if (hrPct < tier.minHrPct || tier.minMinutes * 60 <= durationSec || tier.points <= currentPoints) {
                continue;
            }
            if (next == null || tier.minMinutes < next.minMinutes
                    || (tier.minMinutes == next.minMinutes && tier.points > next.points)) {
                next = tier;
            }
        }
        return next;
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
