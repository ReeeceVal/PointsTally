import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! The app on watches with 32 KB for the background and no glances: Garmin is asked when it opens.
class WidgetApp extends Application.AppBase {

    public function initialize() {
        AppBase.initialize();
    }

    public function getInitialView() as [Views] or [Views, InputDelegates] {
        return Opening.first();
    }

    public function onSettingsChanged() as Void {
        Opening.changed();
    }
}
