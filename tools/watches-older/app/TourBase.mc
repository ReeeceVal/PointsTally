import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! The tour's entry for Weekly Points on older watches (tools/watches/WatchTour.mc says what the
//! tour is), less the glance (tour-glance/, tour-carousel/). It also runs one background wake,
//! since half of these watches have only 32 KB for it.
(:background, :glance)
class TourBase extends WidgetApp {

    public function initialize() {
        WidgetApp.initialize();
    }

    //! Not the app's own registration: its wake would rewrite the tour's figures.
    public function onStart(state as Dictionary?) as Void {
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        Tour.start();
        try {
            Background.registerForTemporalEvent(Time.now());
        } catch (e) {
            System.println("NOWAKE," + e.getErrorMessage());
        }
        return [new Calibration()];
    }

    (:typecheck(disableGlanceCheck))
    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new TourService()];
    }
}

//! A wake's largest work without the network: Garmin's 4.4 KB reply in memory while it's read, and
//! the week scored. BACK,<step>,<used>,<total bytes> after each step.
(:background)
class TourService extends System.ServiceDelegate {

    public function initialize() {
        ServiceDelegate.initialize();
    }

    private function say(step as String) as Void {
        var stats = System.getSystemStats();
        System.println("BACK," + step + "," + stats.usedMemory + "," + stats.totalMemory);
    }

    public function onTemporalEvent() as Void {
        say("start");
        var sync = new Sync(null);
        say("sync");
        var text = "{\"beginTimestamp\":1766600000000,\"duration\":2700.0,\"elapsedDuration\":2710.0,\"averageHR\":149.0,";
        while (text.length() < 4400) {
            text += "\"filler\":\"0123456789012345678901234567890123456789\",";
        }
        say("reply");
        var row = Reply.activity(text);
        say("read");
        text = "";
        var days = Tally.week(Tally.weekStart(Time.today().value(), Tally.schema()));
        say("scored" + (row != null ? days.size() : 0) + (sync != null ? "" : "-"));
        SleepScore.update();
        say("sleep");
        Background.exit(null);
    }
}

//! The front screen of a watch without glances, in every state.
module Extra {

    const SCREENS = [[States.USUAL, "front"], [States.MOST, "front"], [States.PROBLEM, "front"], [States.ACTIVITY, "front"],
        [States.NO_KEY, "front"]] as Array<[Number, String]>;

    function view(name as String, week as WeekScreen) as WatchUi.Views {
        return new FrontView();
    }
}
