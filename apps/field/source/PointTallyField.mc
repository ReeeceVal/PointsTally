import Toybox.Activity;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! Caches the live activity stats every second, shows what the workout in progress is worth
//! (FieldDisplay draws it), and logs the session when the activity ends. The week belongs to
//! the glance app, which the field can't see (D-026, D-032), so the field shows no week figure.
//!
//! onTimerReset is the commit point: it fires once when the activity is saved *or
//! discarded*, and the two can't be told apart, so discards are logged too. onTimerStop
//! also fires on pauses the user may resume, so it commits only as a fallback — reset has
//! been seen not to fire, and the checker keeps the last line per start epoch (D-022).
//! TODO: multisport legs (onNextMultisportLeg) are currently scored as one session.
class PointTallyField extends WatchUi.DataField {

    //! Before #033 the field kept its sessions here, for the week total.
    const OLD_STORAGE_KEY = "sessions";

    private var _timerMs as Number = 0;
    private var _elapsedMs as Number = 0;
    private var _avgHr as Number? = null;
    private var _distanceM as Float? = null;
    private var _startEpoch as Number? = null;
    //! The activity's Activity.SPORT_* and SUB_SPORT_*, read once per activity: speed
    //! workouts only count for some sports (D-023).
    private var _sport as Number? = null;
    private var _subSport as Number? = null;

    private var _schema as Schema;
    private var _hrThresholds as Array<Number>;
    //! Read once per activity: it comes from Properties and UserProfile.
    private var _maxHr as Number? = null;
    private var _preview as LivePreview? = null;
    //! Average speed in metres per hour (-1 unknown), only on a sport with a speed tier.
    private var _speedMph as Number = -1;
    private var _speedTier as SpeedTier? = null;
    //! True once the speed workout pays: on pace for long enough.
    private var _speedEarned as Boolean = false;

    public function initialize() {
        DataField.initialize();
        _schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        _hrThresholds = Classifier.hrThresholds(_schema);
        // Frees an upgraded install's old week log. Deleting a missing key does nothing, and
        // reading it first would load the whole old array.
        Storage.deleteValue(OLD_STORAGE_KEY);
    }

    public function compute(info as Activity.Info) as Void {
        // Only cache while the timer runs. After the final stop, elapsed time keeps
        // counting on the save screen (the FIT duration doesn't), and saving zeroes
        // the timer, possibly before onTimerReset is called. The stop/pause snapshots
        // below capture the exact values; a resume picks paused time back up.
        var timerState = info.timerState;
        if (timerState == null || timerState == Activity.TIMER_STATE_ON) {
            cacheInfo(info);
        }

        // Scored exactly as commitSession will score it. The field can't see the day's other
        // sessions, so there is no day's best to beat: the preview's gain is the session's points.
        if (_timerMs > 0) {
            var session = currentSession();
            _preview = Classifier.preview(session, maxHr(), 0, _schema);
            if (_speedTier != null) {
                _speedMph = Classifier.avgSpeedMph(session, _schema);
                _speedEarned = Classifier.speedPoints(session, _schema) > 0;
            }
        } else {
            _preview = null;
        }
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        var data = new DisplayData();
        var preview = _preview;
        data.preview = preview;
        data.avgHr = _avgHr;
        data.maxHr = preview != null ? maxHr() : 0;
        data.hrThresholds = _hrThresholds;
        var speedTier = _speedTier;
        if (preview != null && speedTier != null) {
            data.speedLine = speedTier.minMetresPerHour;
            data.speed = _speedMph;
            data.speedEarned = _speedEarned;
        }
        FieldDisplay.draw(dc, data, getObscurityFlags(), getBackgroundColor());
    }

    //! Never lets a zero or null reading overwrite a good value.
    private function cacheInfo(info as Activity.Info) as Void {
        var timerMs = info.timerTime;
        if (timerMs != null && timerMs > 0) {
            _timerMs = timerMs;
        }
        var elapsedMs = info.elapsedTime;
        if (elapsedMs != null && elapsedMs > 0) {
            _elapsedMs = elapsedMs;
        }
        var avgHr = info.averageHeartRate;
        if (avgHr != null && avgHr > 0) {
            _avgHr = avgHr;
        }
        var distanceM = info.elapsedDistance;
        if (distanceM != null && distanceM > 0) {
            _distanceM = distanceM;
        }
        var startTime = info.startTime;
        if (startTime != null) {
            _startEpoch = startTime.value();
        }
        if (_sport == null) {
            readProfile();
        }
    }

    //! The sport can't change during an activity, so this runs once per activity.
    private function readProfile() as Void {
        if (Activity has :getProfileInfo) {
            var profile = Activity.getProfileInfo();
            _sport = profile.sport;
            _subSport = profile.subSport;
            _speedTier = speedTierFor(_sport, _schema);
        }
    }

    //! Exact values at the stop, rather than up to 1 s stale from compute().
    private function snapshot() as Void {
        var info = Activity.getActivityInfo();
        if (info != null) {
            cacheInfo(info);
        }
    }

    public function onTimerStart() as Void {
        logEvent("start");
    }

    public function onTimerResume() as Void {
        logEvent("resume");
    }

    //! Commits defensively: reset is the real commit point, but it has been seen not to
    //! fire, and a lost session is invisible to the user (ROADMAP #009). The checker keeps
    //! the reset's line over this one. A stop with no start epoch would be logged under a
    //! synthesised start that reset couldn't match, so it is skipped.
    public function onTimerStop() as Void {
        snapshot();
        logEvent("stop");
        if (_timerMs > 0 && _startEpoch != null) {
            commitSession(SessionLog.COMMIT_STOP);
        }
    }

    public function onTimerPause() as Void {
        snapshot();
        logEvent("pause");
    }

    //! Timer events go to the same log as sessions, so a missing session can be traced.
    private function logEvent(name as String) as Void {
        System.println("EVENT," + name + "," + Time.now().value() + "," + _timerMs + "," + _elapsedMs);
    }

    public function onTimerReset() as Void {
        logEvent("reset");
        if (_timerMs > 0) {
            commitSession(SessionLog.COMMIT_RESET);
        }
        _timerMs = 0;
        _elapsedMs = 0;
        _avgHr = null;
        _distanceM = null;
        _startEpoch = null;
        _sport = null;
        _subSport = null;
        _maxHr = null;
        _preview = null;
        _speedTier = null;
        _speedMph = -1;
        _speedEarned = false;
    }

    //! The birth date or max HR override may have changed, so the max HR is read again.
    public function onSettingsChanged() as Void {
        _maxHr = null;
    }

    private function currentSession() as SessionSummary {
        var startEpoch = _startEpoch;
        if (startEpoch == null) {
            startEpoch = Time.now().value() - _elapsedMs / 1000;
        }
        return new SessionSummary(startEpoch, _timerMs / 1000, _elapsedMs / 1000, _avgHr, _distanceM, _sport);
    }

    private function commitSession(stage as String) as Void {
        var maxHr = maxHr();
        var session = currentSession();
        SessionLog.commit(session, _subSport, maxHr, Classifier.classify(session, maxHr, _schema), _schema, stage);
    }

    private function maxHr() as Number {
        var maxHr = _maxHr;
        if (maxHr == null) {
            maxHr = MaxHr.current(_schema);
            _maxHr = maxHr;
        }
        return maxHr;
    }
}

//! The sport's lowest speed tier, the line a speed workout has to reach, or null when the sport
//! has none (or is unknown). Field-only, so it stays out of the glance app's background code.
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
