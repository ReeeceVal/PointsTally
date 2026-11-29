import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! Seeds the glance app's Storage with a demo week, so every state the screens can show is
//! visible in the simulator, which has no activity history to rebuild (ROADMAP #016).
//! tools/sim.ps1 -Demo copies this file into a %TEMP% build of the app and calls seed() from
//! TallyApp.onStart; it never ships.
//!
//! onStart also runs for the glance, where only (:glance) code is loaded, so this writes
//! Storage directly and touches no rule code. The glance's summary is written from the table
//! below; opening the app recomputes it from the seeded rows, and the two should agree.
//!
//! The week, by day (only the days so far are shown). Max HR 190 unless the simulator's
//! profile or settings say otherwise:
//!   Sat  Walk 40 min ~130 bpm, answered 132+   200, confirmed (ROADMAP #029)
//!   Sun  Soccer 81 min ~142 bpm              200, firm
//!   Mon  Run 30 min, 10.4 km/h               100 on speed
//!   Tue  Walk 45 min ~129 bpm (+/-4)         100-200, one question (132)
//!   Wed  Training 40 min, no heart rate      50 from 6,100 steps, +?, two questions
//!   Thu  Manual: Gym 100, Class 50           100, only the best counts
//!   Fri  12,300 steps                        100
//! and last Monday a 100-200 walk, to check while last week is open (Saturday to Tuesday).
(:glance, :background)
module GlanceDemo {

    const DAY = 86400;
    //! Per day: [low, high, unknown, best session or manual low, ... high, steps].
    const DAYS = [
        [200, 200, 0, 200, 200, 7412],
        [200, 200, 0, 200, 200, 3100],
        [100, 100, 0, 100, 100, 8800],
        [100, 200, 0, 100, 200, 4200],
        [50, 50, 1, 0, 0, 6100],
        [100, 100, 0, 100, 100, 2900],
        [100, 100, 0, 0, 0, 12300]
    ] as Array<Array<Number>>;

