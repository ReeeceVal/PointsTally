import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! What the light app classes do as the app opens, in its own process only: an app class is
//! loaded with the glance and the background too, and there every byte counts.
module Opening {

    var screen as WeekScreen? = null;

    function first() as [Views] or [Views, InputDelegates] {
        Data.prepare();
        System.println("OPEN," + Time.now().value() + "," + Build.logged());
        Tally.update();
        var week = new WeekScreen();
        screen = week;
        var settings = System.getDeviceSettings();
        if (settings has :isGlanceModeEnabled && settings.isGlanceModeEnabled) {
            week.sync();
            return [week, new WeekInput(week)];
        }
        return [new FrontView(), new FrontInput(week)];
    }

    function changed() as Void {
        var week = screen;
        if (week != null) {
            Tally.update();
            week.load();
            week.sync();
        }
        WatchUi.requestUpdate();
    }
}
