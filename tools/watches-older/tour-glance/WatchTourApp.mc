import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

(:background, :glance)
class WatchTourApp extends TourBase {

    public function initialize() {
        TourBase.initialize();
    }

    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new TourGlance()];
    }
}
