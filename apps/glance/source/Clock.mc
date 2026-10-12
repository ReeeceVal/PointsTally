import Toybox.Lang;
import Toybox.Time;

//! The app's clock: every "now" and "today" goes through here, so the screenshots build can
//! fix the date (ROADMAP #041). tools/screens/Clock.mc replaces this module there, and the
//! screens jungle drops this one by its (:liveClock) annotation.
(:background, :glance, :liveClock)
module Clock {

    function now() as Time.Moment {
        return Time.now();
    }

    function today() as Time.Moment {
        return Time.today();
    }
}
