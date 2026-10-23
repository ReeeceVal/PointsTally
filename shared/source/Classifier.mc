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

//! A speed workout: an average of at least minMetresPerHour for at least minMinutes, in one
//! sport (an Activity.SPORT_* value). Speeds are whole metres per hour (km/h x 1000), so a
//! boundary such as exactly 5.5 km/h compares without float rounding.
class SpeedTier {
    public var sport as Number;
    public var minMetresPerHour as Number;
    public var minMinutes as Number;
    public var points as Number;

    public function initialize(sport as Number, minMetresPerHour as Number, minMinutes as Number, points as Number) {
        self.sport = sport;
        self.minMetresPerHour = minMetresPerHour;
        self.minMinutes = minMinutes;
        self.points = points;
    }
}

//! A day's step points: at least minSteps in the local calendar day (D-027).
class StepTier {
    public var minSteps as Number;
    public var points as Number;

    public function initialize(minSteps as Number, points as Number) {
        self.minSteps = minSteps;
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
    //! Scored alongside the heart-rate tiers; a session earns the better of the two (D-023).
    public var speedTiers as Array<SpeedTier>;
    //! The clock average speed is measured over. The minutes test uses durationSource.
    public var speedDurationSource as Number;
    //! A day earns the better of its step points and its best session, never both (D-027).
    //! Set after construction, so schemas without step tiers need no change.
    public var stepTiers as Array<StepTier> = [] as Array<StepTier>;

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
        sessionDayByEnd as Boolean,
        speedTiers as Array<SpeedTier>,
        speedDurationSource as Number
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
        self.speedTiers = speedTiers;
        self.speedDurationSource = speedDurationSource;
    }
}

//! What the data field captured for one recorded activity.
class SessionSummary {
    public var startEpoch as Number;
    public var timerSec as Number;
    public var elapsedSec as Number;
    public var avgHr as Number?;
    public var distanceM as Float?;
    //! The activity profile's Activity.SPORT_* value; null when unknown, which never qualifies.
    public var sport as Number?;

