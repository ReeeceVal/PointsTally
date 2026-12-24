import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! The points: each day the best of its steps, its workouts and its manual entry (D-027, D-034),
//! this week and last. Everything is exact, so there are no ranges and nothing to confirm.
(:background)
module Tally {

    const DAY = 86400;

    enum {
        C_NONE,
        C_STEPS,
        C_WORKOUT,
        C_MANUAL
    }

    //! A day, from day().
    enum {
        D_POINTS,
        D_WHAT,     // C_*
        D_STEPS,    // -1 when Garmin gave none
        D_ROW       // the index in the activities of the workout that counted, or -1
    }

    function schema() as Schema {
        return PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
    }

    //! The local midnight that starts the week holding `today`, itself a local midnight.
    function weekStart(today as Number, schema as Schema) as Number {
        var dayOfWeek = Gregorian.info(new Time.Moment(today + DAY / 2), Time.FORMAT_SHORT).day_of_week as Number;
        return today - ((dayOfWeek - schema.weekStartDay + 7) % 7) * DAY;
    }

    //! "2026-12-19", as Garmin names days.
    function dayKey(day as Number) as String {
        var info = Gregorian.info(new Time.Moment(day + DAY / 2), Time.FORMAT_SHORT);
        return info.year.format("%04d") + "-" + (info.month as Number).format("%02d") + "-" + info.day.format("%02d");
    }

    //! The moment that decides an activity's day: its end (D-008).
    function countsAt(row as Array, schema as Schema) as Number {
        return (row[Data.A_START] as Number) + (schema.sessionDayByEnd ? row[Data.A_ELAPSED] as Number : 0);
    }

    function points(row as Array, schema as Schema) as Number {
        var avg = row[Data.A_AVG] as Number;
        var sport = row[Data.A_SPORT] as Number;
        var session = new SessionSummary(row[Data.A_START] as Number, row[Data.A_TIMER] as Number,
            row[Data.A_ELAPSED] as Number, avg > 0 ? avg : null, (row[Data.A_DISTANCE] as Number).toFloat(),
            sport >= 0 ? sport : null);
        return Classifier.classify(session, maxHr(countsAt(row, schema), schema), schema).points;
    }

    //! The max heart rate on the day of the workout, or 0 when it isn't known.
    function maxHr(at as Number, schema as Schema) as Number {
        try {
            return MaxHr.on(schema, new Time.Moment(at));
        } catch (e) {
            return 0;
        }
    }

    function stepsOn(steps as Array, day as Number) as Number {
        if (steps.size() == 0) {
            return -1;
        }
        // Rounded, so an hour's clock change doesn't move a day.
        var index = (day - (steps[0] as Number) + DAY / 2) / DAY;
        return index >= 0 && index + 1 < steps.size() ? steps[index + 1] as Number : -1;
    }

    //! Whether two midnights name one day, also when the watch has since changed time zone.
    function sameDay(a as Number, b as Number) as Boolean {
        return (a - b).abs() < DAY / 2;
    }

    function manualOn(manual as Array, day as Number) as Number {
        for (var i = 0; i < manual.size(); i++) {
            var entry = manual[i] as Array<Number>;
            if (sameDay(entry[0], day)) {
                return entry[1];
            }
        }
        return 0;
    }

    //! The day in D_*. On a tie the workout is named first, then the manual entry.
    function day(start as Number, acts as Array, steps as Array, manual as Array, schema as Schema) as Array<Number> {
        var count = stepsOn(steps, start);
        var best = Classifier.stepPoints(count, schema);
        var what = best > 0 ? C_STEPS : C_NONE;
        var byHand = manualOn(manual, start);
        if (byHand > 0 && byHand >= best) {
            best = byHand;
            what = C_MANUAL;
        }
        var row = -1;
        for (var i = 0; i < acts.size(); i++) {
            var at = countsAt(acts[i] as Array, schema);
            if (at < start || at >= start + DAY) {
                continue;
            }
            var earned = points(acts[i] as Array, schema);
            if (earned > best || (earned > 0 && earned == best && what != C_WORKOUT)) {
                best = earned;
                what = C_WORKOUT;
                row = i;
            }
        }
        return [best, what, count, row] as Array<Number>;
    }

    //! The seven days from `start`, from what's stored.
    function week(start as Number) as Array<Array<Number> > {
        var rules = schema();
        var acts = Data.list(Data.KEY_ACTS);
        var steps = Data.list(Data.KEY_STEPS);
        var manual = Data.list(Data.KEY_MANUAL);
        var days = [] as Array<Array<Number> >;
        for (var i = 0; i < 7; i++) {
            days.add(day(start + i * DAY, acts, steps, manual, rules));
        }
        return days;
    }

    function total(days as Array<Array<Number> >) as Number {
        var sum = 0;
        for (var i = 0; i < days.size(); i++) {
            sum += days[i][D_POINTS];
        }
        return sum;
    }

    //! Brings the glance's figures up to date. Returns this week's days.
    function update() as Array<Array<Number> > {
        var today = Time.today().value();
        var start = weekStart(today, schema());
        var days = week(start);
        var index = (today - start + DAY / 2) / DAY;
        Data.put(Data.KEY_GLANCE, [start, total(days), days[index][D_POINTS], today] as Array<Application.Storage.ValueType>);
        return days;
    }
}
