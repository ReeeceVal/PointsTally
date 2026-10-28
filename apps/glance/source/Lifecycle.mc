import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;

//! What the app does as it starts and opens, kept out of TallyApp so the widget built from the
//! same source (ROADMAP #052), which has its own app class, does exactly the same.
module Lifecycle {

    //! Registering is idempotent and cheap, and has to happen from the foreground.
    function register() as Void {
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

    //! Opening the app rebuilds at once (one bounded chunk) instead of waiting for the next
    //! wake, keeps the background's copies of the max HR and the Step alerts setting current,
    //! and prints the new journal lines.
    //! Nothing here may throw: the spike crashed at launch on 19 Sep 2026 inside a Storage write.
    function opened() as Void {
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
