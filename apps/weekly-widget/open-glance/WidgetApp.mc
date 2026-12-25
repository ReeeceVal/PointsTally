import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! The app on watches with 32 KB for both: Garmin is asked when it opens, never in the background.
(:background, :glance)
class WidgetApp extends Application.AppBase {

    //! Whether the app itself is open, not just its glance, which can't load Opening.
    private var _open as Boolean = false;

    public function initialize() {
        AppBase.initialize();
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        _open = true;
        return Opening.first();
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function onSettingsChanged() as Void {
        if (_open) {
            Opening.changed();
        } else {
            WatchUi.requestUpdate();
        }
    }

    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new LightGlance()];
    }
}
