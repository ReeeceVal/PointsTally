import Toybox.ActivityMonitor;
import Toybox.Lang;

//! The watch's own step counts, which are ahead of Garmin's until the phone syncs (weekly-alerts):
//! today's, and those of the days its history holds, about a week.
(:background)
module Live {

    //! Tests and the tour only: today's steps, yesterday's and so on, instead of the watch's.
    var stepsForTest as Array<Number>? = null;

    //! [day, steps] per day the watch has, today first.
    function days(today as Number) as Array<Array<Number> > {
        var out = [] as Array<Array<Number> >;
        var fake = stepsForTest;
        if (fake != null) {
            for (var i = 0; i < fake.size(); i++) {
                out.add([today - i * Tally.DAY, fake[i]] as Array<Number>);
            }
            return out;
        }
        out.add([today, now()] as Array<Number>);
        var history = ActivityMonitor.getHistory() as Array<ActivityMonitor.History>?;
        for (var i = 0; history != null && i < history.size(); i++) {
            var start = history[i].startOfDay;
            var steps = history[i].steps;
            if (start != null && steps != null) {
                out.add([start.value(), steps] as Array<Number>);
            }
        }
        return out;
    }

    //! Today's steps so far, or -1.
    function now() as Number {
        var fake = stepsForTest;
        if (fake != null) {
            return fake[0];
        }
        var steps = ActivityMonitor.getInfo().steps;
        return steps != null ? steps : -1;
    }

    //! The steps `days` has for `day`, or -1.
    function on(days as Array<Array<Number> >, day as Number) as Number {
        for (var i = 0; i < days.size(); i++) {
            if (Tally.sameDay(days[i][0], day)) {
                return days[i][1];
            }
        }
        return -1;
    }
}
