import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! The app on watches with 32 KB for the glance and 64 KB for the background (weekly-widget).
(:background, :glance)
class WidgetApp extends Application.AppBase {

    public function initialize() {
        AppBase.initialize();
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        // Here, not in onStart, which the glance runs too.
        if (Background.getTemporalEventRegisteredTime() == null) {
            Background.registerForTemporalEvent(new Time.Duration(30 * 60));
        }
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

    (:typecheck(disableGlanceCheck))
    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new WidgetService()];
    }
}
