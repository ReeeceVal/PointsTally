import Toybox.Background;
import Toybox.Lang;
import Toybox.System;

//! The background wake: one sync, as Weekly Points'.
(:background)
class WidgetService extends System.ServiceDelegate {

    private var _sync as Sync? = null;

    public function initialize() {
        ServiceDelegate.initialize();
    }

    public function onTemporalEvent() as Void {
        var sync = new Sync(null);
        _sync = sync;
        try {
            sync.begin();
        } catch (e) {
            Data.log("SYNCFAIL," + e.getErrorMessage());
            Background.exit(null);
        }
    }
}
