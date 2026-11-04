import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;

// The goal-reached burst (ROADMAP #040) plays once per week: the first open at or past the
// goal, never for a past week, never again that week.

(:test)
function celebrate_playsOncePerWeek(logger as Logger) as Boolean {
    var week = 1759536000;
    Storage.deleteValue(Store.KEY_CELEBRATED);
    Test.assertEqual(Celebrate.played(), 0);
    Test.assert(Celebrate.shouldPlay(0, 600, 600, week, Celebrate.played()));
    Test.assert(Celebrate.shouldPlay(0, 750, 600, week, Celebrate.played()));
    Celebrate.mark(week);
    Test.assertEqual(Celebrate.played(), week);
    // A second open the same week doesn't play it again; the next week can.
    Test.assert(!Celebrate.shouldPlay(0, 750, 600, week, Celebrate.played()));
    Test.assert(Celebrate.shouldPlay(0, 600, 600, week + 7 * 86400, Celebrate.played()));
    Storage.deleteValue(Store.KEY_CELEBRATED);
    return true;
}

(:test)
function celebrate_notBelowTheGoalNorForPastWeeks(logger as Logger) as Boolean {
    var week = 1759536000;
    Test.assert(!Celebrate.shouldPlay(0, 550, 600, week, 0));
    Test.assert(!Celebrate.shouldPlay(1, 900, 600, week, 0));
    Test.assert(!Celebrate.shouldPlay(0, 0, 0, week, 0));
    return false;
}
