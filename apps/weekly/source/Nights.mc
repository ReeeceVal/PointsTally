import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! The nights Garmin has (weekly-app), as the few figures a score needs: this week and last,
//! and the five weeks before them for the bedtime target. Days are whole numbers since 1970, named
//! as Garmin does by the day of waking, so clock changes don't move them.
(:background)
module Nights {

    //! N_* rows, oldest first; a day without one has no sleep at Garmin, or not yet.
    const KEY_ROWS = "nights";
    //! [first, last] day asked for, with none left out between them.
    const KEY_COVER = "nightcover";
    //! When the nights were last known to be up to date.
    const KEY_ASKED = "nightasked";
    //! [week, its goal, the week before's goal]: a new goal leaves last week's alone.
    const KEY_GOALS = "nightgoals";

    enum {
        N_DAY,
        N_BED,      // seconds from the midnight before the evening, so 00:30 is 24.5 h
        N_SLEEP,    // seconds, the unmeasurable ones included, naps not
        N_REM,
        N_DEEP
    }

    //! The hour until which the background keeps asking for last night: a sync in the small hours
    //! can bring half of it.
    const REVISED_UNTIL = 12;

    //! How many days before a week its bedtime target is worked out from.
    const TARGET_DAYS = 35;

    function today() as Number {
        var info = Gregorian.info(new Time.Moment(Time.today().value() + 43200), Time.FORMAT_SHORT);
        return number(info.year as Number, info.month as Number, info.day as Number);
    }

    function number(year as Number, month as Number, day as Number) as Number {
        // Gregorian.moment reads its fields as UTC.
        return Gregorian.moment({:year => year, :month => month, :day => day, :hour => 0, :minute => 0, :second => 0}).value() / 86400;
    }

    //! The day named "2026-12-19", or null when it isn't one.
    function fromKey(key as String?) as Number? {
        if (key == null || key.length() < 10) {
            return null;
        }
        var year = (key.substring(0, 4) as String).toNumber();
        var month = (key.substring(5, 7) as String).toNumber();
        var day = (key.substring(8, 10) as String).toNumber();
        return year != null && month != null && day != null ? number(year, month, day) : null;
    }

    function key(day as Number) as String {
        var info = Gregorian.utcInfo(new Time.Moment(day * 86400), Time.FORMAT_SHORT);
        return info.year.format("%04d") + "-" + (info.month as Number).format("%02d") + "-" + info.day.format("%02d");
    }

    //! The Saturday that starts the week holding `day`. Day 2, 3 January 1970, was one.
    function week(day as Number) as Number {
        return day - (day - 2) % 7;
    }

    //! The first day last week's target needs.
    function needFrom(today as Number) as Number {
        return week(today) - 7 - TARGET_DAYS;
    }

    //! Where the open app starts asking: the last 7 days, since Garmin can still change those,
    //! further back after a gap, or everything the first time.
    function askFrom(cover as Array, today as Number) as Number {
        var need = needFrom(today);
        if (cover.size() < 2 || (cover[0] as Number) > need || (cover[1] as Number) < need) {
            return need;
        }
        var last = (cover[1] as Number) - 1;
        return last < today - 6 ? last : today - 6;
    }

    //! The next day from `from` on that the background asks for: one never asked for, or last
    //! night or the one before while Garmin has no sleep for it, and with `revise` last night again. Null when there's none, or before
    //! the open app has fetched the first weeks.
    function nextMissing(rows as Array, cover as Array, from as Number, today as Number, revise as Boolean) as Number? {
        if (cover.size() < 2) {
            return null;
        }
        for (var day = from > today - 6 ? from : today - 6; day <= today; day++) {
            if ((day == today && revise) || (on(rows, day) == null && (day > (cover[1] as Number) || day >= today - 1))) {
                return day;
            }
        }
        return null;
    }

    function on(rows as Array, day as Number) as Array<Number>? {
        for (var i = rows.size() - 1; i >= 0; i--) {
            var row = rows[i] as Array<Number>;
            if (row[N_DAY] == day) {
                return row;
            }
        }
        return null;
    }

    //! `cover` after the days `a` to `b` came.
    function covered(cover as Array, a as Number, b as Number, need as Number) as Array<Number> {
        if (cover.size() < 2 || (a == need && (cover[0] as Number) > need) || (cover[1] as Number) < need) {
            return [a, b] as Array<Number>;
        }
        var last = cover[1] as Number;
        return [cover[0] as Number, a <= last + 1 && b > last ? b : last] as Array<Number>;
    }

    //! `rows` with the days `a` to `b` as Garmin has them now, none from before `from`.
    function merged(rows as Array, fresh as Array, a as Number, b as Number, from as Number) as Array {
        var out = [] as Array;
        for (var pass = 0; pass < 2; pass++) {
            var source = pass == 0 ? rows : fresh;
            for (var i = 0; i < source.size(); i++) {
                var row = source[i] as Array<Number>;
                var day = row[N_DAY];
                var inside = day >= a && day <= b;
                if (day < from || inside != (pass == 1) || (pass == 1 && on(out, day) != null)) {
                    continue;
                }
                var at = out.size();
                out.add(row);
                while (at > 0 && (out[at - 1] as Array<Number>)[N_DAY] > day) {
                    out[at] = out[at - 1];
                    at--;
                }
                out[at] = row;
            }
        }
        return out;
    }

    //! Stores what Garmin gave for the days `a` to `b`. Returns whether that changed anything.
    function save(fresh as Array, a as Number, b as Number, today as Number) as Boolean {
        var need = needFrom(today);
        var old = Data.list(KEY_ROWS);
        var before = old.toString();
        var rows = merged(old, fresh, a, b, need);
        if (Data.put(KEY_ROWS, rows as Array<Application.Storage.ValueType>)) {
            Data.put(KEY_COVER, covered(Data.list(KEY_COVER), a, b, need) as Array<Application.Storage.ValueType>);
        }
        return !before.equals(rows.toString());
    }

    function goals(stored as Array, week as Number, goal as Number) as Array<Number> {
        var last = goal;
        if (stored.size() == 3) {
            if (stored[0] == week) {
                last = stored[2] as Number;
            } else if (stored[0] == week - 7) {
                last = stored[1] as Number;
            }
        }
        return [week, goal, last] as Array<Number>;
    }

    //! [this week, its goal, last week's goal], kept as the goal is now. Every wake does this, so
    //! a goal changed on a Saturday still leaves the week before its own. Without a goal
    //! nothing is kept, or the 0 would be last week's goal once there's one again.
    function keepGoals(today as Number) as Array<Number> {
        var stored = Data.list(KEY_GOALS);
        var now = goals(stored, week(today), Data.sleepGoal());
        if (Data.sleepGoal() > 0 && (stored.size() != 3 || stored[0] != now[0] || stored[1] != now[1])) {
            Data.put(KEY_GOALS, now as Array<Application.Storage.ValueType>);
        }
        return now;
    }
}
