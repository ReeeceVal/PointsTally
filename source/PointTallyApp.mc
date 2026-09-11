import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class PointTallyApp extends Application.AppBase {

    private var _field as PointTallyField?;

    public function initialize() {
        AppBase.initialize();
    }

    public function getInitialView() as [Views] or [Views, InputDelegates] {
        var field = new PointTallyField();
        _field = field;
        return [field];
    }

    //! The displayed weekly goal comes from settings.
    public function onSettingsChanged() as Void {
        var field = _field;
        if (field != null) {
            field.refreshTotal();
        }
        WatchUi.requestUpdate();
    }
}
