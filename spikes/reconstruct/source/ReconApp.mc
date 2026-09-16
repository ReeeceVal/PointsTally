import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! Throwaway spike app (ROADMAP #027). It records nothing and shows almost nothing: its job is
//! to rebuild each finished activity from the watch's own history, score it with the field's
//! Classifier, and log both next to the field's SESSION line for comparison on the PC.
//!
//! The class is (:background) because the service delegate is reached through it, which means
//! the type checker treats every method as reachable from the foreground, the background service
//! *and* the glance. The methods that only ever run in one of those carry the documented
//! typecheck escapes rather than dragging views into a 64 KB scope: see "Application Scope Type
//! Checking" in the SDK's Monkey Types guide.
(:background)
class ReconApp extends Application.AppBase {

    //! The catch-up and probe interval (Q3, Q7). Temporal events fire at most every 5 minutes;
    //! 60 minutes is well inside the roughly 4 hours of heart-rate history the forum reports.
    public static const TEMPORAL_MINUTES = 60;

    public function initialize() {
        AppBase.initialize();
    }

    //! Registering is idempotent and cheap, and has to happen from the foreground.
    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function onStart(state as Dictionary?) as Void {
        registerEvents();
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    private function registerEvents() as Void {
        try {
            Background.registerForActivityCompletedEvent();
            if (Background.getTemporalEventRegisteredTime() == null) {
                Background.registerForTemporalEvent(new Time.Duration(TEMPORAL_MINUTES * 60));
            }
            SpikeLog.line("REGISTER," + Time.now().value() + "," + TEMPORAL_MINUTES);
        } catch (e) {
            // Worth knowing about rather than crashing: without registration the spike is blind.
            SpikeLog.line("REGISTER_FAIL," + Time.now().value() + "," + e.getErrorMessage());
        }
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        var view = new ReconMenu();
        return [view, new ReconMenuDelegate(view)];
    }

    //! Q9: the glance draws only what Storage already holds, so no rule code loads here.
    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new ReconGlance()];
    }

    (:typecheck(disableGlanceCheck))
    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new ReconService()];
    }

    //! The background service wrote something; nothing to redraw unless the app is open.
    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function onBackgroundData(data as Application.PersistableType) as Void {
        WatchUi.requestUpdate();
    }
}
