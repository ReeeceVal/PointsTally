import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! Weekly Points as a widget (weekly-widget), what both kinds of older watch share. A watch with
//! a glance list opens the week straight from its glance; one with a widget list shows
//! FrontView there. glance/ and carousel/ hold the app class of each, since the second kind has
//! no glance classes to compile against.
(:background, :glance)
class WidgetBase extends Application.AppBase {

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

    //! The watch starts a widget each time it's swiped to in the widget list, so there Garmin is
    //! asked only once it's opened (FrontInput).
    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        printLog();
        Tally.update();
        var screen = new WeekScreen();
        _screen = screen;
        var settings = System.getDeviceSettings();
        if (settings has :isGlanceModeEnabled && settings.isGlanceModeEnabled) {
            screen.sync();
            return [screen, new WeekInput(screen)];
        }
        return [new FrontView(), new FrontInput(screen)];
    }

    (:typecheck(disableGlanceCheck))
    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new WidgetService()];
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

    private function printLog() as Void {
        var lines = Data.list(Data.KEY_LOG);
        System.println("OPEN," + Time.now().value() + "," + Build.logged());
        for (var i = 0; i < lines.size(); i++) {
            System.println(lines[i] as String);
        }
    }
}

(:background)
class WidgetService extends System.ServiceDelegate {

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
