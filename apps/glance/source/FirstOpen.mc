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
    //! ask again. The week view stays underneath, so Back from any picker lands on it.
    function start() as Boolean {
        if (!due() || !mark()) {
            return false;
        }
        WatchUi.pushView(settingPicker(SETTING_KEYS[0], SETTING_TITLES[0]),
            new SettingPickerDelegate(SETTING_KEYS[0], null), WatchUi.SLIDE_LEFT);
        return true;
    }

    //! The index in SETTING_KEYS of the picker after `key`, or -1 after the last.
    function nextIndex(key as String) as Number {
        var index = SETTING_KEYS.indexOf(key);
        return index >= 0 && index + 1 < STEPS ? index + 1 : -1;
    }
}
