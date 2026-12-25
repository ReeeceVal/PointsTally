import Toybox.Lang;
import Toybox.WatchUi;

//! The widget list's screen, in every state (tools/watches/WatchTour.mc says what the tour is).
module Extra {

    const SCREENS = [[States.USUAL, "front"], [States.MOST, "front"], [States.PROBLEM, "front"], [States.ACTIVITY, "front"],
        [States.NO_KEY, "front"]] as Array<[Number, String]>;

    function view(name as String, week as WeekScreen) as WatchUi.Views {
        return new FrontView();
    }
}
