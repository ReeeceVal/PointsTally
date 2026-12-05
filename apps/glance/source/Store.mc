import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;

//! Everything the app keeps in Storage, and the one place it writes there (apart from the
//! journal and the health counters, which have their own budgets). ROADMAP #016.
//!
//! Storage can't hold class instances, so every record is a flat array indexed by the enums
//! below, as the field's SessionLog does. Every write can throw (the spike crashed on 19 Sep
//! 2026 inside Storage.setValue), so put() catches and returns false, and callers record it.
//!
//! **An activity is done when its session row exists.** There is no separate done list: the
//! spike marked activities done before rebuilding them, so one failed write lost a session for
//! good. Rows are upserted by start epoch, so writing one twice replaces it.
(:background, :glance)
module Store {

    const KEY_VERSION = "v";
    const KEY_INSTALLED = "installed";
    const KEY_SESSIONS = "sessions";
    const KEY_JOB = "job";
    //! Not the spike's "week", whose layout differs: the glance may run before the first v1 wake.
    const KEY_WEEK = "thisweek";
    const KEY_WEEKS = "weeks";
    const KEY_STEPS = "daysteps";
    const KEY_MANUAL = "manual";
    const KEY_MAX_HR = "maxhr";
    //! The user's heart-rate answers (ROADMAP #029). Written only by the foreground, like
    //! KEY_MANUAL: the background rewrites KEY_SESSIONS, so a row can lose an answer, and
    //! Confirm.reapply restores it from here.
    const KEY_ANSWERS = "answers";
    //! Step notifications (ROADMAP #043): [day start, points announced] in StepAlert.A_*, and
    //! the foreground's copy of the Step alerts setting.
    const KEY_STEP_ALERT = "stepalert";
    const KEY_STEP_ALERTS_ON = "stepalertson";
    //! The points alerts (ROADMAP #020): [goal week, goal-nudge week, recap week, handled
    //! session starts...] in Alerts.AL_*. Missing means the first wake on that version.
    const KEY_ALERTS = "alerts";
    //! When the wake under way started, cleared when it ends. A wake that finds it set counts
    //! the one before as killed (ROADMAP #032).
    const KEY_WAKING = "waking";
    //! The goal-reached burst (ROADMAP #040): the week start it last played for, and
    //! [week start, total] as the week view last showed it, for the ring to sweep from. Written
    //! only by the foreground, like KEY_ANSWERS.
    const KEY_CELEBRATED = "celebrated";
    const KEY_SEEN = "seen";
    //! Set once the first-open prompt has been shown (ROADMAP first-open-prompt). Foreground only.
    const KEY_PROMPTED = "prompted";
    //! The Personal API option (api-heart-rate), only with a key: the token as [token, expiry
    //! epoch], and the rows asked about, as [start, last try, average HR or ApiFetch.NO_*,
    //! tries] each (ApiFetch.F_*). KEY_API_SEEN is Garmin's answers: the background writes it,
    //! and the app's own fetch on opening, never Confirm. An average there is applied over any
    //! hand answer on every path that writes a row (ApiState.apply).
    const KEY_API_TOKEN = "apitoken";
    const KEY_API_SEEN = "apiseen";
    //! When a background wake began asking, cleared when that wake ends normally.
    const KEY_API_ASKING = "apiasking";
    //! The key's state, in ApiState.K_*: which key it is (a fingerprint, never the key), when
    //! Garmin refused it, when Garmin last replied, and which key's expiry was alerted.
    const KEY_API_STATE = "apistate";
    //! What the glance shows about the API: [sessions waiting for the phone, 1 if the key
    //! expired], written by Week.update with a key, removed without one.
    const KEY_API_GLANCE = "apiglance";

    const VERSION = 1;
    //! Rows are kept long enough to rewrite last week until it freezes (5 days after it ends).
    const KEEP_SEC = 16 * 86400;

    //! One rebuilt (or, with #029, confirmed) activity.
    enum {
        S_START,       // start epoch, the row's key
        S_DURATION,    // seconds, from the activity history (timer time, measured 1 Oct 2026)
        S_DISTANCE,    // metres, or -1
        S_SPORT,       // Activity.SPORT_*, or -1
        S_AVG_X10,     // rebuilt (or confirmed) average HR x10, or -1 when unknown
        S_SAMPLES,     // HR samples inside the window
        S_LOW,         // the fewest points within the band (D-033): what the week counts
        S_EST,         // the points at the average itself
        S_HIGH,        // the most points within the band
        S_HR_SOURCE,   // HR_*
        S_FLAGS,       // FLAG_*
        S_AT,          // when the row was written
        S_SIZE
    }

    enum {
        HR_NONE,       // no heart rate: unknown, shown as "+?", never 0
        HR_REBUILT,    // from the watch's minute samples
        HR_CONFIRMED,  // entered or confirmed by the user (ROADMAP #029)
        HR_API         // Garmin's exact average, from the Personal API (api-heart-rate)
    }

    const FLAG_TENTATIVE = 1;
    const FLAG_SPARSE = 2;
    const FLAG_ABANDONED = 4;

