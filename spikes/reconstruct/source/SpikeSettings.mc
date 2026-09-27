import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

//! The spike needs the same birth date and max HR override as the field, because Properties are
//! per app ID (D-026) and a sideloaded app gets no phone settings. Same shape as the field's
//! SettingsMenu, using the shared NumberRange, including the weekly goal the glance's bar fills towards.
//!
//! Keep these ranges in step with the field's settingRange().
const SPIKE_SETTING_KEYS = ["weeklyGoal", "birthYear", "birthMonth", "birthDay", "maxHrOverride"] as Array<String>;
const SPIKE_SETTING_TITLES = ["Weekly goal", "Birth year", "Birth month", "Birth day", "Max HR override"] as Array<String>;

function spikeSettingRange(key as String) as NumberRange {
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
    return new NumberRange(0, 2100, 50, null);  // weeklyGoal, as the field's
}

//! The max HR item shows what the rules would use, which is the number that decides every score.
function spikeSublabel(key as String) as String {
    var value = Properties.getValue(key) as Number;
    if (key.equals("maxHrOverride") && value <= 0) {
        var maxHr = MaxHr.current(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID));
        return maxHr > 0 ? "Off (" + maxHr.format("%d") + " from age)" : "Off (no birth year)";
    }
    return spikeSettingRange(key).label(value);
}

function openSpikePicker(key as String, label as String, menu as ReconMenu) as Void {
    var range = spikeSettingRange(key);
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
        :pattern => [new SpikeNumberFactory(range)],
        :defaults => [range.indexOf(value)]
    });
    WatchUi.pushView(picker, new SpikePickerDelegate(key, menu), WatchUi.SLIDE_LEFT);
}

class SpikeNumberFactory extends WatchUi.PickerFactory {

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

class SpikePickerDelegate extends WatchUi.PickerDelegate {

    private var _key as String;
    private var _menu as ReconMenu;

    public function initialize(key as String, menu as ReconMenu) {
        PickerDelegate.initialize();
        _key = key;
        _menu = menu;
    }

    public function onAccept(values as Array) as Boolean {
        Properties.setValue(_key, values[0] as Number);
        // The background scores with whatever the foreground last resolved if it can't read
        // Properties itself, so keep that fallback in step with the change just made.
        var maxHr = MaxHr.current(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID));
        if (maxHr > 0 && !SpikeStore.setMaxHr(maxHr)) {
            System.println("STOREFAIL," + Time.now().value() + ",maxhr");
        }
        _menu.refresh();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }

    public function onCancel() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
