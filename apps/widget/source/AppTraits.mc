import Toybox.Background;
import Toybox.Lang;

//! What differs from the glance app, whose source this widget compiles (ROADMAP #052). The glance
//! app's AppTraits says what each value means; its build has that one, this build this one.
(:background)
module AppTraits {

    //! No notifications on these watches: an API 3 widget can't ask for the permission.
    const STEP_ALERTS = false;
    //! 1.4 times the glance app's band (decided 28 Oct), for half as many HR samples, until
    //! #032's report measures the vivoactive 4's own error.
    const BAND_PERCENT = 140;
    //! The vivoactive 4 and 4S keep one HR sample every 2 minutes (DEVICE_SUPPORT.md).
    const HR_SAMPLE_SEC = 120;
    //! The vivoactive 4 draws pickers on white: white text vanished there (seen 28 Oct).
    const PICKER_TEXT = 0x000000;
    //! Its own "OK" and arrows are white on that white too.
    const PICKER_OWN_CONTROLS = true;
    //! No Personal API option (api-heart-rate): sideloads get no phone settings for the key.
    const API_OPTION = false;

    //! Never shows anything; StepAlert journals the tier as "off".
    function notify(body as String, icon as Number) as String {
        return "off";
    }

    function afterWake() as Void {
        Background.exit(null);
    }

    function askGarmin(done as Method) as Void {
    }

    //! No Personal API in the widget: nothing to score.
    function settleApi() as Void {
    }
}
