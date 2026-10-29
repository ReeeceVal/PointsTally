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

    //! The front screen, so a background wake's new week reaches it.
    private var _view as WidgetView? = null;

    public function initialize() {
        AppBase.initialize();
    }

    //! Runs in the background process too, so it stays type-checked there (Registration).
    public function onStart(state as Dictionary?) as Void {
        Registration.register();
    }

    (:typecheck(disableBackgroundCheck))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        // Only before the first wake has stored a week (just installed), so the front screen
        // doesn't wait an hour to show one.
        if (Store.week() == null) {
            Lifecycle.opened();
        } else {
            // The rest of the opening work waits for a tap, but answers a background wake wrote
            // over are put back now, or the front screen counts them as unchecked again.
            try {
                Confirm.reapply();
            } catch (e) {
                System.println("STOREFAIL," + Clock.now().value() + ",reapply");
            }
        }
        var view = new WidgetView();
        _view = view;
        return [view, new WidgetDelegate()];
    }

    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new TallyService()];
    }

    (:typecheck(disableBackgroundCheck))
    public function onBackgroundData(data as Application.PersistableType) as Void {
        // The front screen reads its week once, so a wake's new session needs a fresh one.
        var view = _view;
        if (view != null) {
            view.show(0);
        }
        WatchUi.requestUpdate();
    }
}
