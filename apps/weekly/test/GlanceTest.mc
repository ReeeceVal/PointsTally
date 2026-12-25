import Toybox.Lang;
import Toybox.Test;

// Tests for the glance and alerts, which the older watches' build (apps/weekly-widget) leaves out.

(:test)
function alert_namesWhatEarnedThePoints(logger as Logger) as Boolean {
    var before = [[0, 0, -1, -1], [50, Tally.C_STEPS, 5100, -1]] as Array<Array<Number> >;
    var workout = [[0, 0, -1, -1], [200, Tally.C_WORKOUT, 5100, 0]] as Array<Array<Number> >;
    var steps = [[0, 0, -1, -1], [100, Tally.C_STEPS, 10020, -1]] as Array<Array<Number> >;
    var acts = [workoutOn(0, 150)] as Array;
    return "+150 points\nStrength training, 45 min".equals(Alert.earned(before, workout, acts))
        && "+50 points\n10020 steps".equals(Alert.earned(before, steps, acts))
        && Alert.earned(before, before, acts) == null;
}

(:test)
function glance_aNewWeekStartsAtZero(logger as Logger) as Boolean {
    var stored = [0, 450, 100, 5 * 86400] as Array;
    var today = WeeklyGlance.figures(stored, 5 * 86400);
    var tomorrow = WeeklyGlance.figures(stored, 6 * 86400);
    return today[0] == 450 && today[1] == 100 && tomorrow[0] == 450 && tomorrow[1] == 0
        && WeeklyGlance.figures(stored, 7 * 86400)[0] == 0 && WeeklyGlance.figures([] as Array, 0)[0] == 0;
}

(:test)
function glance_sleepEndsWithItsWeek(logger as Logger) as Boolean {
    var week = 1000 * 86400;
    var stored = [week, 289] as Array;
    return WeeklyGlance.sleep(stored, week + 6 * 86400) == 289 && WeeklyGlance.sleep(stored, week + 7 * 86400) == 0
        && WeeklyGlance.sleep([] as Array, week) == 0;
}

(:test)
function glance_lateIsShort(logger as Logger) as Boolean {
    return Age.late(24 * 3600 - 1) == null && "24h".equals(Age.late(24 * 3600))
        && "99h".equals(Age.late(100 * 3600 - 1)) && "5d".equals(Age.late(120 * 3600));
}

(:test)
function glance_mixGoesFromOneColourToTheOther(logger as Logger) as Boolean {
    return WeeklyGlance.mix(0x9050E8, 0xC48CFF, 0) == 0x9050E8 && WeeklyGlance.mix(0x000000, 0x804020, 128) == 0x402010
        && WeeklyGlance.mix(0x804020, 0x000000, 128) == 0x402010;
}

// The glance's room on real watches: [height, the FONT_TINY height, the FONT_XTINY height].

(:test)
function glance_rowsFitTheirHeight(logger as Logger) as Boolean {
    // Large letters with bars, small ones with bars, then small ones alone.
    return GlanceRows.fits(141, 43, 11, 20) && !GlanceRows.fits(63, 30, 5, 17) && GlanceRows.fits(63, 19, 5, 17)
        && !GlanceRows.fits(50, 30, 4, 17);
}
