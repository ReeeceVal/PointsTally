import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! The tour's entry for Weekly Points (WatchTour.mc says what the tour is).
(:background, :glance)
class WatchTourApp extends WeeklyApp {

    public function initialize() {
        WeeklyApp.initialize();
    }

    //! No background registration: a wake mid-tour would rewrite the figures.
    public function onStart(state as Dictionary?) as Void {
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        Tour.start();
        return [new Calibration()];
    }

    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new TourGlance()];
    }
}

//! No screens of its own: every one of Weekly Points' is in Tour.SCREENS.
module Extra {

    const PUSH_MENUS = false;
    const SCREENS = [] as Array<[Number, String]>;

    function view(name as String, week as WeekScreen) as WatchUi.Views {
        return week;
    }
}
