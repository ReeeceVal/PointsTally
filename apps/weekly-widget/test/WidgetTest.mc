import Toybox.Lang;
import Toybox.Test;

// Tests for the older watches' own code (weekly-widget). This build also runs the rules' tests
// (shared/test) and Weekly Points' (apps/weekly/test/WeeklyTest.mc).

(:test)
function asking_everyHalfHourAndSoonerAfterAMiss(logger as Logger) as Boolean {
    var now = 1798000000;
    return Asking.due(0, 0, now) && !Asking.due(now - 119, 0, now) && Asking.due(now - 120, 0, now)
        && !Asking.due(0, now - 1799, now) && Asking.due(now - 1800, now - 1800, now) && Asking.due(now + 60, now + 60, now);
}
