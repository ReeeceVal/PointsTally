import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

//! Property keys in menu order; the same properties as resources/settings.
const SETTING_KEYS = ["birthYear", "birthMonth", "birthDay", "maxHrOverride"] as Array<String>;
const SETTING_TITLES = ["Birth year", "Birth month", "Birth day", "Max HR override"] as Array<String>;

//! On-watch settings, opened from the activity's Connect IQ settings. A sideloaded
//! app gets no phone settings, so this is how they're changed without a PC. Each item
//! shows its current value and opens a Picker; confirming saves the property and
//! refreshes the field through the same path as a change from the phone.
class SettingsMenu extends WatchUi.Menu2 {

    private var _items as Array<MenuItem> = [] as Array<MenuItem>;

    public function initialize() {
        Menu2.initialize({:title => "PointTally Live"});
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
        var value = Switches.value(key);
        if (key.equals("maxHrOverride") && value <= 0) {
            var maxHr = MaxHr.current(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID));
            return maxHr > 0 ? "Off (" + maxHr.format("%d") + " from age)" : "Off (no birth year)";
        }
        return settingRange(key).label(value);
    }
}

//! The limits match the boxes in resources/settings/settings.xml (ROADMAP
//! settings-switches), except birth year stops 5 years before this year (Switches);
//! "Garmin profile" and "Off" are their switches.
function settingRange(key as String) as NumberRange {
    if (key.equals("birthYear")) {
        return new NumberRange(Switches.BIRTH_YEAR_MIN, Switches.birthYearMax(thisYear()), 1, "Garmin profile");
    }
    if (key.equals("birthMonth")) {
        return new NumberRange(1, 12, 1, "Not set");
    }
    if (key.equals("birthDay")) {
        return new NumberRange(1, 31, 1, "Not set");
    }
    // maxHrOverride
    return new NumberRange(Switches.OVERRIDE_MIN, Switches.OVERRIDE_MAX, 1, "Off");
}

function thisYear() as Number {
    return Gregorian.info(Time.now(), Time.FORMAT_SHORT).year as Number;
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
        var value = Switches.value(key);
        if (key.equals("birthYear") && value <= 0) {
            // Start near the likely answer rather than at 1920.
            var profileYear = UserProfile.getProfile().birthYear;
            // Only a year the list holds: one outside it would open on its first or last year, and OK
            // would save that in place of the profile's own year.
            if (profileYear != null && profileYear >= range.min && profileYear <= range.max) {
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
        Switches.set(_key, values[0] as Number);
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
