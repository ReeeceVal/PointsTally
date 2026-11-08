import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;

//! The max HR override and birth year as a switch plus a box (ROADMAP settings-switches).
//! Run by every app's test build, so each app's properties.xml is checked to have the keys.

function switchesReset() as Void {
    Properties.setValue("maxHrOverride", 0);
    Properties.setValue("birthYear", 0);
    Properties.setValue("maxHrOverrideOn", false);
    Properties.setValue("maxHrOverrideBpm", 190);
    Properties.setValue("birthYearFromProfile", true);
    Properties.setValue("birthYearValue", 1990);
}

//! A new install's box values are only defaults: no override, the Garmin profile's year.
(:test)
function switches_newInstallUsesNeitherBox(logger as Logger) as Boolean {
    switchesReset();
    Switches.migrate(2026);
    var ok = Switches.overrideBpm() == 0 && Switches.birthYear() == 0
        && !Switches.flag("maxHrOverrideOn", true) && Switches.flag("birthYearFromProfile", false);
    switchesReset();
    return ok;
}

//! An update scores as before the app is opened: the old keys still count.
(:test)
function switches_oldSettingsCountBeforeTheMove(logger as Logger) as Boolean {
    switchesReset();
    Properties.setValue("maxHrOverride", 185);
    Properties.setValue("birthYear", 1980);
    var ok = Switches.overrideBpm() == 185 && Switches.birthYear() == 1980
        && MaxHr.current(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID)) == 185;
    switchesReset();
    return ok;
}

//! The move turns the switches over, fills the boxes and clears the old keys.
(:test)
function switches_migrateMovesOldSettings(logger as Logger) as Boolean {
    switchesReset();
    Properties.setValue("maxHrOverride", 185);
    Properties.setValue("birthYear", 1980);
    Switches.migrate(2026);
    var ok = Switches.flag("maxHrOverrideOn", false) && Switches.number("maxHrOverrideBpm") == 185
        && !Switches.flag("birthYearFromProfile", true) && Switches.number("birthYearValue") == 1980
        && Switches.number("maxHrOverride") == 0 && Switches.number("birthYear") == 0
        && Switches.overrideBpm() == 185 && Switches.birthYear() == 1980;
    switchesReset();
    return ok;
}

//! An old value the new boxes would refuse is moved inside their range: the old boxes took an
//! override of 60 and a year to come, and the field has no snap of its own.
(:test)
//! (2026 stands for this year throughout, so the birth year's range is fixed: up to 2021.)
function switches_migrateClampsToTheBoxRange(logger as Logger) as Boolean {
    switchesReset();
    Properties.setValue("maxHrOverride", 60);
    Properties.setValue("birthYear", 2024);
    Switches.migrate(2026);
    var ok = Switches.overrideBpm() == Switches.OVERRIDE_MIN
        && Switches.birthYear() == 2021
        && Switches.number("maxHrOverride") == 0 && Switches.number("birthYear") == 0;
    Properties.setValue("maxHrOverride", 250);
    Properties.setValue("maxHrOverrideOn", false);
    Switches.migrate(2026);
    ok = ok && Switches.overrideBpm() == Switches.OVERRIDE_MAX;
    switchesReset();
    return ok;
}

//! It runs once in effect: turning the override off afterwards stays off.
(:test)
function switches_offStaysOffAfterTheMove(logger as Logger) as Boolean {
    switchesReset();
    Properties.setValue("maxHrOverride", 185);
    Switches.migrate(2026);
    Switches.set("maxHrOverride", 0);
    Switches.migrate(2026);
    var ok = Switches.overrideBpm() == 0 && !Switches.flag("maxHrOverrideOn", true)
        && Switches.number("maxHrOverrideBpm") == 185;
    switchesReset();
    return ok;
}

//! The watch menu's single picker: 0 is off or Garmin profile, a number turns the switch on.
(:test)
function switches_menuValueMapsToTheSwitch(logger as Logger) as Boolean {
    switchesReset();
    Switches.set("birthYear", 1975);
    var ok = Switches.value("birthYear") == 1975 && !Switches.flag("birthYearFromProfile", true);
    Switches.set("birthYear", 0);
    ok = ok && Switches.value("birthYear") == 0 && Switches.flag("birthYearFromProfile", false)
        && Switches.number("birthYearValue") == 1975;
    Switches.set("maxHrOverride", 172);
    ok = ok && Switches.value("maxHrOverride") == 172
        && MaxHr.current(PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID)) == 172;
    switchesReset();
    return ok;
}

//! A switch and box set on the phone after the update, before the app was opened, beat the
//! old key: the move only clears it.
(:test)
function switches_phoneChoiceBeatsTheOldKey(logger as Logger) as Boolean {
    switchesReset();
    Properties.setValue("maxHrOverride", 185);
    Properties.setValue("birthYear", 1980);
    Properties.setValue("maxHrOverrideOn", true);
    Properties.setValue("maxHrOverrideBpm", 175);
    Properties.setValue("birthYearFromProfile", false);
    Properties.setValue("birthYearValue", 1985);
    Switches.migrate(2026);
    var ok = Switches.overrideBpm() == 175 && Switches.birthYear() == 1985
        && Switches.number("maxHrOverride") == 0 && Switches.number("birthYear") == 0
        && Switches.flag("maxHrOverrideOn", false) && !Switches.flag("birthYearFromProfile", true);
    switchesReset();
    return ok;
}

//! A box the phone filled while its switch is off isn't used.
(:test)
function switches_boxIgnoredWhileSwitchIsOff(logger as Logger) as Boolean {
    switchesReset();
    Properties.setValue("maxHrOverrideBpm", 150);
    Properties.setValue("birthYearValue", 1960);
    var ok = Switches.overrideBpm() == 0 && Switches.birthYear() == 0;
    Properties.setValue("maxHrOverrideOn", true);
    ok = ok && Switches.overrideBpm() == 150;
    switchesReset();
    return ok;
}
