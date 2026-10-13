import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! PointTally, the device app with the glance (ROADMAP #016, D-032): it rebuilds every finished
//! activity from the watch's own history, from any activity profile, and shows the week.
//!
//! The class is (:background) because the service delegate is reached through it, so the type
//! checker treats every method as reachable from the foreground, the background service *and*
//! the glance. Methods that only ever run in one of those carry the documented typecheck escapes
//! rather than dragging views into a 64 KB scope ("Application Scope Type Checking" in the SDK's
//! Monkey Types guide).
(:background)
class TallyApp extends Application.AppBase {

    public function initialize() {
        AppBase.initialize();
    }

    //! Registering is idempotent and cheap, and has to happen from the foreground.
    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function onStart(state as Dictionary?) as Void {
        try {
            Background.registerForActivityCompletedEvent();
            if (Background.getTemporalEventRegisteredTime() == null) {
                Background.registerForTemporalEvent(new Time.Duration(Rebuild.TEMPORAL_MINUTES * 60));
            }
            // Every 1,000 steps, so a step notification comes as the tier is reached (#043).
            if ((Background has :registerForStepsEvent) && !Background.getStepsEventRegistered()) {
                Background.registerForStepsEvent();
            }
        } catch (e) {
            // Without registration the app is blind, so it's worth recording, not crashing on.
            Journal.problem("REGISTER_FAIL," + Clock.now().value() + "," + e.getErrorMessage());
            Journal.flush();
        }
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        opened();
        var view = new WeekView(0);
        return [view, new WeekDelegate(view)];
    }

    //! Opening the app rebuilds at once (one bounded chunk) instead of waiting for the next
    //! wake, keeps the background's copies of the max HR and the Step alerts setting current,
    //! and prints the new journal lines.
    //! Nothing here may throw: the spike crashed at launch on 19 Sep 2026 inside a Storage write.
    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    private function opened() as Void {
        StepAlert.storeSetting();
        try {
            Rebuild.wake(Rebuild.TRIGGER_OPENED);
        } catch (e) {
            System.println("STOREFAIL," + Clock.now().value() + ",opened");
        }
        try {
            // Answers a background wake wrote over, or a kill left half-written (ROADMAP #029).
            Confirm.reapply();
        } catch (e) {
            System.println("STOREFAIL," + Clock.now().value() + ",reapply");
        }
        storeMaxHr();
        try {
            Journal.printNew();
        } catch (e) {
            System.println("STOREFAIL," + Clock.now().value() + ",print");
        }
    }

    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new TallyGlance()];
    }

    //! The panel the watch draws behind the glance: purple, as the launcher icon's ring (ROADMAP
    //! #040). Connect IQ offers only its eight preset themes here, not a colour of our own.
    public function getGlanceTheme() as AppBase.GlanceTheme {
        return AppBase.GLANCE_THEME_PURPLE;
    }

    (:typecheck(disableGlanceCheck))
    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new TallyService()];
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function onBackgroundData(data as Application.PersistableType) as Void {
        WatchUi.requestUpdate();
    }
}

//! The background scores with whatever max HR the foreground resolved last, if it can't read
//! Properties itself.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
function storeMaxHr() as Void {
    try {
        var maxHr = MaxHr.current(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID));
        if (maxHr > 0) {
            Store.put(Store.KEY_MAX_HR, maxHr);
        }
    } catch (e) {
        System.println("STOREFAIL," + Clock.now().value() + ",maxhr");
    }
}
