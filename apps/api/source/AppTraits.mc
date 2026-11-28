import Toybox.Lang;

//! What differs from the glance app, whose source this build compiles (api-watch-spike). The
//! glance app's AppTraits says what each value means; its build has that one, this build this
//! one. The watches are the glance app's, so the values are too, but for the questions and the
//! wake's end.
(:background)
module AppTraits {

    const STEP_ALERTS = true;
    const BAND_PERCENT = 100;
    const HR_SAMPLE_SEC = 60;
    const PICKER_TEXT = 0xFFFFFF;
    const PICKER_OWN_CONTROLS = false;
    //! No yes/no questions: a tentative session waits for the API's exact average (decided 28 Nov).
    const HR_QUESTIONS = false;

    function notify(body as String, icon as Number) as String {
        return Notify.notify(body, icon);
    }

    //! Every 5 minutes while a recent session still waits for the API.
    function wakeSoon() as Boolean {
        return ApiFetch.waiting(Clock.now().value());
    }

    //! Asks the API about the newest session that waits, and ends the wake in its callback.
    function afterWake() as Void {
        ApiFetch.start();
    }
}
