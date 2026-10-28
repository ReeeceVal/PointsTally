import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! PointTally Widget (ROADMAP #052): the glance app's rebuild and screens for watches with a
//! widget list and no glances. It starts and opens exactly as the glance app does (Lifecycle);
//! the differences are its front screen and AppTraits.
//!
//! (:background) because the service delegate is reached through it, as TallyApp explains.
(:background)
class WidgetApp extends Application.AppBase {

    public function initialize() {
        AppBase.initialize();
    }

    (:typecheck(disableBackgroundCheck))
    public function onStart(state as Dictionary?) as Void {
        Lifecycle.register();
    }

    (:typecheck(disableBackgroundCheck))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        Lifecycle.opened();
        var view = new WidgetView();
        return [view, new WidgetDelegate()];
    }

    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new TallyService()];
    }

    (:typecheck(disableBackgroundCheck))
    public function onBackgroundData(data as Application.PersistableType) as Void {
        WatchUi.requestUpdate();
    }
}
