import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! What the app does as it starts, in every process: the watch calls onStart in the glance and
//! the background service too, not only the app. So this module is (:background, :glance), and
//! the app classes' onStart keeps the type checker on, so it can't call code a process lacks.
//! On 29 Oct the call into Lifecycle (foreground only) crashed every glance and background start
//! with "Failed invoking <symbol>", which blanked the glance.
(:background, :glance)
module Registration {

    //! Minutes between wakes normally (Rebuild.JOB_MINUTES while a rebuild is pending).
    const TEMPORAL_MINUTES = 60;

    //! Registering is idempotent and cheap.
    function register() as Void {
        try {
            Background.registerForActivityCompletedEvent();
            if (Background.getTemporalEventRegisteredTime() == null) {
                Background.registerForTemporalEvent(new Time.Duration(TEMPORAL_MINUTES * 60));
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
}

//! What the app does as it opens, kept out of TallyApp so the widget built from the same source
//! (ROADMAP #052), which has its own app class, does exactly the same. Foreground only.
module Lifecycle {

    //! Opening the app rebuilds at once (one bounded chunk) instead of waiting for the next
    //! wake, keeps the background's copies of the max HR and the Step alerts setting current,
    //! and prints the new journal lines.
    //! Nothing here may throw: the spike crashed at launch on 19 Sep 2026 inside a Storage write.
    function opened() as Void {
        // First, so the rebuild below already scores with values the watch menu could set:
        // an old max HR override or birth year into its switch and box (ROADMAP
        // settings-switches), then anything out of the menu's range.
        Switches.migrate(thisYear());
        snapSettings();
        StepAlert.storeSetting();
        // A max HR or birth date changed while the app was closed (ROADMAP #036). Before the
        // wake, so a goal it reaches is marked silently, not alerted later.
        Rescore.apply();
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

    //! Phone settings changed while the app is open (ROADMAP phone-settings): what the watch
    //! menu does after a change, then the screen on show reloads, since the views keep the goal
    //! they loaded. Nothing here may throw.
    function settingsChanged() as Void {
        snapSettings();
        StepAlert.storeSetting();
        storeMaxHr();
        Rescore.apply();
        try {
            if (WatchUi has :getCurrentView) {
                var view = WatchUi.getCurrentView()[0];
                if (view instanceof WeekView) {
                    view.show(view.data.age);
                } else if (view instanceof SettingsMenu) {
                    view.refresh();
                } else if (view instanceof DayView) {
                    view.onShow();
                } else if (view instanceof QuestionView) {
                    view.reload();
                }
            }
        } catch (e) {
            System.println("STOREFAIL," + Clock.now().value() + ",settings");
        }
    }
}

//! The background scores with whatever max HR the foreground resolved last, if it can't read
//! Properties itself.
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
