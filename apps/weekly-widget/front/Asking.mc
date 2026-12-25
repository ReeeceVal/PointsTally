import Toybox.Lang;

//! When a watch that can't update in the background asks Garmin as its widget comes up in the list.
module Asking {

    //! When it last did.
    const KEY = "asking";
    const EVERY_SEC = 1800;
    //! After a try that didn't end in an update, as when the user swiped on before it was done.
    const RETRY_SEC = 120;

    function due(asked as Number, synced as Number, now as Number) as Boolean {
        return !recent(asked, now, RETRY_SEC) && !recent(synced, now, EVERY_SEC);
    }

    //! A time ahead of `now`, from before the clock was put back, doesn't count.
    function recent(at as Number, now as Number, seconds as Number) as Boolean {
        return at <= now && now - at < seconds;
    }
}
