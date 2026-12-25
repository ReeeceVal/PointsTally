import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! The tour's entry (tools/watches/WatchTour.mc). It registers no wake of the app's own, which would
//! rewrite the tour's figures.
(:background, :glance)
class WatchTourApp extends WidgetApp {

    public function initialize() {
        WidgetApp.initialize();
    }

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

    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new LightTourGlance()];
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
