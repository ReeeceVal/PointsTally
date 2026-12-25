import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! The tour's entry (tools/watches/WatchTour.mc). It registers no wake of the app's own, which would
//! rewrite the tour's figures.
(:background)
class WatchTourApp extends WidgetApp {

    public function initialize() {
        WidgetApp.initialize();
    }

    public function onStart(state as Dictionary?) as Void {
    }

    (:typecheck(disableBackgroundCheck))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        Tour.start();
        return [new Calibration()];
    }
}
