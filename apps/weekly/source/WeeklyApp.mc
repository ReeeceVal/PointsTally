import Toybox.Activity;
import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! Weekly Points (weekly-app): the week's points from Garmin's Personal API, and when it last
//! gave them. The watch's own steps and a workout's estimate fill in until it does (weekly-alerts).
//! It asks the user nothing but what the first open does (FirstOpen).
(:background, :glance)
class WeeklyApp extends Application.AppBase {

    //! Set only in the app's own process, not the glance's or the background's.
    private var _screen as Object? = null;
    //! The key guide's code, when the app opened without a key.
    private var _code as Object? = null;

    public function initialize() {
        AppBase.initialize();
    }

    //! Runs in every process, so only calls code each of them has.
    public function onStart(state as Dictionary?) as Void {
        try {
            if (Data.prepare() || Background.getTemporalEventRegisteredTime() == null) {
                Wakes.register(Wakes.USUAL_MINUTES);
            }
            // For alerts as they're earned: every 1,000 steps, and each finished workout.
            if ((Background has :registerForStepsEvent) && !Background.getStepsEventRegistered()) {
                Background.registerForStepsEvent();
            }
            if ((Background has :registerForActivityCompletedEvent) && !Background.getActivityCompletedEventRegistered()) {
                Background.registerForActivityCompletedEvent();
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
        if (Data.key() == null) {
            var code = new KeyScreen(screen);
            _code = code;
            return [code, new KeyInput(code)];
        }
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

    //! A pasted key or a new goal or birth date: score again, and ask Garmin.
    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function onSettingsChanged() as Void {
        var screen = _screen;
        if (screen != null && screen instanceof WeekScreen) {
            Tally.update();
            screen.load();
            screen.sync();
            var code = _code;
            if (code != null && code instanceof KeyScreen) {
                code.keyed();
            }
        }
        WatchUi.requestUpdate();
    }

    //! The last lines to the log file, which only the app can write. They stay in Storage: the watch
    //! writes no file until one has been made for the app, and those opens lost their lines.
    private function printLog() as Void {
        System.println("OPEN," + Time.now().value() + "," + Build.logged());
        var keys = [Data.KEY_LOG, Data.KEY_ALERT_LOG] as Array<String>;
        for (var k = 0; k < keys.size(); k++) {
            var lines = Data.list(keys[k]);
            for (var i = 0; i < lines.size(); i++) {
                System.println(lines[i] as String);
            }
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
            Wakes.count();
            sync.begin();
        } catch (e) {
            Data.log("SYNCFAIL," + e.getErrorMessage());
            Background.exit(null);
        }
    }

    //! Every 1,000 steps. Most of these pass no new step tier and stop at once.
    public function onSteps() as Void {
        try {
            if (Alert.newTier(Live.now())) {
                var days = Tally.update();
                Alert.check(days, days, false);
            }
        } catch (e) {
            Data.log("STEPSFAIL," + e.getErrorMessage());
        }
        Background.exit(null);
    }

    //! Seconds after a workout is saved, from any activity profile: its estimate, then Garmin's
    //! figure as soon as the phone has it.
    public function onActivityCompleted(activity as {:sport as Activity.Sport, :subSport as Activity.SubSport}) as Void {
        try {
            // Without a key Garmin would never answer the estimate.
            if (Data.key() != null) {
                // First, so an estimate that fails still gets Garmin's figure soon.
                Wakes.soon();
                var before = Tally.week(Tally.weekStart(Time.today().value(), Tally.schema()));
                var row = Estimate.add(Time.now().value());
                if (row != null) {
                    Alert.finished(before, Tally.update(), row);
                }
            }
        } catch (e) {
            Data.log("ESTIMATEFAIL," + e.getErrorMessage());
        }
        Background.exit(null);
    }
}
