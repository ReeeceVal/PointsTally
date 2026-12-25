import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! The store pictures' clock: a fixed local time, so they show the same week whatever day they
//! are taken. build.sh points the app's Time.now() and Time.today() here in its own copy.
(:background, :glance)
module Shot {

    //! Thursday 8 October 2026, 18:20.
    const DAY_OF_MONTH = 8;

    function today() as Time.Moment {
        // Gregorian.moment reads its fields as UTC.
        var utc = Gregorian.moment({:year => 2026, :month => 10, :day => DAY_OF_MONTH, :hour => 0, :minute => 0, :second => 0});
        return new Time.Moment(utc.value() - System.getClockTime().timeZoneOffset);
    }

    function now() as Time.Moment {
        return new Time.Moment(today().value() + 18 * 3600 + 20 * 60);
    }
}
