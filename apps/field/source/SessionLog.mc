import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! Persists one entry per captured session. Storage can't hold class instances,
//! so entries are flat arrays indexed by the F_* constants below.
module SessionLog {

    const STORAGE_KEY = "sessions";
    //! Keeps the stored array under Storage's per-value size limit.
    const MAX_ENTRIES = 60;

    enum {
        F_START,
        F_TIMER_SEC,
        F_ELAPSED_SEC,
        F_AVG_HR,
        F_HR_PCT_X10,
        F_MAX_HR,
        F_POINTS,
        F_REASON,
        F_SCHEMA
    }

    //! The speed-workout columns come after commit, so older parsers keep reading the rest.
    const CSV_HEADER = "SESSION,start_epoch,timer_sec,elapsed_sec,avg_hr,hr_pct_x10,max_hr,points,reason,schema,commit,"
        + "sport,sub_sport,distance_m,speed_mph";

    //! Which callback wrote the line. A "stop" with no matching "reset" means the reset
    //! callback never fired, which is the loss this defends against (ROADMAP #009).
    const COMMIT_STOP = "stop";
    const COMMIT_RESET = "reset";

    typedef Entry as Array<Number or String>;

    //! Stores the session and logs it. The same session is committed at timer stop and
    //! again at reset; the second commit replaces the first rather than adding an entry.
    //! The commit stage and the speed inputs are logged but not stored, so entries keep their layout.
    function commit(session as SessionSummary, subSport as Number?, maxHr as Number, result as ClassifyResult,
                    schema as Schema, stage as String) as Void {
        var avgHr = session.avgHr;
        var entry = [
            session.startEpoch,
            session.timerSec,
            session.elapsedSec,
            avgHr != null ? avgHr : -1,
            (result.hrPct * 10).toNumber(),
            maxHr,
            result.points,
            result.reason,
            schema.id
        ] as Entry;

        var entries = upsert(load(), entry);
        if (entries.size() > MAX_ENTRIES) {
            entries = entries.slice(entries.size() - MAX_ENTRIES, null);
        }
        Storage.setValue(STORAGE_KEY, entries as Array<Storage.ValueType>);

        // On device this goes to /GARMIN/APPS/LOGS/<PRGNAME>.TXT if that file exists.
        System.println(CSV_HEADER);
        System.println(toCsv(entry, stage) + captureCsv(session, subSport, Classifier.avgSpeedMph(session, schema)));
    }

    //! ",sport,sub_sport,distance_m,speed_mph", with -1 for anything unknown. Speed is whole
    //! metres per hour (km/h x 1000), as the speed tiers are.
    function captureCsv(session as SessionSummary, subSport as Number?, speedMph as Number) as String {
        var sport = session.sport;
        var distanceM = session.distanceM;
        return "," + (sport != null ? sport : -1) + "," + (subSport != null ? subSport : -1)
            + "," + (distanceM != null ? distanceM.toNumber() : -1) + "," + speedMph;
    }

    //! Replaces the entry for the same session, or appends a new one. A session's start
    //! epoch comes from Activity.Info and doesn't move, so it identifies the session.
    function upsert(entries as Array<Entry>, entry as Entry) as Array<Entry> {
        var index = indexOfStart(entries, entry[F_START] as Number);
        if (index >= 0) {
            entries[index] = entry;
        } else {
            entries.add(entry);
        }
        return entries;
    }

    //! The last entry with this start epoch, or -1. Searched backwards: the session being
    //! committed twice is the most recent one.
    function indexOfStart(entries as Array<Entry>, startEpoch as Number) as Number {
        for (var i = entries.size() - 1; i >= 0; i--) {
            if ((entries[i][F_START] as Number) == startEpoch) {
                return i;
            }
        }
        return -1;
    }

    function toCsv(entry as Entry, stage as String) as String {
        var line = "SESSION";
        for (var i = 0; i < entry.size(); i++) {
            line += "," + entry[i].toString();
        }
        return line + "," + stage;
    }

    function load() as Array<Entry> {
        var value = Storage.getValue(STORAGE_KEY);
        if (value == null) {
            return [] as Array<Entry>;
        }
        return value as Array<Entry>;
    }

    //! Uncapped points for the current week (see Classifier.sumSessions).
    function weekTotal(schema as Schema) as Number {
        var weekStart = currentWeekStartEpoch(schema.weekStartDay);
        var entries = load();
        var dayKeys = [] as Array<Number>;
        var points = [] as Array<Number>;
        for (var i = 0; i < entries.size(); i++) {
            var entry = entries[i];
            var dayEpoch = sessionDayEpoch(entry[F_START] as Number, entry[F_ELAPSED_SEC] as Number, schema.sessionDayByEnd);
            if (dayEpoch >= weekStart) {
                dayKeys.add(localDayKey(dayEpoch));
                points.add(entry[F_POINTS] as Number);
            }
        }
        return Classifier.sumSessions(dayKeys, points, schema.bestSessionPerDay);
    }

    //! The most points logged for the local day containing epoch (0 if none).
    function bestOnDay(schema as Schema, epoch as Number) as Number {
        var dayKey = localDayKey(epoch);
        var entries = load();
        var best = 0;
        for (var i = 0; i < entries.size(); i++) {
            var entry = entries[i];
            var points = entry[F_POINTS] as Number;
            var dayEpoch = sessionDayEpoch(entry[F_START] as Number, entry[F_ELAPSED_SEC] as Number, schema.sessionDayByEnd);
            if (points > best && localDayKey(dayEpoch) == dayKey) {
                best = points;
            }
        }
        return best;
    }

    //! The moment that decides which day and week a session counts towards.
    function sessionDayEpoch(startEpoch as Number, elapsedSec as Number, byEnd as Boolean) as Number {
        return byEnd ? startEpoch + elapsedSec : startEpoch;
    }

    //! yyyymmdd of the local calendar day containing epoch.
    function localDayKey(epoch as Number) as Number {
        var info = Gregorian.info(new Time.Moment(epoch), Time.FORMAT_SHORT);
        return (info.year as Number) * 10000 + (info.month as Number) * 100 + info.day;
    }

    function currentWeekStartEpoch(weekStartDay as Number) as Number {
        var dayOfWeek = Gregorian.info(Time.now(), Time.FORMAT_SHORT).day_of_week as Number;
        return Time.today().value() - daysSinceWeekStart(dayOfWeek, weekStartDay) * Gregorian.SECONDS_PER_DAY;
    }

    //! Both arguments are Gregorian.DAY_* values (Sunday = 1 … Saturday = 7).
    function daysSinceWeekStart(dayOfWeek as Number, weekStartDay as Number) as Number {
        return (dayOfWeek - weekStartDay + 7) % 7;
    }
}
