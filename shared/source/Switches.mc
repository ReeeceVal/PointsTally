import Toybox.Application;
import Toybox.Lang;

//! The max HR override and the birth year, each a switch plus a box (ROADMAP
//! settings-switches). A phone box takes one min and one max, so a box where 0 meant "off"
//! could never refuse 60; with a switch, the box's range can be enforced.
//!
//! The old keys (maxHrOverride, birthYear: 0 = off or Garmin profile) are still read while
//! their switch is at its default, so an update scores the same before the app is next
//! opened. migrate() then moves them into the switch and box and zeroes them. A new install
//! has them at 0, so nothing is mistaken for a setting.
//!
//! The watch menus keep one picker per setting through value() and set(), keyed by the old
//! key, with 0 still meaning off or Garmin profile.
module Switches {

    //! The override in use, or 0 for none.
    function overrideBpm() as Number {
        if (flag("maxHrOverrideOn", false)) {
            return number("maxHrOverrideBpm");
        }
        return number("maxHrOverride");
    }

    //! The birth year in use, or 0 for the Garmin profile's.
    function birthYear() as Number {
        if (!flag("birthYearFromProfile", true)) {
            return number("birthYearValue");
        }
        return number("birthYear");
    }

    //! A setting as the watch menu shows it, by the menu's key.
    function value(key as String) as Number {
        if (key.equals("maxHrOverride")) {
            return overrideBpm();
        }
        if (key.equals("birthYear")) {
            return birthYear();
        }
        return number(key);
    }

    //! Saves a menu value: 0 turns the switch to off or Garmin profile and leaves the box as
    //! it was; any other value turns it on and fills the box. The old key is cleared.
    function set(key as String, value as Number) as Void {
        if (key.equals("maxHrOverride")) {
            Properties.setValue("maxHrOverrideOn", value > 0);
            if (value > 0) {
                Properties.setValue("maxHrOverrideBpm", value);
            }
            Properties.setValue("maxHrOverride", 0);
        } else if (key.equals("birthYear")) {
            Properties.setValue("birthYearFromProfile", value <= 0);
            if (value > 0) {
                Properties.setValue("birthYearValue", value);
            }
            Properties.setValue("birthYear", 0);
        } else {
            Properties.setValue(key, value);
        }
    }

    //! Moves an old override or birth year into its switch and box. Safe to run on every
    //! start: the old key is 0 afterwards. Foreground only, as it writes Properties.
    function migrate() as Void {
        try {
            if (number("maxHrOverride") > 0) {
                set("maxHrOverride", number("maxHrOverride"));
            }
            if (number("birthYear") > 0) {
                set("birthYear", number("birthYear"));
            }
        } catch (e) {
            // Left for the next start; the old keys are still read meanwhile.
        }
    }

    function number(key as String) as Number {
        var value = Properties.getValue(key);
        return value instanceof Number ? value : 0;
    }

    function flag(key as String, missing as Boolean) as Boolean {
        var value = Properties.getValue(key);
        return value instanceof Boolean ? value : missing;
    }
}