    function seed() as Void {
        var today = Clock.today().value();
        var dayOfWeek = Gregorian.info(new Time.Moment(today + DAY / 2), Time.FORMAT_SHORT).day_of_week as Number;
        var index = (dayOfWeek - Gregorian.DAY_SATURDAY + 7) % 7;
        var start = today - index * DAY;

        var answered = start + 10 * 3600;
        var rows = [
            row(start - 5 * DAY + 18 * 3600, 45, 1290, 100, 200, Store.HR_REBUILT, Store.FLAG_TENTATIVE,
                Activity.SPORT_WALKING),
            row(answered, 40, 1300, 200, 200, Store.HR_CONFIRMED, 0, Activity.SPORT_WALKING),
            row(start + 1 * DAY + 15 * 3600, 81, 1420, 200, 200, Store.HR_REBUILT, 0, 7),
            row(start + 2 * DAY + 7 * 3600, 30, 1190, 100, 100, Store.HR_REBUILT, 0, Activity.SPORT_RUNNING),
            row(start + 3 * DAY + 18 * 3600, 45, 1290, 100, 200, Store.HR_REBUILT, Store.FLAG_TENTATIVE,
                Activity.SPORT_WALKING),
            row(start + 4 * DAY + 12 * 3600, 40, -1, 0, 300, Store.HR_NONE, Store.FLAG_TENTATIVE,
                Activity.SPORT_TRAINING)
        ] as Array<Array<Number>>;
        Storage.setValue(Store.KEY_SESSIONS, rows as Array<Storage.ValueType>);
        var steps = [] as Array<Number>;
        for (var i = 0; i < 7; i++) {
            steps.add(start + i * DAY);
            steps.add(DAYS[i][5]);
        }
        Storage.setValue(Store.KEY_STEPS, steps as Array<Storage.ValueType>);
        // Thursday: Gym 100 and Class 50.
        Storage.setValue(Store.KEY_MANUAL, [
            [start + 5 * DAY, 100, 0, start + 5 * DAY + 19 * 3600],
            [start + 5 * DAY, 50, 1, start + 5 * DAY + 20 * 3600]
        ] as Array<Storage.ValueType>);
        // Saturday's walk was 100-200 (126-134 bpm) until the user answered "132 or more".
        Storage.setValue(Store.KEY_ANSWERS, [
            [answered, 132, 134, 100, 100, 200, Store.FLAG_TENTATIVE, Store.HR_REBUILT, answered + 3 * 3600]
        ] as Array<Storage.ValueType>);
        // The rows were scored at max HR 190, so the questions need it too. Properties can't be
        // written from the glance or the background, hence the catch.
        Storage.setValue(Store.KEY_MAX_HR, 190);
        try {
            Properties.setValue("maxHrOverride", 190);
        } catch (e) {
        }

        var summary = [start, 0, 0, 0, today, DAYS[index][5], DAYS[index][3], DAYS[index][4], DAYS[index][2],
                       Clock.now().value(), 5000, 50, 10000, 100] as Array<Number>;
        for (var i = 0; i < index; i++) {
            summary[Store.W_PREV_LOW] += DAYS[i][0];
            summary[Store.W_PREV_HIGH] += DAYS[i][1];
            summary[Store.W_PREV_UNKNOWN] += DAYS[i][2];
        }
        Storage.setValue(Store.KEY_WEEK, summary as Array<Storage.ValueType>);

        // Past weeks: the goal reached, one with a range left open and a manual entry, and a
        // quiet one.
        Storage.setValue(Store.KEY_WEEKS, [
            past(start - 7 * DAY, 600, [100, 200, 0, 100, 300, 50, 100], [1, 2, 0, 1, 2, 1, 1], 0, 0),
            past(start - 14 * DAY, 600, [50, 100, 200, 0, 0, 100, 50], [1, 2, 6, 0, 0, 3, 1], 100, 100),
            past(start - 21 * DAY, 600, [0, 50, 0, 50, 100, 0, 0], [0, 1, 0, 1, 1, 0, 0], 0, 0)
        ] as Array<Storage.ValueType>);
        Storage.setValue(Store.KEY_VERSION, Store.VERSION);
        Storage.setValue(Store.KEY_INSTALLED, start - 30 * DAY);
        Storage.setValue(Store.KEY_PROMPTED, 1);
        Storage.deleteValue(Store.KEY_JOB);
    }

    //! The API build's demo (api-watch-spike) adds a 45-minute walk that ended 10 minutes ago, so
    //! a temporal event in the simulator has a recent session to ask the Personal API about. The
    //! API won't list a made-up walk, so its line says "-": what it measures is the token, the
    //! response code and the memory. Each start replaces it with a new one, for repeat readings.
    function seedRecent() as Void {
        var rows = Storage.getValue(Store.KEY_SESSIONS) as Array<Array<Number>>?;
        if (rows == null) {
            return;
        }
        var start = Clock.now().value() - 55 * 60;
        rows.add(row(start, 45, 1290, 100, 200, Store.HR_REBUILT, Store.FLAG_TENTATIVE, Activity.SPORT_WALKING));
        Storage.setValue(Store.KEY_SESSIONS, rows as Array<Storage.ValueType>);
    }

    function row(at as Number, minutes as Number, avgX10 as Number, low as Number, high as Number,
                 source as Number, flags as Number, sport as Number) as Array<Number> {
        var distance = sport == Activity.SPORT_RUNNING ? 5200 : -1;
        return [at, minutes * 60, distance, sport, avgX10, minutes, low, low, high, source, flags, at]
            as Array<Number>;
    }

    function past(start as Number, goal as Number, lows as Array<Number>, codes as Array<Number>,
                  pending as Number, manual as Number) as Array<Number> {
        var total = 0;
        for (var i = 0; i < lows.size(); i++) {
            total += lows[i];
        }
        var record = [start, goal, total, total + pending, 0, manual] as Array<Number>;
        record.addAll(lows);
        record.addAll(codes);
        return record;
    }
}
