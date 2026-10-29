import Toybox.Lang;
import Toybox.System;

//! Logs each captured session as a CSV line. The field stores nothing since #033: the week
//! belongs to the glance app, and the log is what the PC tools read (check_sessions.py,
//! quality_report.py).
module SessionLog {

    //! The speed-workout columns come after commit, so older parsers keep reading the rest.
    const CSV_HEADER = "SESSION,start_epoch,timer_sec,elapsed_sec,avg_hr,hr_pct_x10,max_hr,points,reason,schema,commit,"
        + "sport,sub_sport,distance_m,speed_mph";

    //! Which callback wrote the line. A "stop" with no matching "reset" means the reset
    //! callback never fired, which is the loss this defends against (ROADMAP #009).
    const COMMIT_STOP = "stop";
    const COMMIT_RESET = "reset";

    //! Logs the session. The same session is committed at timer stop and again at reset; the
    //! checker keeps the last line per start epoch.
    function commit(session as SessionSummary, subSport as Number?, maxHr as Number, result as ClassifyResult,
                    schema as Schema, stage as String) as Void {
        // On device this goes to /GARMIN/APPS/LOGS/<PRGNAME>.TXT if that file exists. The
        // VERSION line says which build wrote the session (ROADMAP #046).
        System.println(versionLine());
        System.println(CSV_HEADER);
        System.println(toCsv(session, maxHr, result, schema, stage)
            + captureCsv(session, subSport, Classifier.avgSpeedMph(session, schema)));
    }

    function versionLine() as String {
        return "VERSION," + Version.VERSION;
    }

    //! "SESSION,start,timer,elapsed,avg_hr,hr_pct_x10,max_hr,points,reason,schema,commit",
    //! with -1 for an unknown average HR.
    function toCsv(session as SessionSummary, maxHr as Number, result as ClassifyResult, schema as Schema,
                   stage as String) as String {
        var avgHr = session.avgHr;
        return "SESSION," + session.startEpoch + "," + session.timerSec + "," + session.elapsedSec
            + "," + (avgHr != null ? avgHr : -1) + "," + (result.hrPct * 10).toNumber() + "," + maxHr
            + "," + result.points + "," + result.reason + "," + schema.id + "," + stage;
    }

    //! ",sport,sub_sport,distance_m,speed_mph", with -1 for anything unknown. Speed is whole
    //! metres per hour (km/h x 1000), as the speed tiers are.
    function captureCsv(session as SessionSummary, subSport as Number?, speedMph as Number) as String {
        var sport = session.sport;
        var distanceM = session.distanceM;
        return "," + (sport != null ? sport : -1) + "," + (subSport != null ? subSport : -1)
            + "," + (distanceM != null ? distanceM.toNumber() : -1) + "," + speedMph;
    }
}
