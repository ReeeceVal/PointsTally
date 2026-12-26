import Toybox.Lang;
import Toybox.WatchUi;

//! What the widget opens on: the week, or without a Garmin key the steps to one and its guide's code,
//! with the week behind them, as Weekly Points does (key-qr-code). Either asks the first open's questions first (FirstOpen).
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
        if (screen != null) {
            screen.keyed();
        }
    }
}
