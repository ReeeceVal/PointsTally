import Toybox.Lang;
import Toybox.Notifications;

//! What differs between this app and the widget built from the same source (ROADMAP #052).
//! The widget has its own AppTraits; its build leaves this one out by the (:glance_only)
//! annotation, as it does TallyApp and TallyGlance.
(:background, :glance_only)
module AppTraits {

    //! Step notifications (#043): the toggle in Settings, and the notification itself.
    const STEP_ALERTS = true;

    //! Shows a step notification: "sent", or "fail" when the watch refuses or lacks the API
    //! (below Connect IQ 5.1). It lives here because naming Toybox.Notifications needs the
    //! Notifications permission, which a widget for API 3 watches can't ask for.
    function notify(title as String, subtitle as String) as String {
        if (!(Toybox has :Notifications)) {
            return "fail";
        }
        try {
            // No icon (the app's is used) and no actions (tap opens the app, swipe dismisses).
            // The 10,000 alert replaces the 5,000 one.
            Notifications.showNotification(title, subtitle, {:dismissPrevious => true});
            return "sent";
        } catch (e) {
            return "fail";
        }
    }
}
