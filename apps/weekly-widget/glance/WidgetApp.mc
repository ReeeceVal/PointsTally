import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! The app on watches with a glance list (weekly-widget): Weekly Points' own glance.
(:background, :glance)
class WidgetApp extends WidgetBase {

    public function initialize() {
        WidgetBase.initialize();
    }

    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new WeeklyGlance()];
    }
}
