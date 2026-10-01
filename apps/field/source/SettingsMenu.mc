import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

//! Property keys in menu order; the same properties as resources/settings.
const SETTING_KEYS = ["weeklyGoal", "birthYear", "birthMonth", "birthDay", "maxHrOverride"] as Array<String>;
const SETTING_TITLES = ["Weekly goal", "Birth year", "Birth month", "Birth day", "Max HR override"] as Array<String>;

//! On-watch settings, opened from the activity's Connect IQ settings. A sideloaded
//! app gets no phone settings, so this is how they're changed without a PC. Each item
//! shows its current value and opens a Picker; confirming saves the property and
//! refreshes the field through the same path as a change from the phone.
class SettingsMenu extends WatchUi.Menu2 {

    private var _items as Array<MenuItem> = [] as Array<MenuItem>;

    public function initialize() {
        Menu2.initialize({:title => "PointTally"});
        for (var i = 0; i < SETTING_KEYS.size(); i++) {
            var item = new WatchUi.MenuItem(SETTING_TITLES[i], "", SETTING_KEYS[i], null);
            _items.add(item);
            addItem(item);
        }
        refresh();
    }

    //! All sublabels, since the birth date changes the max HR shown on the last item.
    public function refresh() as Void {
        for (var i = 0; i < _items.size(); i++) {
            _items[i].setSubLabel(sublabel(SETTING_KEYS[i]));
        }
        WatchUi.requestUpdate();
    }

    private function sublabel(key as String) as String {
        var value = Properties.getValue(key) as Number;
        if (key.equals("maxHrOverride") && value <= 0) {
            var maxHr = MaxHr.current(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID));
            return maxHr > 0 ? "Off (" + maxHr.format("%d") + " from age)" : "Off (no birth year)";
        }
        return settingRange(key).label(value);
    }
}

//! The limits match resources/settings/settings.xml, except birth year stops at this
//! year and the max HR override starts at 100 bpm.
function settingRange(key as String) as NumberRange {
    if (key.equals("birthYear")) {
        var year = Gregorian.info(Time.now(), Time.FORMAT_SHORT).year as Number;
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
    // Up to 300 a day (the top tier) for 7 days.
    return new NumberRange(0, 2100, 50, null);
}

class SettingsMenuDelegate extends WatchUi.Menu2InputDelegate {

    private var _menu as SettingsMenu;

    public function initialize(menu as SettingsMenu) {
        Menu2InputDelegate.initialize();
        _menu = menu;
    }

    public function onSelect(item as MenuItem) as Void {
        var key = item.getId() as String;
        var range = settingRange(key);
        var value = Properties.getValue(key) as Number;
        if (key.equals("birthYear") && value <= 0) {
            // Start near the likely answer rather than at 1920.
            var profileYear = UserProfile.getProfile().birthYear;
            if (profileYear != null) {
                value = profileYear;
            }
        }
        var title = new WatchUi.Text({
            :text => item.getLabel(),
            :font => Graphics.FONT_SMALL,
            :color => Graphics.COLOR_WHITE,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_BOTTOM
        });
        var picker = new WatchUi.Picker({
            :title => title,
            :pattern => [new NumberFactory(range)],
            :defaults => [range.indexOf(value)]
        });
        WatchUi.pushView(picker, new SettingPickerDelegate(key, _menu), WatchUi.SLIDE_LEFT);
    }
}

class NumberFactory extends WatchUi.PickerFactory {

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
        _menu.refresh();
        var app = Application.getApp();
        if (app instanceof PointTallyApp) {
            app.onSettingsChanged();
        }
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }

    public function onCancel() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
