import Toybox.Activity;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! Caches the live activity stats every second and commits a session when the
//! activity ends. Shows the weekly total against the goal and, during an activity,
//! a live preview of what the session is worth (FieldDisplay draws it).
//!
//! onTimerReset is the commit point: it fires once when the activity is saved *or
//! discarded*, and the two can't be told apart, so discards are logged too. onTimerStop
//! also fires on pauses the user may resume, so it commits only as a fallback — reset has
//! been seen not to fire, and its commit replaces the stop's entry (same start epoch).
//! TODO: confirm this in the simulator with FIT playback.
//! TODO: multisport legs (onNextMultisportLeg) are currently scored as one session.
class PointTallyField extends WatchUi.DataField {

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

    private var _weekTotal as Number = 0;
    private var _weeklyGoal as Number = 0;
    //! The most points already logged today; the live session only adds what beats it.
    private var _todayBest as Number = 0;
    //! Local midnight ending the day _weekTotal and _todayBest were read for.
    private var _dayEndEpoch as Number = 0;
    private var _preview as LivePreview? = null;

    public function initialize() {
        DataField.initialize();
        _schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        _hrThresholds = Classifier.hrThresholds(_schema);
        refreshTotal();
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

        if (Time.now().value() >= _dayEndEpoch) {
            refreshTotal();
        }

        // Scored exactly as commitSession will score it. The session's day is taken
        // to be today, which holds while Schema.sessionDayByEnd is set.
        _preview = _timerMs > 0 ? Classifier.preview(currentSession(), maxHr(), _todayBest, _schema) : null;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        var data = new DisplayData();
        var preview = _preview;
        var gain = preview != null ? preview.gain : 0;
        data.weekTotal = _weekTotal + gain;
        data.gain = gain;
        data.goal = _weeklyGoal;
        data.preview = preview;
        data.avgHr = _avgHr;
        data.maxHr = preview != null ? maxHr() : 0;
        data.todayBest = _todayBest;
        data.hrThresholds = _hrThresholds;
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
    //! fire, and a lost session is invisible to the user (ROADMAP #009). The reset commit
    //! replaces this entry rather than adding one. A stop with no start epoch would be
    //! stored under a synthesised start that reset couldn't match, so it is skipped.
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
    }

    //! Also runs when settings change, so the max HR is read again too.
    public function refreshTotal() as Void {
        _weeklyGoal = Properties.getValue("weeklyGoal") as Number;
        _weekTotal = SessionLog.weekTotal(_schema);
        var now = Time.now().value();
        _todayBest = SessionLog.bestOnDay(_schema, now);
        _dayEndEpoch = Time.today().value() + Gregorian.SECONDS_PER_DAY;
        _maxHr = null;
    }

    private function currentSession() as SessionSummary {
        var startEpoch = _startEpoch;
        if (startEpoch == null) {
            startEpoch = Time.now().value() - _elapsedMs / 1000;
        }
        return new SessionSummary(startEpoch, _timerMs / 1000, _elapsedMs / 1000, _avgHr, _distanceM, _sport);
    }

    //! The stop commit deliberately leaves the totals alone: refreshing them would fold the
    //! session into _weekTotal and _todayBest, and the live preview's gain would drop to zero
    //! on the stop screen. The displayed total is the same either way; this keeps it steady.
    private function commitSession(stage as String) as Void {
        var maxHr = maxHr();
        var session = currentSession();
        var result = Classifier.classify(session, maxHr, _schema);

        SessionLog.commit(session, _subSport, maxHr, result, _schema, stage);
        if (stage.equals(SessionLog.COMMIT_RESET)) {
            refreshTotal();
        }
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
