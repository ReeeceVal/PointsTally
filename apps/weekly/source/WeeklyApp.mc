import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! Weekly Points (weekly-app): the week's points from Garmin's Personal API alone. The watch
//! detects nothing and asks nothing; it shows what Garmin last said, and when.
(:background, :glance)
class WeeklyApp extends Application.AppBase {

    //! How often the background asks Garmin, while the phone is connected.
    const WAKE_MINUTES = 30;

    //! Set only in the app's own process, not the glance's or the background's.
    private var _screen as Object? = null;

    public function initialize() {
        AppBase.initialize();
    }

    //! Runs in every process, so only calls code each of them has.
    public function onStart(state as Dictionary?) as Void {
        try {
            if (Data.prepare() || Background.getTemporalEventRegisteredTime() == null) {
                Background.registerForTemporalEvent(new Time.Duration(WAKE_MINUTES * 60));
            }
        } catch (e) {
            Data.log("REGISTERFAIL");
        }
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        printLog();
        Tally.update();
        var screen = new WeekScreen();
        _screen = screen;
        screen.sync();
        return [screen, new WeekInput(screen)];
    }

    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new WeeklyGlance()];
    }

    (:typecheck(disableBackgroundCheck))
    public function getGlanceTheme() as AppBase.GlanceTheme {
        return AppBase.GLANCE_THEME_PURPLE;
    }

    (:typecheck(disableGlanceCheck))
    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new WeeklyService()];
    }

    //! A pasted key or a new goal, birth date or max heart rate: score again, and ask Garmin.
    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function onSettingsChanged() as Void {
        var screen = _screen;
        if (screen != null && screen instanceof WeekScreen) {
            Tally.update();
            screen.load();
            screen.sync();
        }
        WatchUi.requestUpdate();
    }

    //! The last lines to the log file, which only the app can write. They stay in Storage: the watch
    //! writes no file until one has been made for the app, and those opens lost their lines.
    private function printLog() as Void {
        var lines = Data.list(Data.KEY_LOG);
        System.println("OPEN," + Time.now().value() + "," + Build.logged());
        for (var i = 0; i < lines.size(); i++) {
            System.println(lines[i] as String);
        }
    }
}

(:background)
class WeeklyService extends System.ServiceDelegate {

    private var _sync as Sync? = null;

    public function initialize() {
        ServiceDelegate.initialize();
    }

    public function onTemporalEvent() as Void {
        var sync = new Sync(null);
        _sync = sync;
        try {
            sync.begin();
        } catch (e) {
            Data.log("SYNCFAIL," + e.getErrorMessage());
            Background.exit(null);
        }
    }
}
