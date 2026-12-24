import Toybox.Activity;
import Toybox.Lang;

//! Reads the few fields the app needs straight from the text of Garmin's replies: a 4 KB reply
//! parsed into a Dictionary ran the background out of memory (api-watch-spike).
(:background)
module Reply {

    //! The Data.A_* row of the one activity in an activity-list reply, or null when the list is
    //! empty there. Throws on a reply that is neither, so it's never taken for the list's end.
    function activity(text as String) as Array? {
        var begin = numberAfter(text, "beginTimestamp", 0);
        if (begin == null) {
            if (text.length() <= 8 && text.find("[") != null && text.find("{") == null) {
                return null;
            }
            throw new Lang.InvalidValueException("no activity in reply");
        }
        var timer = numberAfter(text, "duration", 0);
        var elapsed = numberAfter(text, "elapsedDuration", 0);
        var distance = numberAfter(text, "distance", 0);
        var avg = numberAfter(text, "averageHR", 0);
        var type = text.find("\"activityType\":");
        var at = type != null ? type as Number : 0;
        var seconds = timer != null ? timer.toNumber() : 0;
        var total = elapsed != null ? elapsed.toNumber() : seconds;
        return [
            (begin / 1000).toNumber(),
            total > seconds ? total : seconds,
            seconds,
            distance != null ? distance.toNumber() : 0,
            sport(numberAfter(text, "typeId", at), numberAfter(text, "parentTypeId", at)),
            // Garmin's average is a whole number sent as 149.0.
            avg != null && avg > 0 ? (avg + 0.5).toNumber() : -1,
            name(stringAfter(text, "typeKey", at))
        ] as Array;
    }

    //! The sport a speed rule names (PointsConfig), from Garmin's activity type or its parent, so
    //! a treadmill run is a run.
    function sport(type as Double?, parent as Double?) as Number {
        var ids = [type != null ? type.toNumber() : 0, parent != null ? parent.toNumber() : 0] as Array<Number>;
        for (var i = 0; i < 2; i++) {
            if (ids[i] == 1) {
                return Activity.SPORT_RUNNING;
            }
            if (ids[i] == 2) {
                return Activity.SPORT_CYCLING;
            }
            if (ids[i] == 26) {
                return Activity.SPORT_SWIMMING;
            }
        }
        return -1;
    }

    //! "strength_training" as "Strength training".
    function name(key as String?) as String {
        if (key == null || key.length() == 0) {
            return "Workout";
        }
        var out = (key.substring(0, 1) as String).toUpper();
        for (var i = 1; i < key.length(); i++) {
            var c = key.substring(i, i + 1) as String;
            out += c.equals("_") ? " " : c;
        }
        return out;
    }

    //! The steps of each day in `days` ("2026-12-19"), -1 where the reply has none. Throws when
    //! it names none of them, so an answer in another shape is seen, not taken for no steps.
    function steps(text as String, days as Array<String>) as Array<Number> {
        if (text.find("[") == null) {
            throw new Lang.InvalidValueException("no steps in reply");
        }
        var out = [] as Array<Number>;
        for (var i = 0; i < days.size(); i++) {
            out.add(-1);
        }
        var rest = text;
        var found = 0;
        // One object a day, its fields in any order.
        var open = rest.find("{");
        while (open != null) {
            rest = rest.substring(open + 1, rest.length()) as String;
            var close = rest.find("}");
            var day = close != null ? rest.substring(0, close) as String : rest;
            var index = days.indexOf(orEmpty(stringAfter(day, "calendarDate", 0)));
            var count = numberAfter(day, "totalSteps", 0);
            found += index >= 0 ? 1 : 0;
            if (index >= 0 && count != null) {
                out[index] = count.toNumber();
            }
            open = rest.find("{");
        }
        if (found == 0) {
            throw new Lang.InvalidValueException("no known day in reply");
        }
        return out;
    }

    //! The nights in a sleep reply as Nights.N_* rows, those without sleep left out. Each night
    //! names its day before its sleepTimeSeconds, which comes once, and the other figures after
    //! it. Throws on a reply that isn't a list of nights.
    function nights(text as String) as Array {
        var out = [] as Array;
        var rest = text;
        var at = rest.find("\"sleepTimeSeconds\":");
        if (at == null && (text.length() > 8 || text.find("[") == null)) {
            throw new Lang.InvalidValueException("no nights in reply");
        }
        while (at != null) {
            var day = Nights.fromKey(lastString(rest.substring(0, at) as String, "calendarDate"));
            rest = rest.substring(at, rest.length()) as String;
            var own = rest.substring(0, rest.length() < NIGHT_CHARS ? rest.length() : NIGHT_CHARS) as String;
            var slept = numberAfter(own, "sleepTimeSeconds", 0);
            var bed = numberAfter(own, "sleepStartTimestampLocal", 0);
            if (day != null && slept != null && slept > 0 && bed != null) {
                var evening = ((bed / 1000).toLong() % 86400).toNumber();
                out.add([
                    day,
                    evening < 43200 ? evening + 86400 : evening,
                    slept.toNumber() + whole(numberAfter(own, "unmeasurableSleepSeconds", 0)),
                    whole(numberAfter(own, "remSleepSeconds", 0)),
                    whole(numberAfter(own, "deepSleepSeconds", 0))
                ] as Array<Number>);
            }
            rest = rest.substring(10, rest.length()) as String;
            at = rest.find("\"sleepTimeSeconds\":");
        }
        return out;
    }

    //! Past a night's last figure, short of the next night's first (112 saved nights, 24 Dec).
    const NIGHT_CHARS = 700;

    function whole(value as Double?) as Number {
        return value != null ? value.toNumber() : 0;
    }

    //! The string in the last `"field":` of `text`, or null when that one is missing or null.
    function lastString(text as String, field as String) as String? {
        var value = null as String?;
        var at = text.find("\"" + field + "\":");
        while (at != null) {
            text = text.substring(at, text.length()) as String;
            value = stringAfter(text, field, 0);
            text = text.substring(1, text.length()) as String;
            at = text.find("\"" + field + "\":");
        }
        return value;
    }

    function orEmpty(text as String?) as String {
        return text != null ? text : "";
    }

    //! The text after `"field":` from `from` on, spaces skipped, or null without the field.
    function after(text as String, field as String, from as Number) as String? {
        var rest = from > 0 ? text.substring(from, text.length()) as String : text;
        var at = rest.find("\"" + field + "\":");
        if (at == null) {
            return null;
        }
        var start = at + field.length() + 3;
        while (start < rest.length() && (rest.substring(start, start + 1) as String).equals(" ")) {
            start++;
        }
        var end = start + 40 < rest.length() ? start + 40 : rest.length();
        return start < end ? rest.substring(start, end) as String : null;
    }

    //! The number in `"field":`, or null when it's missing or null.
    function numberAfter(text as String, field as String, from as Number) as Double? {
        var value = after(text, field, from);
        if (value == null) {
            return null;
        }
        var end = 0;
        while (end < value.length() && "0123456789.-".find(value.substring(end, end + 1) as String) != null) {
            end++;
        }
        return end > 0 ? (value.substring(0, end) as String).toDouble() : null;
    }

    function stringAfter(text as String, field as String, from as Number) as String? {
        var value = after(text, field, from);
        if (value == null || !(value.substring(0, 1) as String).equals("\"")) {
            return null;
        }
        value = value.substring(1, value.length()) as String;
        var end = value.find("\"");
        return end != null ? value.substring(0, end) : value;
    }
}
