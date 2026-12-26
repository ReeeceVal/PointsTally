import Toybox.Lang;

//! Weekly Points' Alert, which these watches can't have: notifications came with Connect IQ 5.1.
(:background)
module Alert {

    const EXERCISE = "stepAlerts";
    const SLEEP = "sleepAlerts";

    function check(before as Array<Array<Number> >, after as Array<Array<Number> >, silent as Boolean) as Void {
    }

    function night(silent as Boolean) as Void {
    }

    //! No switches on the watch either (SettingsMenu).
    function can() as Boolean {
        return false;
    }

    function spaced(news as String, total as String) as String {
        return news;
    }

    function on(which as String) as Boolean {
        return false;
    }

    function show(heading as ResourceId, body as String, icon as ResourceId) as Void {
    }
}
