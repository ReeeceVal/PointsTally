import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

//! Caches the live activity stats every second and commits a session when the
//! activity ends. The only UI is the running weekly total against the goal.
//!
//! onTimerStop also fires on pauses the user may resume, so the commit happens on
//! onTimerReset, which fires once when the activity is saved *or discarded*.
//! Discarded activities can't be told apart and are logged too.
//! TODO: confirm this in the simulator with FIT playback.
//! TODO: multisport legs (onNextMultisportLeg) are currently scored as one session.
class PointTallyField extends WatchUi.SimpleDataField {

    private var _timerMs as Number = 0;
    private var _elapsedMs as Number = 0;
    private var _avgHr as Number? = null;
    private var _distanceM as Float? = null;
    private var _startEpoch as Number? = null;

    private var _weekTotal as Number = 0;
    private var _weeklyGoal as Number = 0;

    public function initialize() {
        SimpleDataField.initialize();
        label = WatchUi.loadResource(Rez.Strings.FieldLabel) as String;
        refreshTotal();
    }

    public function compute(info as Activity.Info) as Numeric or Duration or String or Null {
        // Keep the last non-null value so a late null reading can't erase a good one.
        var timerMs = info.timerTime;
        if (timerMs != null) {
            _timerMs = timerMs;
        }
        var elapsedMs = info.elapsedTime;
        if (elapsedMs != null) {
            _elapsedMs = elapsedMs;
        }
        var avgHr = info.averageHeartRate;
        if (avgHr != null) {
            _avgHr = avgHr;
        }
        var distanceM = info.elapsedDistance;
        if (distanceM != null) {
            _distanceM = distanceM;
        }
        var startTime = info.startTime;
        if (startTime != null) {
            _startEpoch = startTime.value();
        }

        if (_weeklyGoal <= 0) {
            return _weekTotal.format("%d");
        }
        return _weekTotal.format("%d") + "/" + _weeklyGoal.format("%d");
    }

    public function onTimerReset() as Void {
        if (_timerMs > 0) {
            commitSession();
        }
        _timerMs = 0;
        _elapsedMs = 0;
        _avgHr = null;
        _distanceM = null;
        _startEpoch = null;
    }

    public function refreshTotal() as Void {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        _weeklyGoal = Properties.getValue("weeklyGoal") as Number;
        _weekTotal = SessionLog.weekTotal(schema);
    }

    private function commitSession() as Void {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var maxHr = currentMaxHr(schema);

        var startEpoch = _startEpoch;
        if (startEpoch == null) {
            startEpoch = Time.now().value() - _elapsedMs / 1000;
        }
        var session = new SessionSummary(startEpoch, _timerMs / 1000, _elapsedMs / 1000, _avgHr, _distanceM);
        var result = Classifier.classify(session, maxHr, schema);

        SessionLog.append(session, maxHr, result, schema.id);
        refreshTotal();
    }

    private function currentMaxHr(schema as Schema) as Number {
        var overrideBpm = Properties.getValue("maxHrOverride") as Number;
        var birthYear = Properties.getValue("birthYear") as Number;
        var birthMonth = Properties.getValue("birthMonth") as Number;
        var birthDay = Properties.getValue("birthDay") as Number;
        if (birthYear <= 0) {
            // The Garmin profile only has a birth year, so age may be a year out.
            birthMonth = 0;
            birthDay = 0;
            var profileYear = UserProfile.getProfile().birthYear;
            if (profileYear != null) {
                birthYear = profileYear;
            }
        }
        var today = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var age = MaxHr.ageOn(birthYear, birthMonth, birthDay, today.year as Number, today.month as Number, today.day);
        return MaxHr.resolve(overrideBpm, age, schema.maxHrFormula);
    }
}
