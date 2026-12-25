import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! The app on watches with 32 KB for both: Garmin is asked when it opens, never in the background.
(:background, :glance)
class WidgetApp extends Application.AppBase {

    public function initialize() {
        AppBase.initialize();
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        return Opening.first();
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function onSettingsChanged() as Void {
        Opening.changed();
    }

    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new LightGlance()];
    }
}
