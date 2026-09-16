import Toybox.Activity;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;

//! The background half of the spike. Both callbacks do the same work — reconstruct any activity
//! the watch has that we haven't processed — so a missed trigger is caught by the next hourly
//! wake rather than lost (ROADMAP #027 Q7).
//!
//! Everything reachable from here is (:background), including the generated copies of the rule
//! files in gen/shared (tools/spike_shared.py).
(:background)
class ReconService extends System.ServiceDelegate {

    public function initialize() {
        ServiceDelegate.initialize();
    }

    //! Fired when any activity is completed, from any activity profile, with no data field
    //! involved. That is the whole premise of the glance app in D-028.
    public function onActivityCompleted(
            activity as { :sport as Activity.Sport, :subSport as Activity.SubSport }) as Void {
        var sport = activity[:sport];
        var subSport = activity[:subSport];
        Reconstruct.onActivityCompleted(sport, subSport);
        finish();
    }

    public function onTemporalEvent() as Void {
        Reconstruct.onTemporalEvent();
        finish();
    }

    //! The buffered log lines are written once, at the end of the wake, and the task exits
    //! rather than waiting to be killed at 30 s.
    private function finish() as Void {
        SpikeLog.flush();
        Background.exit(null);
    }
}
