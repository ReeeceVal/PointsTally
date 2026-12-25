import Toybox.Lang;

//! When a watch that can't update in the background asks Garmin as its widget comes up in the list.
module Asking {

    //! When it last did.
    const KEY = "asking";
    const EVERY_SEC = 1800;

    //! Whether it's time again: neither asked nor updated in the last half hour. A time ahead of
    //! `now`, from before the clock was put back, doesn't count.
    function due(asked as Number, synced as Number, now as Number) as Boolean {
        return !recent(asked, now) && !recent(synced, now);
    }

    function recent(at as Number, now as Number) as Boolean {
        return at <= now && now - at < EVERY_SEC;
    }
}
