import Toybox.Application;
import Toybox.Lang;

//! The spike's Storage: which activities have been processed, the last few results (for the
//! foreground list and the glance), and the max HR the foreground last resolved.
//!
//! Storage can't hold class instances, so everything here is a flat array, as the field's
//! SessionLog does.
//!
//! Every write can throw: the watch crashed once on 19 Sep 2026 inside setMaxHr, from the menu
//! opening, with an unhandled exception out of Storage.setValue. A spike that dies while
//! recording its own findings costs wear days, so each mutator catches, returns false and lets
//! its caller log a STOREFAIL line (Q12). The logging is not done here because this module is
//! also in glance scope, where the log module is not.
(:background, :glance)
module SpikeStore {

    const KEY_DONE = "done";
    const KEY_RESULTS = "results";
    const KEY_STEPS = "steps";
    const KEY_MAX_HR = "maxhr";

    //! Enough to notice a repeat; the activity history itself only holds a few entries.
    const MAX_DONE = 24;
    //! What the foreground lists and the week total is summed from: a busy week's sessions.
    const MAX_RESULTS = 20;

    //! One processed activity: [start epoch, points, avg HR x10, samples, estimator, when,
    //! duration s]. Points are -1 when the session happened but its heart rate couldn't be
    //! rebuilt: unknown, never 0 (VISION principle 5). Rows stored before 27 Sep 2026 have no
    //! duration; they count as 0 s long.
    //! Storage can't hold objects, so it is a flat array, as the field's SessionLog.Entry is.
    typedef Result as Array<Number or String>;

    enum {
        R_START,
        R_POINTS,
        R_AVG_HR_X10,
        R_SAMPLES,
        R_ESTIMATOR,
        R_WHEN,
        R_DURATION
    }

    //! The week summary the glance draws (WeekTally writes it): [week start epoch, points
    //! through today, steps before today, today's start epoch, today's best session, today's
    //! steps, unknown sessions, when, step tier thresholds and points flattened...].
    enum {
        W_WEEK_START,
        W_TOTAL,
        W_PREV_STEPS,
        W_TODAY_START,
        W_TODAY_BEST,
        W_TODAY_STEPS,
        W_UNKNOWN,
        W_WHEN,
        W_STEP_TIERS
    }

    function isDone(startEpoch as Number) as Boolean {
        var done = doneList();
        for (var i = 0; i < done.size(); i++) {
            if (done[i] == startEpoch) {
                return true;
            }
        }
        return false;
    }

    //! False if the write threw: the activity is then reconstructed again on the next wake,
    //! which the PC tool sees as a duplicate rather than as silence.
    function markDone(startEpoch as Number) as Boolean {
        var done = doneList();
        done.add(startEpoch);
        if (done.size() > MAX_DONE) {
            done = done.slice(done.size() - MAX_DONE, null);
        }
        return put(KEY_DONE, done as Array<Storage.ValueType>);
    }

    function doneList() as Array<Number> {
        var value = Storage.getValue(KEY_DONE);
        if (value == null) {
            return [] as Array<Number>;
        }
        return value as Array<Number>;
    }

    //! Newest last. The glance and the foreground list read these.
    function addResult(result as Result) as Boolean {
        var results = resultList();
        results.add(result);
        if (results.size() > MAX_RESULTS) {
            results = results.slice(results.size() - MAX_RESULTS, null);
        }
        return put(KEY_RESULTS, results as Array<Storage.ValueType>);
    }

    function resultList() as Array<Result> {
        var value = Storage.getValue(KEY_RESULTS);
        if (value == null) {
            return [] as Array<Result>;
        }
        return value as Array<Result>;
    }

    //! [steps, step goal, when], so the glance shows today's steps without reading sensors.
    function setSteps(steps as Number, goal as Number, when as Number) as Boolean {
        return put(KEY_STEPS, [steps, goal, when] as Array<Storage.ValueType>);
    }

    function steps() as Array<Number>? {
        var value = Storage.getValue(KEY_STEPS);
        if (value == null) {
            return null;
        }
        return value as Array<Number>;
    }

    //! Any other small value: the pending job, the week summary, bookkeeping.
    function get(key as String) as Storage.ValueType? {
        return Storage.getValue(key);
    }

    function remove(key as String) as Boolean {
        try {
            Storage.deleteValue(key);
            return true;
        } catch (e) {
            return false;
        }
    }

    function week() as Array<Number>? {
        var value = Storage.getValue("week");
        if (value == null) {
            return null;
        }
        return value as Array<Number>;
    }

    //! The fallback for scoring if Properties or UserProfile turn out to be unreadable in the
    //! background: whatever the foreground resolved last time it ran.
    function setMaxHr(maxHr as Number) as Boolean {
        return put(KEY_MAX_HR, maxHr);
    }

    function storedMaxHr() as Number {
        var value = Storage.getValue(KEY_MAX_HR);
        return value != null ? value as Number : 0;
    }

    //! The one place this module writes. A full or unhappy data store throws rather than
    //! returning anything, and a throw from a background wake loses the whole wake.
    function put(key as String, value as Storage.ValueType) as Boolean {
        try {
            Storage.setValue(key, value);
            return true;
        } catch (e) {
            return false;
        }
    }
}
