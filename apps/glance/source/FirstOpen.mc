import Toybox.Lang;
import Toybox.WatchUi;

//! The first open asks once for the weekly goal and birth date (ROADMAP first-open-prompt), by
//! running the Settings pickers one after another. Foreground only; the glance never asks.
module FirstOpen {

    //! The first STEPS of SETTING_KEYS are the ones asked: goal, birth year, month, day.
    const STEPS = 4;

    function due() as Boolean {
        return Store.get(Store.KEY_PROMPTED) == null;
    }

    //! Marked before the first picker shows, so a crash, a timeout or the watch closing the app
    //! counts as backing out and can't bring the prompt back. False if the write failed.
    function mark() as Boolean {
        return Store.put(Store.KEY_PROMPTED, 1);
    }

    //! Shows the first picker if the prompt is due. A failed mark skips it, or every show would
    //! ask again. The week view stays underneath, so Back from any picker lands on it. If the
    //! picker can't be shown nobody was asked, so the mark comes off for the next show; the
    //! caller logs the error.
    function start() as Boolean {
        if (!due() || !mark()) {
            return false;
        }
        try {
            WatchUi.pushView(settingPicker(SETTING_KEYS[0], SETTING_TITLES[0]),
                new SettingPickerDelegate(SETTING_KEYS[0], null), WatchUi.SLIDE_LEFT);
        } catch (e) {
            Store.remove(Store.KEY_PROMPTED);
            throw e;
        }
        return true;
    }

    //! Saves an answer. OK on a picker left where it opened changes nothing: the picker opens on
    //! the nearest value it lists, so saving that would round a goal typed on the phone (625).
    function save(key as String, value as Number) as Void {
        var range = settingRange(key);
        if (value != range.valueAt(range.indexOf(Switches.value(key)))) {
            saveSetting(key, value);
        }
    }

    //! After an OK: the next picker, or the welcome screen after the last. Each replaces the
    //! one on show, so leaving any of them is the one pop to the week.
    function advance(key as String, value as Number) as Void {
        var next = nextIndex(key, value);
        if (next >= 0) {
            WatchUi.switchToView(settingPicker(SETTING_KEYS[next], SETTING_TITLES[next]),
                new SettingPickerDelegate(SETTING_KEYS[next], null), WatchUi.SLIDE_LEFT);
        } else {
            var view = new WelcomeView(true);
            WatchUi.switchToView(view, new WelcomeDelegate(view), WatchUi.SLIDE_LEFT);
        }
    }

    //! The index in SETTING_KEYS of the picker after `key` answered with `value`, or -1 when
    //! it's the last. A birth year or month left unset ends the questions: MaxHr ignores the
    //! month without a year and the day without a month, so asking would only mislead.
    function nextIndex(key as String, value as Number) as Number {
        var index = SETTING_KEYS.indexOf(key);
        if (index < 0 || index + 1 >= STEPS || (index > 0 && value <= 0)) {
            return -1;
        }
        return index + 1;
    }
}
