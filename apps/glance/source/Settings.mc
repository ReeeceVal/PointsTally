import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

//! The app's settings: the weekly goal the glance's bar fills towards, and the birth date and
//! max HR override the shared MaxHr needs. The same keys as the field's, but Properties are per
//! app ID (D-026) and a sideloaded app gets no phone settings, so they're set here, on the watch.
//! Same shape as the field's SettingsMenu, using the shared NumberRange.
//!
//! Keep these ranges in step with the field's settingRange().
const SETTING_KEYS = ["weeklyGoal", "birthYear", "birthMonth", "birthDay", "maxHrOverride"] as Array<String>;
const SETTING_TITLES = ["Weekly goal", "Birth year", "Birth month", "Birth day", "Max HR override"] as Array<String>;

//! This year, by Clock, so the screens build's fixed date fixes the birth year list too.
function thisYear() as Number {
    return Gregorian.info(Clock.now(), Time.FORMAT_SHORT).year as Number;
}

function settingRange(key as String) as NumberRange {
    if (key.equals("birthYear")) {
        // Up to 5 years before this year (Switches, ROADMAP settings-switches), inside the phone
        // box's fixed range until 2035.
        return new NumberRange(Switches.BIRTH_YEAR_MIN, Switches.birthYearMax(thisYear()), 1, "Garmin profile");
    }
    if (key.equals("birthMonth")) {
        return new NumberRange(1, 12, 1, "Not set");
    }
    if (key.equals("birthDay")) {
        return new NumberRange(1, 31, 1, "Not set");
    }
    if (key.equals("maxHrOverride")) {
        return new NumberRange(Switches.OVERRIDE_MIN, Switches.OVERRIDE_MAX, 1, "Off");
    }
    return new NumberRange(0, 2100, 50, null);  // weeklyGoal
}

//! Brings each setting inside the range the watch menu offers (settingRange). The phone
//! enforces the max HR and birth year boxes itself since settings-switches; this still catches
//! an old single setting moved across out of range, and month, day or goal values the boxes
//! allow but the menu doesn't (ROADMAP phone-settings). A value inside the range is kept as typed, even off the
//! menu's steps (a goal of 625). Foreground only, as it writes Properties; Lifecycle runs it
//! on every open and phone change.
function snapSettings() as Void {
    for (var i = 0; i < SETTING_KEYS.size(); i++) {
        var key = SETTING_KEYS[i];
        try {
            var value = Switches.value(key);
            var range = settingRange(key);
            var snapped = value;
            if (range.zeroLabel != null && value <= 0) {
                snapped = 0;
            } else if (value < range.min) {
                snapped = range.min;
            } else if (value > range.max) {
                snapped = range.max;
            }
            if (snapped != value) {
                Switches.set(key, snapped);
            }
        } catch (e) {
            // An unreadable setting is left as it is; MaxHr and the goal have their fallbacks.
        }
    }
}

//! Whether MaxHr ignores this birth date setting as things stand (ROADMAP max-hr-box): all of
//! them while a max HR override is on, the month and day while the year is the Garmin profile's,
//! and the day while the month isn't set.
//! A Menu2 item can't be greyed out, so its sublabel says so; it still opens.
function settingUnused(key as String) as Boolean {
    if (key.equals("birthYear")) {
        return Switches.overrideBpm() > 0;
    }
    if (key.equals("birthMonth") || key.equals("birthDay")) {
        return Switches.overrideBpm() > 0 || Switches.birthYear() <= 0
            || (key.equals("birthDay") && Switches.value("birthMonth") <= 0);
    }
    return false;
}

//! The max HR item shows what the rules would use, which is the number that decides every score.
function settingSublabel(key as String) as String {
    if (settingUnused(key)) {
        return "Not used";
    }
    var value = Switches.value(key);
    if (key.equals("maxHrOverride") && value <= 0) {
        var maxHr = MaxHr.current(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID));
        return maxHr > 0 ? "Off (" + maxHr.format("%d") + " from age)" : "Off (no birth year)";
    }
    return settingRange(key).label(value);
}

function openSettingPicker(key as String, label as String, menu as SettingsMenu) as Void {
    WatchUi.pushView(settingPicker(key, label), new SettingPickerDelegate(key, menu), WatchUi.SLIDE_LEFT);
}

