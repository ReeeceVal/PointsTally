import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Time;

//! The sleep programme's ratings, which Garmin's figures give as the programme shows them, and an
//! estimate of its score out of 100, whose formula it doesn't publish (weekly-app). Every value
//! that may need changing is a constant here.
(:background)
module SleepScore {

    enum {
        NEEDS_IMPROVEMENT,
        GOOD,           // Fair, for REM and deep
        EXCELLENT       // Good, for REM and deep
    }

    enum {
        R_BED,
        R_DURATION,
        R_REM,          // -1, as R_DEEP, on a night without REM
        R_DEEP
    }

    //! Minutes off the bedtime target, each rating under its own.
    const BED_EXCELLENT = 30;
    const BED_GOOD = 60;
    //! REM and deep, in whole per cent of the night.
    const STAGE_GOOD = 15;
    const STAGE_FAIR = 10;
    //! The target: the median bedtime, to this many minutes, from no fewer nights.
    const TARGET_STEP = 15;
    const TARGET_NIGHTS = 5;

    const BASE = 75;
    const BED_COST = 14;
    const BED_MOST = 60;
    const BEST_MINUTES = 450;
    const MINUTES_A_POINT = 7;
    const MINUTES_MOST = 90;
    const STAGE_FROM = 13;
    //! Nights without REM: a rougher estimate, from few nights.
    const NO_REM = 45;
    const NO_REM_GOOD_DURATION = 54;

    //! The bedtime target of the week starting on `week`, in minutes as N_BED, or -1 with too
    //! few nights before it.
    function target(rows as Array, week as Number) as Number {
        var beds = [] as Array<Number>;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i] as Array<Number>;
            if (row[Nights.N_DAY] >= week || row[Nights.N_DAY] < week - Nights.TARGET_DAYS) {
                continue;
            }
            var at = beds.size();
            beds.add(row[Nights.N_BED]);
            while (at > 0 && beds[at - 1] > row[Nights.N_BED]) {
                beds[at] = beds[at - 1];
                at--;
            }
            beds[at] = row[Nights.N_BED];
        }
        var n = beds.size();
        if (n < TARGET_NIGHTS) {
            return -1;
        }
        var middle = (beds[(n - 1) / 2] + beds[n / 2]) / 120.0;
        return Math.round(middle / TARGET_STEP).toNumber() * TARGET_STEP;
    }

    function minutes(row as Array<Number>) as Number {
        return (row[Nights.N_SLEEP] + 30) / 60;
    }

    //! A stage in whole per cent, as the programme shows it.
    function percent(row as Array<Number>, stage as Number) as Number {
        return (100.0 * row[stage] / 60 / minutes(row) + 0.5).toNumber();
    }

    function ratings(row as Array<Number>, target as Number) as Array<Number> {
        var off = (row[Nights.N_BED] / 60 - target).abs();
        var slept = minutes(row);
        var out = [
            off < BED_EXCELLENT ? EXCELLENT : (off < BED_GOOD ? GOOD : NEEDS_IMPROVEMENT),
            slept >= 420 && slept <= 480 ? EXCELLENT : (slept >= 360 && slept <= 540 ? GOOD : NEEDS_IMPROVEMENT),
            -1, -1
        ] as Array<Number>;
        if (row[Nights.N_REM] > 0) {
            out[R_REM] = stage(percent(row, Nights.N_REM));
            out[R_DEEP] = stage(percent(row, Nights.N_DEEP));
        }
        return out;
    }

    function stage(percent as Number) as Number {
        return percent > STAGE_GOOD ? EXCELLENT : (percent > STAGE_FAIR ? GOOD : NEEDS_IMPROVEMENT);
    }

    //! The estimate for a night, rounded only at the end.
    function estimate(row as Array<Number>, target as Number) as Number {
        var rated = ratings(row, target);
        if (rated[R_REM] < 0) {
            return rated[R_DURATION] >= GOOD ? NO_REM_GOOD_DURATION : NO_REM;
        }
        var off = (row[Nights.N_BED] / 60.0 - target).abs();
        off = (off > BED_MOST ? BED_MOST : off).toFloat() / BED_MOST;
        var away = (minutes(row) - BEST_MINUTES).abs();
        away = away > MINUTES_MOST ? MINUTES_MOST : away;
        var score = BASE - BED_COST * off * off - away.toFloat() / MINUTES_A_POINT
            + over(row, Nights.N_REM) + over(row, Nights.N_DEEP);
        var whole = (score + 0.5).toNumber();
        var least = minimum(rated);
        whole = whole < least ? least : whole;
        return whole > 100 ? 100 : whole;
    }

    //! A point for each per cent of a stage past STAGE_FROM.
    function over(row as Array<Number>, stage as Number) as Float {
        var past = 100.0 * row[stage] / row[Nights.N_SLEEP] - STAGE_FROM;
        return past > 0 ? past : 0.0;
    }

    //! The least the programme's published examples give for these ratings or lower ones.
    //! Quality is the worse of REM and deep.
    function minimum(rated as Array<Number>) as Number {
        var quality = rated[R_REM] < rated[R_DEEP] ? rated[R_REM] : rated[R_DEEP];
        // Bedtime, duration, quality, score; highest first.
        var examples = [
            [2, 2, 2, 75], [2, 1, 2, 70], [1, 2, 2, 70], [2, 2, 1, 60], [1, 1, 2, 60], [1, 0, 1, 50]
        ] as Array<Array<Number> >;
        for (var i = 0; i < examples.size(); i++) {
            var e = examples[i];
            if (rated[R_BED] >= e[0] && rated[R_DURATION] >= e[1] && quality >= e[2]) {
                return e[3];
            }
        }
        return 0;
    }

    //! The estimates of the seven days from `week`, -1 where there's none.
    function scores(rows as Array, week as Number, target as Number) as Array<Number> {
        var out = [] as Array<Number>;
        for (var i = 0; i < 7; i++) {
            var row = target >= 0 ? Nights.on(rows, week + i) : null;
            out.add(row != null ? estimate(row, target) : -1);
        }
        return out;
    }

    function total(scores as Array<Number>) as Number {
        var sum = 0;
        for (var i = 0; i < scores.size(); i++) {
            sum += scores[i] > 0 ? scores[i] : 0;
        }
        return sum;
    }

    //! Brings the glance's sleep figures up to date.
    function update() as Void {
        if (Data.sleepGoal() == 0) {
            return;
        }
        var rows = Data.list(Nights.KEY_ROWS);
        var week = Nights.week(Nights.today());
        Data.put(Data.KEY_SLEEP, [Tally.weekStart(Time.today().value(), Tally.schema()),
            total(scores(rows, week, target(rows, week)))] as Array<Application.Storage.ValueType>);
    }

    //! Whether a day with no sleep stored is settled: a later night has come, or Garmin still
    //! had none two days on. Else the night may still sync.
    function settled(rows as Array, day as Number, asked as Number) as Boolean {
        var last = rows.size() > 0 ? (rows[rows.size() - 1] as Array<Number>)[Nights.N_DAY] : 0;
        return last > day || asked / 86400 >= day + 2;
    }
}
