import Toybox.Activity;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;

//! The background half of the app. Every callback that wakes it does the same work, rebuilding
//! any activity the watch has that has no session row yet, so a missed trigger is caught by the
//! next temporal wake rather than lost. The steps event does it only at a new step tier.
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
        AppTraits.afterWake();
    }

    public function onTemporalEvent() as Void {
        Rebuild.wake(Rebuild.TRIGGER_TEMPORAL);
        AppTraits.afterWake();
    }

    //! Fired at every 1,000 steps. Usually stops at once; at a new step tier it runs a full wake,
    //! which shows the step notification (ROADMAP #043).
    public function onSteps() as Void {
        StepAlert.onSteps();
        Background.exit(null);
    }
}
