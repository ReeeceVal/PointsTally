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
            return FirstPage.open(week);
        }
        ask(week);
        return [new FrontView(week), new FrontInput(week)];
    }

    //! The watch starts the widget each time it's swiped to, so Garmin is asked then only when the
    //! figures are half an hour old, and never with a key it refused: opening the week does that.
    function ask(week as WeekScreen) as Void {
        var now = Time.now().value();
        if (Data.key() != null && !Data.refused() && System.getDeviceSettings().phoneConnected
                && Asking.due(Data.number(Asking.KEY, 0), Data.number(Data.KEY_SYNCED, 0), now)) {
            Data.put(Asking.KEY, now);
            week.sync();
        }
    }

    function changed() as Void {
        var week = screen;
        if (week != null) {
            Tally.update();
            week.load();
            week.sync();
            FirstPage.changed();
        }
        WatchUi.requestUpdate();
    }
}
