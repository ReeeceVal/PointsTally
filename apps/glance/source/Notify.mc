import Toybox.Lang;
import Toybox.Notifications;

//! Showing an alert, for the apps that have notifications: the glance app and the API build
//! (api-watch-spike), whose AppTraits both call it. The widget's build leaves it out by the
//! (:glance_only) annotation: naming Toybox.Notifications needs the Notifications permission,
//! which a widget for API 3 watches can't ask for, and the icons are this app's resources.
(:background, :glance_only)
module Notify {

    //! Every alert's title (ROADMAP recap-wording): the app's name, as the watch shows it.
    const TITLE = "PointTally";

    //! Shows an alert: "sent", or "fail" when the watch refuses or lacks the API (below Connect
    //! IQ 5.1).
    //!
    //! The message goes in the body: the vivoactive 5 never shows a notification's subtitle
    //! (tested 7 Nov), and keeps the body's line break. The subtitle carries only the first
    //! line: a watch that shows it instead of the body still gets the headline, and one that
    //! shows both repeats a line rather than the whole message. Only the vivoactive 5 is tested.
    function notify(body as String, icon as Number) as String {
        if (!(Toybox has :Notifications)) {
            return "fail";
        }
        try {
            send(body, iconFor(icon));
            return "sent";
        } catch (e) {
            // Icons are proven only on the vivoactive 5, and an alert is marked before it's
            // shown, so a watch that refuses one still gets the message, under the app's icon.
            // Journalled, because the alert itself still counts as sent.
            Journal.problem("NOTIFY_FAIL," + Clock.now().value() + ",icon," + e.getErrorMessage());
        }
        try {
            send(body, null);
            return "sent";
        } catch (e) {
            return "fail";
        }
    }

    //! No actions (tap opens the app, swipe dismisses). A new alert replaces an unread one.
    function send(body as String, icon as ResourceId?) as Void {
        var options = {:body => body, :dismissPrevious => true} as Notifications.ShowNotificationOptions;
        if (icon != null) {
            options[:icon] = icon;
        }
        Notifications.showNotification(TITLE, body.substring(0, body.find("\n")) as String, options);
    }

    //! The picture for each StepAlert.ICON_* (drawn by tools/alert_icons.py), in that order.
    function iconFor(icon as Number) as ResourceId {
        return ([
            Rez.Drawables.AlertSteps,
            Rez.Drawables.AlertWorkout,
            Rez.Drawables.AlertNudge,
            Rez.Drawables.AlertGoal,
            Rez.Drawables.AlertRecapMet,
            Rez.Drawables.AlertRecapMissed
        ] as Array<ResourceId>)[icon];
    }
}
