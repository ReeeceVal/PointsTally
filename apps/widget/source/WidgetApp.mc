import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! PointTally Widget (ROADMAP #052): the glance app's rebuild and screens for watches with a
//! widget list and no glances. It starts as the glance app does (Lifecycle); the differences
//! are its front screen, AppTraits, and when it does the opening work.
//!
//! The watch starts a widget every time it's swiped to in the widget list, so the opening
//! rebuild (Lifecycle.opened) waits for a tap into the week view (WidgetDelegate) rather than
//! running on every swipe past. The front screen reads what the background wakes store.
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
        // Only before the first wake has stored a week (just installed), so the front screen
        // doesn't wait an hour to show one.
        if (Store.week() == null) {
            Lifecycle.opened();
        }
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