function settingPicker(key as String, label as String) as WatchUi.Picker {
    var range = settingRange(key);
    var value = Switches.value(key);
    if (key.equals("birthYear") && value <= 0) {
        var profileYear = UserProfile.getProfile().birthYear;
        // Only a year the list holds: one outside it would open on its first or last year, and OK
        // would save that in place of the profile's own year.
        if (profileYear != null && profileYear >= range.min && profileYear <= range.max) {
            value = profileYear;
        }
    }
    var title = new WatchUi.Text({
        :text => label,
        :font => Graphics.FONT_SMALL,
        :color => AppTraits.PICKER_TEXT,
        :locX => WatchUi.LAYOUT_HALIGN_CENTER,
        :locY => WatchUi.LAYOUT_VALIGN_BOTTOM
    });
    var options = {
        :title => title,
        :pattern => [new SettingNumberFactory(range)],
        :defaults => [range.indexOf(value)]
    };
    if (AppTraits.PICKER_OWN_CONTROLS) {
        options[:confirm] = new WatchUi.Text({
            :text => "OK",
            :font => Graphics.FONT_SMALL,
            :color => AppTraits.PICKER_TEXT,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
        // The picker draws the next arrow above the value and the previous one below.
        options[:nextArrow] = new PickerArrow(true);
        options[:previousArrow] = new PickerArrow(false);
    }
    return new WatchUi.Picker(options);
}

//! Saves a picked value, keeps the background's max HR fallback in step with it, and scores the
//! sessions that can still change again (ROADMAP #036).
function saveSetting(key as String, value as Number) as Void {
    Switches.set(key, value);
    storeMaxHr();
    Rescore.apply();
}

//! A picker's up or down arrow in AppTraits.PICKER_TEXT, for watches whose own arrows don't
//! show on their picker's background (the vivoactive 4, ROADMAP #052). The picker places it.
class PickerArrow extends WatchUi.Drawable {

    const W = 28;
    const H = 14;
    private var _up as Boolean;

    public function initialize(up as Boolean) {
        Drawable.initialize({:width => W, :height => H});
        _up = up;
    }

    public function draw(dc as Graphics.Dc) as Void {
        var x = locX;
        var y = locY;
        dc.setColor(AppTraits.PICKER_TEXT, Graphics.COLOR_TRANSPARENT);
        if (_up) {
            dc.fillPolygon([[x, y + H], [x + W, y + H], [x + W / 2, y]] as Array<[Numeric, Numeric]>);
        } else {
            dc.fillPolygon([[x, y], [x + W, y], [x + W / 2, y + H]] as Array<[Numeric, Numeric]>);
        }
    }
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
        return new PickerValue(_range.label(value), isWord ? PICKER_WORD_FONTS : PICKER_NUMBER_FONTS);
    }
}

//! A picker value's fonts, largest first: PickerValue uses the first that fits its column.
const PICKER_NUMBER_FONTS = [Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD, Graphics.FONT_LARGE,
    Graphics.FONT_MEDIUM] as Array<Graphics.FontDefinition>;
const PICKER_WORD_FONTS = [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY,
    Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>;

//! A setting picker's value, centred in its column in the largest of its fonts that fits
//! (f7x-birth-year). The picker hands it a dc exactly the column's size, and on the fenix 7X
//! an OK column beside it leaves too little room for a year in the number font, which it
//! clipped to "97". Where the first font fits, it draws as the WatchUi.Text it replaces did.
class PickerValue extends WatchUi.Drawable {

    private var _text as String;
    private var _fonts as Array<Graphics.FontDefinition>;

    public function initialize(text as String, fonts as Array<Graphics.FontDefinition>) {
        Drawable.initialize({});
        _text = text;
        _fonts = fonts;
    }

    public function draw(dc as Graphics.Dc) as Void {
        var last = _fonts.size() - 1;
        var font = _fonts[last];
        for (var i = 0; i < last; i++) {
            if (dc.getTextWidthInPixels(_text, _fonts[i]) <= dc.getWidth()
                && Graphics.getFontHeight(_fonts[i]) <= dc.getHeight()) {
                font = _fonts[i];
                break;
            }
        }
        dc.setColor(AppTraits.PICKER_TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2, font, _text,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

class SettingPickerDelegate extends WatchUi.PickerDelegate {

    private var _key as String;
    //! The Settings menu to update, or null in the first-open prompt, which moves on to the
    //! next picker instead.
    private var _menu as SettingsMenu?;

    public function initialize(key as String, menu as SettingsMenu?) {
        PickerDelegate.initialize();
        _key = key;
        _menu = menu;
    }

    public function onAccept(values as Array) as Boolean {
        var value = values[0] as Number;
        var menu = _menu;
        if (menu == null) {
            FirstOpen.save(_key, value);
            FirstOpen.advance(_key, value);
            return true;
        }
        saveSetting(_key, value);
        menu.refresh();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }

    public function onCancel() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}

//! The settings, the Step alerts toggle (ROADMAP #043), and outside the store's release build
//! (DevItems) Health and "Write log", which reprints the whole journal to the log file for a pull.
//! Weekly goal and Alerts come first, the ones changed most (settings-order); settings.xml keeps
//! the same order.
class SettingsMenu extends WatchUi.Menu2 {

    public function initialize() {
        Menu2.initialize({:title => "Settings"});
        for (var i = 0; i < SETTING_KEYS.size(); i++) {
            addItem(new WatchUi.MenuItem(SETTING_TITLES[i], settingSublabel(SETTING_KEYS[i]), SETTING_KEYS[i], null));
            if (AppTraits.STEP_ALERTS && SETTING_KEYS[i].equals("weeklyGoal")) {
                var alerts = Properties.getValue("stepAlerts");
                // "Alerts" since #020 covers every alert; the property keeps its #043 name, so the
                // choice carries over.
                addItem(new WatchUi.ToggleMenuItem("Alerts", {:enabled => "On", :disabled => "Off"},
                    "stepAlerts", !(alerts instanceof Boolean) || alerts, null));
            }
        }
        if (AppTraits.API_OPTION) {
            // The Personal API key's state (api-heart-rate); the key itself goes in the phone
            // settings. Picking it does nothing.
            addItem(new WatchUi.MenuItem("Garmin heart rate", apiStatus(), "api", null));
        }
        // Developer items: left out of the store's release build (hide-dev-settings).
        if (DevItems.SHOWN) {
            addItem(new WatchUi.MenuItem("Health", "Is the app keeping up?", "health", null));
            addItem(new WatchUi.MenuItem("Write log", "For a pull to the PC", "log", null));
        }
        // Which build is installed (ROADMAP #046). Picking it does nothing.
        addItem(new WatchUi.MenuItem("Version", Build.shown(), "version", null));
    }

    public function refresh() as Void {
        for (var i = 0; i < SETTING_KEYS.size(); i++) {
            var index = findItemById(SETTING_KEYS[i]);
            var item = index >= 0 ? getItem(index) : null;
            if (item != null) {
                item.setSubLabel(settingSublabel(SETTING_KEYS[i]));
            }
        }
        var api = findItemById("api");
        if (api >= 0) {
            var item = getItem(api);
            if (item != null) {
                item.setSubLabel(apiStatus());
            }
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
        if (id.equals("version") || id.equals("api")) {
            return;
        }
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
        if (id.equals("stepAlerts")) {
            Properties.setValue("stepAlerts", (item as WatchUi.ToggleMenuItem).isEnabled());
            StepAlert.storeSetting();
            return;
        }
        openSettingPicker(id, item.getLabel(), _menu);
    }
}

//! The Settings row's words for the Personal API key (api-heart-rate): none, refused, or when
//! Garmin last replied.
function apiStatus() as String {
    if (ApiState.key() == null) {
        return "Off: no key";
    }
    var state = ApiState.sync(ApiState.key());
    if (state[ApiState.K_EXPIRED] != 0) {
        return "Key expired";
    }
    var replied = state[ApiState.K_REPLIED];
    if (replied == 0) {
        return "On, no reply yet";
    }
    var info = Gregorian.info(new Time.Moment(replied), Time.FORMAT_MEDIUM);
    if (replied >= Clock.today().value()) {
        return "Updated " + (info.hour as Number).format("%02d") + ":" + (info.min as Number).format("%02d");
    }
    return "Updated " + info.day + " " + info.month;
}
