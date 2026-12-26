import Toybox.Lang;
import Toybox.WatchUi;

//! What the widget opens on: the week, or without a Garmin key the key guide's code with the week
//! behind it, as Weekly Points does (key-qr-code).
module FirstPage {

    //! The code, when it was opened for want of a key.
    var code as KeyScreen? = null;

    function open(week as WeekScreen) as [Views, InputDelegates] {
        if (Data.key() != null) {
            return [week, new WeekInput(week)];
        }
        var screen = new KeyScreen(week);
        code = screen;
        return [screen, new KeyInput(screen)];
    }

    //! The settings changed: once there's a key, the week takes the code's place.
    function changed() as Void {
        var screen = code;
        if (screen != null && Data.key() != null) {
            screen.leave();
        }
    }
}