    //! The glance's summary of the current week, so the glance loads no rule code.
    enum {
        W_WEEK_START,
        W_PREV_LOW,       // the days before today, low ends summed
        W_PREV_HIGH,      // ... and high ends
        W_PREV_UNKNOWN,   // days before today with an unknown session that could raise them
        W_TODAY_START,
        W_TODAY_STEPS,    // today's steps at the update; the glance uses the live count
        W_TODAY_LOW,      // today's best session or manual entry, without steps
        W_TODAY_HIGH,
        W_TODAY_UNKNOWN,
        W_WHEN,           // when the rebuild last ran: older than 6 hours is shown as stale
        W_STEP_TIERS      // then [min steps, points] pairs from PointsConfig
    }

    //! One finished week (D-035), newest first in KEY_WEEKS.
    enum {
        P_WEEK_START,
        P_GOAL,
        P_LOW,
        P_HIGH,
        P_UNKNOWN_DAYS,
        P_MANUAL,       // points that came from manual entries
        P_DAYS          // then 7 day lows, then 7 day codes (Week.C_* | Week.F_*)
    }

    //! One answered session in KEY_ANSWERS: the window of average HRs its answers leave, and
    //! the row as it was rebuilt, which Clear puts back.
    enum {
        A_START,
        A_FROM,         // the lowest average HR (bpm) the answers allow
        A_TO,           // ... and the highest
        A_LOW,          // the rebuilt row's S_LOW, S_EST, S_HIGH, S_FLAGS and S_HR_SOURCE
        A_EST,
        A_HIGH,
        A_FLAGS,
        A_SOURCE,
        A_AT,           // when the last answer was given
        A_SIZE
    }

    //! One manual entry in KEY_MANUAL (D-034).
    enum {
        M_DAY,          // the local midnight of its day
        M_POINTS,
        M_LABEL,        // an index into Manual.LABELS
        M_ID,           // when it was added: the id for edit and delete (ROADMAP #029)
        M_SIZE
    }

    //! Tests only: the number of writes to allow before the next one throws, as if the
    //! watchdog had killed the process there. -1 (always, outside tests) means never.
    var killAfter as Number = -1;

    function get(key as String) as Storage.ValueType? {
        return Storage.getValue(key);
    }

    function put(key as String, value as Storage.ValueType) as Boolean {
        checkKill();
        try {
            Storage.setValue(key, value);
            return true;
        } catch (e) {
            return false;
        }
    }

    function remove(key as String) as Boolean {
        checkKill();
        try {
            Storage.deleteValue(key);
            return true;
        } catch (e) {
            return false;
        }
    }

    function checkKill() as Void {
        if (killAfter < 0) {
            return;
        }
        if (killAfter == 0) {
            throw new KilledForTest();
        }
        killAfter--;
    }

    function number(key as String, fallback as Number) as Number {
        var value = Storage.getValue(key);
        return value instanceof Number ? value : fallback;
    }

    //! Oldest first.
    function sessions() as Array<Array<Number>> {
        var value = Storage.getValue(KEY_SESSIONS);
        return value != null ? value as Array<Array<Number>> : [] as Array<Array<Number>>;
    }

    function sessionAt(rows as Array<Array<Number>>, start as Number) as Array<Number>? {
        for (var i = 0; i < rows.size(); i++) {
            if (rows[i][S_START] == start) {
                return rows[i];
            }
        }
        return null;
    }

    //! Inserts the row in start order, replacing one with the same start, and drops rows that
    //! started more than KEEP_SEC ago.
    function upsertSession(row as Array<Number>) as Boolean {
        var rows = sessions();
        var cutoff = Clock.now().value() - KEEP_SEC;
        var kept = [] as Array<Array<Number>>;
        var placed = false;
        for (var i = 0; i < rows.size(); i++) {
            var start = rows[i][S_START];
            if (start < cutoff || start == row[S_START]) {
                continue;
            }
            if (!placed && start > row[S_START]) {
                kept.add(row);
                placed = true;
            }
            kept.add(rows[i]);
        }
        if (!placed) {
            kept.add(row);
        }
        return put(KEY_SESSIONS, kept as Array<Storage.ValueType>);
    }

    //! The manual entries, in the M_* layout, in the order they were added.
    function manual() as Array<Array<Number>> {
        var value = Storage.getValue(KEY_MANUAL);
        return value != null ? value as Array<Array<Number>> : [] as Array<Array<Number>>;
    }

    function week() as Array<Number>? {
        var value = Storage.getValue(KEY_WEEK);
        return value != null ? value as Array<Number> : null;
    }

    function weeks() as Array<Array<Number>> {
        var value = Storage.getValue(KEY_WEEKS);
        return value != null ? value as Array<Array<Number>> : [] as Array<Array<Number>>;
    }
}

//! Thrown by Store.checkKill in tests: a stand-in for the watchdog killing a wake mid-write.
(:background, :glance)
class KilledForTest extends Lang.Exception {
    public function initialize() {
        Exception.initialize();
    }
}
