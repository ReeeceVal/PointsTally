import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! The screens build's clock (ROADMAP #041): a fixed local time the tour sets per state, so
//! every screenshot shows the same week whatever day the check runs. It replaces the app's
//! apps/glance/source/Clock.mc, which the screens jungle leaves out.
(:background, :glance)
module Clock {

    var fixed as Number = 0;

    //! Fixes the clock at a local date and time.
    function set(year as Number, month as Number, day as Number, hour as Number, min as Number) as Void {
        var utc = Gregorian.moment({:year => year, :month => month, :day => day, :hour => hour, :minute => min});
        fixed = utc.value() - System.getClockTime().timeZoneOffset;
    }

    function now() as Time.Moment {
        return new Time.Moment(fixed);
    }

    function today() as Time.Moment {
        var info = Gregorian.info(new Time.Moment(fixed), Time.FORMAT_SHORT);
        return new Time.Moment(fixed - (info.hour as Number) * 3600 - (info.min as Number) * 60 - (info.sec as Number));
    }
}
