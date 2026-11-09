import Toybox.Lang;
import Toybox.WatchUi;

//! What the screens build shows (ROADMAP #041): the approved screens that CI's Screens check
//! compares. ScreenTour.mc is the engine; catalogue.jungle swaps this file for CatalogueTour.mc.
//!
//! The states start from GlanceDemo's week (Saturday 3 Oct 2026 onwards) on a fixed clock:
//!   midweek   Mon 15:00, the tentative sessions left out: 500 of 600, nothing to check
//!   tocheck   Tue 15:00, without Sunday's soccer: Tuesday's walk and last Monday's to check
//!   goal      Fri 15:00, the whole demo week: past the goal, with ranges and an unknown
//!   stale     midweek, last updated at 15:00 but seen at 22:30
//!   newweek   Sat 10 Oct 09:00, the demo week just ended
(:glance, :standardTour)
module TourList {

    const STATES = ["midweek", "tocheck", "goal", "stale", "newweek"] as Array<String>;
    //! The clock each state is seen at: year, month, day, hour, minute.
    const CLOCKS = [
        [2026, 10, 5, 15, 0],
        [2026, 10, 6, 15, 0],
        [2026, 10, 9, 15, 0],
        [2026, 10, 5, 22, 30],
        [2026, 10, 10, 9, 0]
    ] as Array<Array<Number>>;
    //! Each state's glance summary (Store.W_*), relative to the clock: days back to the week's
    //! start, the days before today's low, high and unknown, today's steps, low, high and
    //! unknown, seconds since the update, then the step tiers.
    const SUMMARIES = [
        [2, 400, 400, 0, 8800, 100, 100, 0, 0, 5000, 50, 10000, 100],
        [3, 300, 300, 0, 4200, 100, 200, 0, 0, 5000, 50, 10000, 100],
        [6, 750, 850, 1, 12300, 0, 0, 0, 0, 5000, 50, 10000, 100],
        [2, 400, 400, 0, 8800, 100, 100, 0, 27000, 5000, 50, 10000, 100],
        [0, 0, 0, 0, -1, 0, 0, 0, 0, 5000, 50, 10000, 100]
    ] as Array<Array<Number>>;

    //! Nothing to set up: every state here has the default goal.
    function glanceSetup(state as Number) as Void {
    }
}

(:standardTour)
module TourSeed {

    const MIDWEEK = 0;
    const TOCHECK = 1;
    const GOAL = 2;
    const STALE = 3;
    const NEWWEEK = 4;
    const DAY = 86400;
    //! [state, screen] in the order they're shown.
    const SCREENS = [
        [MIDWEEK, "week"], [MIDWEEK, "welcome"],
        [TOCHECK, "week"], [TOCHECK, "days"], [TOCHECK, "day"], [TOCHECK, "question"],
        [GOAL, "week"],
        [STALE, "week"],
        [NEWWEEK, "week"]
    ] as Array<[Number, String]>;

    function screens() as Array<[Number, String]> {
        return SCREENS;
    }

    function seed(state as Number) as Void {
        var seedAt = state == STALE ? MIDWEEK : (state == NEWWEEK ? GOAL : state);
        Tour.seedDemo(TourList.CLOCKS[seedAt], TourList.CLOCKS[state], state == MIDWEEK || state == STALE,
            state == TOCHECK, state == NEWWEEK);
    }

    //! Nothing more to report: the Screens check only compares the pictures.
    function afterSeed(state as Number) as Void {
    }

    //! Tuesday's walk.
    function questionStart(data as WeekData) as Number {
        return data.start + 3 * DAY + 18 * 3600;
    }
}
