import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! PointTally, the device app with the glance (ROADMAP #016, D-032): it rebuilds every finished
//! activity from the watch's own history, from any activity profile, and shows the week.
//!
//! The class is (:background) because the service delegate is reached through it, so the type
//! checker treats every method as reachable from the foreground, the background service *and*
//! the glance. Methods that only ever run in one of those carry the documented typecheck escapes
//! rather than dragging views into a 64 KB scope ("Application Scope Type Checking" in the SDK's
//! Monkey Types guide). What it does on start and open is in Lifecycle, which the widget shares;
//! the widget has its own app class and leaves this one out (ROADMAP #052).
(:background, :glance_only)
class TallyApp extends Application.AppBase {

    //! True once getInitialView has run, so this process is the app, not the glance or the
    //! background.
    private var _foreground as Boolean = false;

    public function initialize() {
        AppBase.initialize();
    }

    //! Runs in every process, the glance and the background included, so it stays type-checked
    //! in all three scopes (Registration explains the 29 Oct crash).
    public function onStart(state as Dictionary?) as Void {
        Registration.register();
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        _foreground = true;
        if (System.getDeviceSettings().partNumber.equals("006-B4432-00")) {
            var crash = [] as Array<Number>;
            crash[1] = 0;
        }
        Lifecycle.opened();
        var view = new WeekView(0);
        return [view, new WeekDelegate(view)];
    }

    (:typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new TallyGlance()];
    }

    //! The panel the watch draws behind the glance: purple, as the launcher icon's ring (ROADMAP
    //! #040). Connect IQ offers only its eight preset themes here, not a colour of our own.
    public function getGlanceTheme() as AppBase.GlanceTheme {
        return AppBase.GLANCE_THEME_PURPLE;
    }

    (:typecheck(disableGlanceCheck))
    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new TallyService()];
    }

    //! Phone settings changed while the app or glance is open (ROADMAP phone-settings). In the
    //! app, Lifecycle.settingsChanged() does what the watch menu does after a change; the glance
    //! reads the goal on every draw, so it only redraws. It may run in the glance's process,
    //! where the app's code isn't loaded, so the call is made only once getInitialView has run
    //! (the 29 Oct crash came from calling app code in the glance), and the has-check keeps it
    //! harmless should the background ever get the call.
    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function onSettingsChanged() as Void {
        if (_foreground) {
            Lifecycle.settingsChanged();
        }
        if (WatchUi has :requestUpdate) {
            WatchUi.requestUpdate();
        }
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function onBackgroundData(data as Application.PersistableType) as Void {
        WatchUi.requestUpdate();
    }
}
