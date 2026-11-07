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

    //! The birth year's range. The watch pickers end BIRTH_YEAR_GAP years before this year, and
    //! the phone box (settings.xml, both apps) can only take a fixed max, so it stops at
    //! PHONE_BIRTH_YEAR_MAX: a year the watch offers never shows on the phone as one it would
    //! refuse until that max is this year - 5. A later year typed on the phone is clamped on the
    //! next open (the glance app's snap, or the move here).
    const BIRTH_YEAR_MIN = 1920;
    const BIRTH_YEAR_GAP = 5;
    const PHONE_BIRTH_YEAR_MAX = 2030;
    //! The max HR box's range, likewise.
    const OVERRIDE_MIN = 100;
    const OVERRIDE_MAX = 240;

    //! The latest birth year the watch offers, for the year given (the caller's "now": the
    //! glance app's Clock, so the screens build can fix it).
    function birthYearMax(year as Number) as Number {
        return year - BIRTH_YEAR_GAP;
    }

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
    //! The box is written before its switch, and the old key last: a write that fails partway
    //! never leaves a switch on over the box's default, and the old key still counts until the
    //! rest is saved.
    function set(key as String, value as Number) as Void {
        if (key.equals("maxHrOverride")) {
            if (value > 0) {
                Properties.setValue("maxHrOverrideBpm", value);
            }
            Properties.setValue("maxHrOverrideOn", value > 0);
            Properties.setValue("maxHrOverride", 0);
        } else if (key.equals("birthYear")) {
            if (value > 0) {
                Properties.setValue("birthYearValue", value);
            }
            Properties.setValue("birthYearFromProfile", value <= 0);
            Properties.setValue("birthYear", 0);
        } else {
            Properties.setValue(key, value);
        }
    }

    //! Moves an old override or birth year into its switch and box, brought inside the box's
    //! range (the old boxes allowed an override of 60 or a year to come, and the field has no
    //! snap of its own). Safe to run on every start: the old key is 0 afterwards. A switch
    //! already off its default was set on the phone after the update, so that choice stands
    //! and the old key is only cleared. Foreground only, as it writes Properties. `year` is this
    //! year, for the birth year's range.
    function migrate(year as Number) as Void {
        try {
            moveOld("maxHrOverride", flag("maxHrOverrideOn", false), OVERRIDE_MIN, OVERRIDE_MAX);
            moveOld("birthYear", !flag("birthYearFromProfile", true), BIRTH_YEAR_MIN, birthYearMax(year));
        } catch (e) {
            // Left for the next start; the old keys are still read meanwhile.
        }
    }

    function moveOld(key as String, switchChanged as Boolean, min as Number, max as Number) as Void {
        var old = number(key);
        if (old <= 0) {
            return;
        }
        if (switchChanged) {
            Properties.setValue(key, 0);
        } else {
            set(key, old < min ? min : (old > max ? max : old));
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
