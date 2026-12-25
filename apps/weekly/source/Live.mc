import Toybox.ActivityMonitor;
import Toybox.Lang;

//! The watch's own step counts, which are ahead of Garmin's until the phone syncs (weekly-alerts).
//! Only today's and yesterday's are used: by then Garmin has the rest.
(:background)
module Live {

    //! Tests and the tour only: [today's steps, yesterday's] instead of the watch's.
    var stepsForTest as Array<Number>? = null;

    //! The steps the watch counted on `day`, or -1 when it isn't today or yesterday, or the
    //! watch doesn't say.
    function stepsOn(day as Number, today as Number) as Number {
        var isToday = Tally.sameDay(day, today);
        if (!isToday && !Tally.sameDay(day, today - Tally.DAY)) {
            return -1;
        }
        var fake = stepsForTest;
        if (fake != null) {
            return fake[isToday ? 0 : 1];
        }
        if (isToday) {
            var now = ActivityMonitor.getInfo().steps;
            return now != null ? now : -1;
        }
        // Newest first, so yesterday's is the first or, just after midnight, not there yet.
        var history = ActivityMonitor.getHistory();
        for (var i = 0; i < history.size() && i < 2; i++) {
            var start = history[i].startOfDay;
            var steps = history[i].steps;
            if (start != null && steps != null && Tally.sameDay(start.value(), day)) {
                return steps;
            }
        }
        return -1;
    }
}
