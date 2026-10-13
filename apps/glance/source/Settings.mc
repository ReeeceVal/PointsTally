import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

//! The app's settings: the weekly goal the glance's bar fills towards, the glance's style, and
//! the birth date and max HR override the shared MaxHr needs. The same keys as the field's, but
//! Properties are per app ID (D-026) and a sideloaded app gets no phone settings, so they're set
//! here, on the watch. Same shape as the field's SettingsMenu, using the shared NumberRange.
//!
//! Keep these ranges in step with the field's settingRange().
const SETTING_KEYS = ["weeklyGoal", "birthYear", "birthMonth", "birthDay", "maxHrOverride"] as Array<String>;
const SETTING_TITLES = ["Weekly goal", "Birth year", "Birth month", "Birth day", "Max HR override"] as Array<String>;
const GLANCE_STYLE_NAMES = ["Bars", "Ring"] as Array<String>;

//! "Bars" or "Ring": the style the glance draws in (ROADMAP #040).
function glanceStyleName() as String {
    return GLANCE_STYLE_NAMES[glanceStyle(Properties.getValue("glanceStyle"))];
}

function settingRange(key as String) as NumberRange {
    if (key.equals("birthYear")) {
        var year = Gregorian.info(Clock.now(), Time.FORMAT_SHORT).year as Number;
        return new NumberRange(1920, year, 1, "Garmin profile");
    }
    if (key.equals("birthMonth")) {
        return new NumberRange(1, 12, 1, "Not set");
    }
    if (key.equals("birthDay")) {
        return new NumberRange(1, 31, 1, "Not set");
    }
    if (key.equals("maxHrOverride")) {
        return new NumberRange(100, 240, 1, "Off");
    }
    return new NumberRange(0, 2100, 50, null);  // weeklyGoal, as the field's
}

//! The max HR item shows what the rules would use, which is the number that decides every score.
function settingSublabel(key as String) as String {
    var value = Properties.getValue(key) as Number;
    if (key.equals("maxHrOverride") && value <= 0) {
        var maxHr = MaxHr.current(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID));
        return maxHr > 0 ? "Off (" + maxHr.format("%d") + " from age)" : "Off (no birth year)";
    }
    return settingRange(key).label(value);
}

function openSettingPicker(key as String, label as String, menu as SettingsMenu) as Void {
    var range = settingRange(key);
    var value = Properties.getValue(key) as Number;
    if (key.equals("birthYear") && value <= 0) {
        var profileYear = UserProfile.getProfile().birthYear;
        if (profileYear != null) {
            value = profileYear;
        }
    }
    var title = new WatchUi.Text({
        :text => label,
        :font => Graphics.FONT_SMALL,
        :color => Graphics.COLOR_WHITE,
        :locX => WatchUi.LAYOUT_HALIGN_CENTER,
        :locY => WatchUi.LAYOUT_VALIGN_BOTTOM
    });
    var picker = new WatchUi.Picker({
        :title => title,
        :pattern => [new SettingNumberFactory(range)],
        :defaults => [range.indexOf(value)]
    });
    WatchUi.pushView(picker, new SettingPickerDelegate(key, menu), WatchUi.SLIDE_LEFT);
}

class SettingNumberFactory extends WatchUi.PickerFactory {

    private var _range as NumberRange;

    public function initialize(range as NumberRange) {
        PickerFactory.initialize();
        _range = range;
    }

    public function getSize() as Number {
        return _range.size();
    }

    public function getValue(index as Number) as Object? {
        return _range.valueAt(index);
    }

    public function getDrawable(index as Number, isSelected as Boolean) as Drawable? {
        var value = _range.valueAt(index);
        var isWord = value == 0 && _range.zeroLabel != null;
        return new WatchUi.Text({
            :text => _range.label(value),
            :font => isWord ? Graphics.FONT_MEDIUM : Graphics.FONT_NUMBER_MEDIUM,
            :color => Graphics.COLOR_WHITE,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
    }
}

class SettingPickerDelegate extends WatchUi.PickerDelegate {

    private var _key as String;
    private var _menu as SettingsMenu;

    public function initialize(key as String, menu as SettingsMenu) {
        PickerDelegate.initialize();
        _key = key;
        _menu = menu;
    }

    public function onAccept(values as Array) as Boolean {
        Properties.setValue(_key, values[0] as Number);
        // Keep the background's max HR fallback in step with the change just made.
        storeMaxHr();
        _menu.refresh();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }

    public function onCancel() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}

//! The settings, the Step alerts toggle (ROADMAP #043), and "Write log", which reprints the
//! whole journal to the log file for a pull.
class SettingsMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Settings"});
        for (var i = 0; i < SETTING_KEYS.size(); i++) {
            addItem(new WatchUi.MenuItem(SETTING_TITLES[i], settingSublabel(SETTING_KEYS[i]), SETTING_KEYS[i], null));
            if (i == 0) {
                addItem(new WatchUi.MenuItem("Glance style", glanceStyleName(), "glanceStyle", null));
            }
        }
        var alerts = Properties.getValue("stepAlerts");
        addItem(new WatchUi.ToggleMenuItem("Step alerts", {:enabled => "On", :disabled => "Off"},
            "stepAlerts", !(alerts instanceof Boolean) || alerts, null));
        addItem(new WatchUi.MenuItem("Health", "Is the app keeping up?", "health", null));
        addItem(new WatchUi.MenuItem("Write log", "For a pull to the PC", "log", null));
    }

    public function refresh() as Void {
        for (var i = 0; i < SETTING_KEYS.size(); i++) {
            var index = findItemById(SETTING_KEYS[i]);
            var item = index >= 0 ? getItem(index) : null;
            if (item != null) {
                item.setSubLabel(settingSublabel(SETTING_KEYS[i]));
            }
        }
        var index = findItemById("glanceStyle");
        var style = index >= 0 ? getItem(index) : null;
        if (style != null) {
            style.setSubLabel(glanceStyleName());
        }
        WatchUi.requestUpdate();
    }
}

class SettingsMenuDelegate extends WatchUi.Menu2InputDelegate {

    private var _menu as SettingsMenu;

    public function initialize(menu as SettingsMenu) {
        Menu2InputDelegate.initialize();
        _menu = menu;
    }

    public function onSelect(item as MenuItem) as Void {
        var id = item.getId() as String;
        if (id.equals("health")) {
            WatchUi.pushView(new HealthMenu(), new HealthDelegate(), WatchUi.SLIDE_LEFT);
            return;
        }
        if (id.equals("log")) {
            try {
                Journal.printAll();
                item.setSubLabel("Written");
            } catch (e) {
                item.setSubLabel("Failed");
            }
            WatchUi.requestUpdate();
            return;
        }
        if (id.equals("glanceStyle")) {
            WatchUi.pushView(new ChoiceMenu("Glance style", GLANCE_STYLE_NAMES, [GLANCE_BARS, GLANCE_RING] as Array<Number>,
                glanceStyle(Properties.getValue("glanceStyle"))), new ChoiceDelegate(method(:onGlanceStyle)), WatchUi.SLIDE_LEFT);
            return;
        }
        if (id.equals("stepAlerts")) {
            Properties.setValue("stepAlerts", (item as WatchUi.ToggleMenuItem).isEnabled());
            StepAlert.storeSetting();
            return;
        }
        openSettingPicker(id, item.getLabel(), _menu);
    }

    //! The glance picks the new style up the next time it's drawn.
    function onGlanceStyle(value as Number) as Void {
        Properties.setValue("glanceStyle", value);
        _menu.refresh();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