    public function initialize(startEpoch as Number, timerSec as Number, elapsedSec as Number, avgHr as Number?,
                               distanceM as Float?, sport as Number?) {
        self.startEpoch = startEpoch;
        self.timerSec = timerSec;
        self.elapsedSec = elapsedSec;
        self.avgHr = avgHr;
        self.distanceM = distanceM;
        self.sport = sport;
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
    //! The points of the next heart-rate or speed tier reached by keeping the current
    //! average up; 0 when none pays more.
    public var nextPoints as Number = 0;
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

    //! The seconds average speed is measured over.
    function speedSec(session as SessionSummary, schema as Schema) as Number {
        return schema.speedDurationSource == PointsConfig.DURATION_ELAPSED ? session.elapsedSec : session.timerSec;
    }

    //! The better of the heart-rate and speed scores. A tie keeps the heart-rate result, and
    //! when neither scores, the heart-rate reason is kept as the more useful diagnosis.
    function classify(session as SessionSummary, maxHr as Number, schema as Schema) as ClassifyResult {
        var result = classifyHr(session, maxHr, schema);
        var speedPoints = speedPoints(session, schema);
        if (speedPoints > result.points) {
            return new ClassifyResult(speedPoints, result.hrPct, result.tierPct, "ok_speed");
        }
        return result;
    }

    function classifyHr(session as SessionSummary, maxHr as Number, schema as Schema) as ClassifyResult {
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

    //! The best speed tier the session qualifies for, or 0. Needs no heart rate.
    function speedPoints(session as SessionSummary, schema as Schema) as Number {
        var minutes = durationSec(session, schema) / 60;
        var best = 0;
        for (var i = 0; i < schema.speedTiers.size(); i++) {
            var tier = schema.speedTiers[i];
            if (minutes >= tier.minMinutes && tier.points > best && meetsSpeed(session, tier, schema)) {
                best = tier.points;
            }
        }
        return best;
    }

    //! True when the session is in the tier's sport and averages at least the tier's speed.
    function meetsSpeed(session as SessionSummary, tier as SpeedTier, schema as Schema) as Boolean {
        var sport = session.sport;
        var distanceM = session.distanceM;
        var sec = speedSec(session, schema);
        if (sport == null || sport != tier.sport || distanceM == null || distanceM <= 0 || sec <= 0) {
            return false;
        }
        // distance / sec >= minMetresPerHour / 3600, without dividing.
        return distanceM.toDouble() * 3600 >= tier.minMetresPerHour.toLong() * sec;
    }

    //! Average speed in whole metres per hour, or -1 when unknown. Logged, never scored.
    function avgSpeedMph(session as SessionSummary, schema as Schema) as Number {
        var distanceM = session.distanceM;
        var sec = speedSec(session, schema);
        if (distanceM == null || distanceM <= 0 || sec <= 0) {
            return -1;
        }
        return (distanceM.toDouble() * 3600 / sec).toNumber();
    }

    //! Scores a session still in progress. todayBest is the most points already logged
    //! for the day the session counts towards.
    function preview(session as SessionSummary, maxHr as Number, todayBest as Number, schema as Schema) as LivePreview {
        var result = classify(session, maxHr, schema);
        var preview = new LivePreview(result, weeklyGain(result.points, todayBest, schema.bestSessionPerDay));
        var durationSec = durationSec(session, schema);

        // A session failing the heart-rate checks won't reach an HR tier by carrying on.
        var avgHr = session.avgHr;
        if (maxHr > 0 && avgHr != null && avgHr > 0) {
            var hr = classifyHr(session, maxHr, schema);
            if (hr.reason.equals("ok") || hr.reason.equals("below_tiers")) {
                var tier = nextTimeTier(hr.tierPct, durationSec, result.points, schema);
                if (tier != null) {
                    preview.nextPoints = tier.points;
                    preview.secToNextTier = tier.minMinutes * 60 - durationSec;
                }
            }
        }

        // The sooner of the two wins; on a tie, the one paying more.
        var speedTier = nextSpeedTier(session, durationSec, result.points, schema);
        if (speedTier != null) {
            var sec = speedTier.minMinutes * 60 - durationSec;
            if (preview.nextPoints == 0 || sec < preview.secToNextTier
                    || (sec == preview.secToNextTier && speedTier.points > preview.nextPoints)) {
                preview.nextPoints = speedTier.points;
                preview.secToNextTier = sec;
            }
        }
        return preview;
    }

    //! The highest step tier a day's total reaches, or 0.
    function stepPoints(steps as Number, schema as Schema) as Number {
        var best = 0;
        for (var i = 0; i < schema.stepTiers.size(); i++) {
            var tier = schema.stepTiers[i];
            if (steps >= tier.minSteps && tier.points > best) {
                best = tier.points;
            }
        }
        return best;
    }

    //! What a day counts for: the better of its step points and its best session (D-027).
    function dayPoints(stepPoints as Number, bestSession as Number) as Number {
        return stepPoints > bestSession ? stepPoints : bestSession;
    }

    //! The ± bpm band around a rebuilt average HR, for a session of this many minutes (D-036).
    function rebuiltBand(minutes as Number) as Number {
        var from = PointsConfig.REBUILT_BAND_FROM_MINUTES;
        var bands = PointsConfig.REBUILT_BAND_BPM;
        for (var i = 0; i < from.size(); i++) {
            if (minutes >= from[i]) {
                return bands[i];
            }
        }
        return bands[bands.size() - 1];
    }

    //! [low, high]: the fewest and the most points the session earns at any whole-bpm average
    //! within ±band of its own (D-033). Found by asking classify at the band's ends (see
    //! hrRangeIn), so nothing here assumes how the tiers are laid out. With no average HR or no max HR, low is what the
    //! session earns without heart rate (speed only), and high the most its duration allows at
    //! any heart rate, so even an unknown session has a finite, honest range.
    function hrRange(session as SessionSummary, maxHr as Number, band as Number, schema as Schema) as Array<Number> {
        var avgHr = session.avgHr;
        var low = 0;
        var high = 0;
        if (avgHr == null || avgHr <= 0 || maxHr <= 0) {
            session.avgHr = null;
            low = classify(session, maxHr, schema).points;
            session.avgHr = 1;
            high = classify(session, 1, schema).points;  // 100% of max HR
        } else {
            return hrRangeIn(session, maxHr, avgHr - band, avgHr + band, schema);
        }
        session.avgHr = avgHr;
        return [low, high] as Array<Number>;
    }

    //! [low, high]: the fewest and the most points at any whole-bpm average from fromBpm to
    //! toBpm. A user's answer narrows a session to such a window (ROADMAP #029), and an unknown
    //! session's window runs up to max HR, so classify is asked only at the two ends: a higher
    //! average never earns fewer points (every tier is a minimum, and speed doesn't depend on
    //! heart rate), which range_higherHeartRateNeverScoresLess holds the table to. The session
    //! is left as it was found.
    function hrRangeIn(session as SessionSummary, maxHr as Number, fromBpm as Number, toBpm as Number,
                       schema as Schema) as Array<Number> {
        var avgHr = session.avgHr;
        session.avgHr = fromBpm;
        var low = classify(session, maxHr, schema).points;
        session.avgHr = toBpm;
        var high = classify(session, maxHr, schema).points;
        session.avgHr = avgHr;
        return [low, high] as Array<Number>;
    }

    //! A day's [low, high] (D-027, D-034): the single best of its step points, its sessions and
    //! its manual entries, never their sum, taken separately for each end of the sessions'
    //! ranges. A tentative session that can't beat the day's low end leaves the day firm.
    function dayRange(stepPoints as Number, sessionLows as Array<Number>, sessionHighs as Array<Number>,
                      manualPoints as Array<Number>) as Array<Number> {
        var low = stepPoints;
        for (var i = 0; i < manualPoints.size(); i++) {
            if (manualPoints[i] > low) {
                low = manualPoints[i];
            }
        }
        for (var i = 0; i < sessionLows.size(); i++) {
            if (sessionLows[i] > low) {
                low = sessionLows[i];
            }
        }
        var high = low;
        for (var i = 0; i < sessionHighs.size(); i++) {
            if (sessionHighs[i] > high) {
                high = sessionHighs[i];
            }
        }
        return [low, high] as Array<Number>;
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

    //! The soonest speed tier worth more than currentPoints that the session reaches by keeping
    //! its sport and current average speed, or null. Ties go to the higher-scoring tier.
    function nextSpeedTier(session as SessionSummary, durationSec as Number, currentPoints as Number,
                           schema as Schema) as SpeedTier? {
        var next = null as SpeedTier?;
        for (var i = 0; i < schema.speedTiers.size(); i++) {
            var tier = schema.speedTiers[i];
            if (tier.minMinutes * 60 <= durationSec || tier.points <= currentPoints || !meetsSpeed(session, tier, schema)) {
                continue;
            }
            if (next == null || tier.minMinutes < next.minMinutes
                    || (tier.minMinutes == next.minMinutes && tier.points > next.points)) {
                next = tier;
            }
        }
        return next;
    }

    //! The sport's lowest speed tier, the line a speed workout has to reach, or null when the
    //! sport has none (or is unknown). The field shows the average speed against it (#033).
    function speedTierFor(sport as Number?, schema as Schema) as SpeedTier? {
        if (sport == null) {
            return null;
        }
        var lowest = null as SpeedTier?;
        for (var i = 0; i < schema.speedTiers.size(); i++) {
            var tier = schema.speedTiers[i];
            if (tier.sport == sport && (lowest == null || tier.minMetresPerHour < lowest.minMetresPerHour)) {
                lowest = tier;
            }
        }
        return lowest;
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
