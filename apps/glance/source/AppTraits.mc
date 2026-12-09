import Toybox.Lang;

//! What differs between this app and the widget built from the same source (ROADMAP #052).
//! Each has its own AppTraits; the widget's build leaves this one out by the (:glance_only)
//! annotation.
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
    //! Whether the app offers the Personal API key (api-heart-rate): the phone settings' box,
    //! the fetch, and the Settings row. The widget's sideloads have no phone settings.
    const API_OPTION = true;

    //! Every alert's title (ROADMAP recap-wording): the app's name, as the watch shows it, so
    //! the dev build's alerts say Tally Dev beside the store app's (dev-channel).
    function notifyTitle() as String {
        return Build.NAME;
    }

    //! Shows an alert: "sent" or "fail" (Notify.notify).
    function notify(body as String, icon as Number) as String {
        return Notify.notify(body, icon);
    }

    //! Ends a background wake: with a key, ApiFetch first asks Garmin about the sessions that
    //! wait and ends the wake in its callback (api-heart-rate).
    function afterWake() as Void {
        ApiFetch.start();
    }

    //! The app's own ask as it opens or a key is pasted (api-heart-rate); `done` reloads the
    //! screens when it ends. Foreground only.
    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    function askGarmin(done as Method) as Void {
        ApiApp.start(done);
    }

    //! Scores Garmin's saved averages onto their rows; the wake's Week.update follows.
    function settleApi() as Void {
        try {
            ApiFetch.settle(Clock.now().value());
        } catch (e) {
            Journal.problem("API_FAIL," + Clock.now().value() + ",settle," + e.getErrorMessage());
        }
    }
}
