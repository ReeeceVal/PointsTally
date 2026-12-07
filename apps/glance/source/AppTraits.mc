import Toybox.Background;
import Toybox.Lang;

//! What differs between this app and the apps built from the same source: the widget
//! (ROADMAP #052) and the API build (api-watch-spike). Each has its own AppTraits; the widget's
//! build leaves this one out by the (:glance_only) annotation, the API build by
//! (:glance_traits), as each leaves out what it replaces.
(:background, :glance_only, :glance_traits)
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
    //! Whether a tentative session is settled by the yes/no heart-rate questions (#029). The API
    //! build waits for the exact average instead and asks nothing.
    const HR_QUESTIONS = true;

    //! Every alert's title (ROADMAP recap-wording): the app's name, as the watch shows it, so
    //! the dev build's alerts say Tally Dev beside the store app's (dev-channel).
    function notifyTitle() as String {
        return Build.NAME;
    }

    //! Shows an alert: "sent" or "fail" (Notify.notify).
    function notify(body as String, icon as Number) as String {
        return Notify.notify(body, icon);
    }

    //! Ends a background wake. The API build may first make a web request and end the wake in
    //! its callback.
    function afterWake() as Void {
        Background.exit(null);
    }
}
