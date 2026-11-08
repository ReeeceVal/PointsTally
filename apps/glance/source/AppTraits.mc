import Toybox.Lang;
import Toybox.Notifications;

//! What differs between this app and the widget built from the same source (ROADMAP #052).
//! The widget has its own AppTraits; its build leaves this one out by the (:glance_only)
//! annotation, as it does TallyApp and TallyGlance.
(:background, :glance_only)
module AppTraits {

    //! Step notifications (#043): the toggle in Settings, and the notification itself.
    const STEP_ALERTS = true;
    //! The rebuilt HR band (D-036) as a percentage of PointsConfig's, which was measured on this
    //! app's watches.
    const BAND_PERCENT = 100;
    //! Seconds between the watch's HR history samples: every watch this app is built for keeps
    //! one a minute (DEVICE_SUPPORT.md). The rebuild's coverage test counts against it.
    const HR_SAMPLE_SEC = 60;
    //! The text colour of a setting's picker. The watch draws the picker's own background:
    //! black on this app's watches, so white text.
    const PICKER_TEXT = 0xFFFFFF;
    //! Whether the picker gets an "OK" and arrows of ours in PICKER_TEXT; the watch's own read
    //! fine here.
    const PICKER_OWN_CONTROLS = false;

    //! Every alert's title (ROADMAP recap-wording): the app's name, as the watch shows it.
    const TITLE = "PointTally";

    //! Shows an alert: "sent", or "fail" when the watch refuses or lacks the API (below Connect
    //! IQ 5.1). It lives here because naming Toybox.Notifications needs the Notifications
    //! permission, which a widget for API 3 watches can't ask for, and the icons are this app's
    //! resources, which the widget's build doesn't have.
    //!
    //! The message goes in the body: the vivoactive 5 never shows a notification's subtitle
    //! (tested 7 Nov), and keeps the body's line break. The subtitle carries the message too,
    //! for any other watch that shows it in place of the body; only the vivoactive 5 is tested.
    function notify(body as String, icon as String) as String {
        if (!(Toybox has :Notifications)) {
            return "fail";
        }
        try {
            // No actions (tap opens the app, swipe dismisses). A new alert replaces an unread one.
            Notifications.showNotification(TITLE, body, {
                :body => body,
                :icon => iconFor(icon),
                :dismissPrevious => true
            });
            return "sent";
        } catch (e) {
            // Icons are proven only on the vivoactive 5, and an alert is marked before it's
            // shown, so a watch that refuses one still gets the message, under the app's icon.
        }
        try {
            Notifications.showNotification(TITLE, body, {:body => body, :dismissPrevious => true});
            return "sent";
        } catch (e) {
            return "fail";
        }
    }

    //! The picture for each kind of alert (drawn by tools/alert_icons.py).
    function iconFor(icon as String) as ResourceId {
        if (icon.equals("steps")) {
            return Rez.Drawables.AlertSteps;
        } else if (icon.equals("workout")) {
            return Rez.Drawables.AlertWorkout;
        } else if (icon.equals("goal")) {
            return Rez.Drawables.AlertGoal;
        } else if (icon.equals("recapmet")) {
            return Rez.Drawables.AlertRecapMet;
        } else if (icon.equals("recapmissed")) {
            return Rez.Drawables.AlertRecapMissed;
        }
        return Rez.Drawables.AlertNudge;
    }
}
