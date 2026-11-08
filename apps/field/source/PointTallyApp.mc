import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class PointTallyApp extends Application.AppBase {

    private var _field as PointTallyField?;

    public function initialize() {
        AppBase.initialize();
    }

    public function getInitialView() as [Views] or [Views, InputDelegates] {
        // An old max HR override or birth year into its switch and box (ROADMAP
        // settings-switches); a no-op once done.
        Switches.migrate(thisYear());
        var field = new PointTallyField();
        _field = field;
        return [field];
    }

    //! On-watch settings, from the activity's Connect IQ settings menu.
    public function getSettingsView() as [Views] or [Views, InputDelegates] or Null {
        var menu = new SettingsMenu();
        return [menu, new SettingsMenuDelegate(menu)];
    }

    //! The max HR comes from settings. Called by the system for phone changes and by
    //! SettingPickerDelegate for on-watch ones.
    public function onSettingsChanged() as Void {
        var field = _field;
        if (field != null) {
            field.onSettingsChanged();
        }
        WatchUi.requestUpdate();
    }
}
