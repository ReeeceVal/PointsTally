import Toybox.Lang;

//! Weekly Points' Estimate, which these watches do without (weekly-widget): a workout counts once
//! Garmin has it. Its code and heart-rate walk are for the alerts, which they can't show, and the
//! light kinds have no wake to run it in.
(:background)
module Estimate {

    const KEY_ROWS = "estimates";
    const E_POINTS = Data.A_NAME + 1;

    function pending(acts as Array) as Array {
        return [] as Array;
    }

    function settle(acts as Array, complete as Boolean, now as Number) as Void {
    }
}
