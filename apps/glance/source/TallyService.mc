import Toybox.Activity;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;

//! The background half of the app. Both callbacks do the same work, rebuilding any activity the
//! watch has that has no session row yet, so a missed trigger is caught by the next temporal
//! wake rather than lost.
//!
//! Everything reachable from here is (:background), including the generated copies of the rule
//! files in gen/shared (tools/gen_shared.py).
(:background)
class TallyService extends System.ServiceDelegate {

    public function initialize() {
        ServiceDelegate.initialize();
    }

    //! Fired when any activity is completed, from any activity profile, with no data field
    //! involved (D-032). Measured on the VA5: 3-4 s after the activity is saved.
    public function onActivityCompleted(
            activity as { :sport as Activity.Sport, :subSport as Activity.SubSport }) as Void {
        Rebuild.onActivityCompleted(activity[:sport], activity[:subSport]);
        Background.exit(null);
    }

    public function onTemporalEvent() as Void {
        Rebuild.wake(Rebuild.TRIGGER_TEMPORAL);
        Background.exit(null);
    }
}
