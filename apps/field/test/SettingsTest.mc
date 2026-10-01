import Toybox.Lang;
import Toybox.Test;

function expectIndex(range as NumberRange, value as Number, expected as Number) as Void {
    var index = range.indexOf(value);
    Test.assertEqualMessage(index, expected, value + ": got index " + index + ", expected " + expected);
}

//! The weekly goal: 0..2100 in steps of 50, no "not set" entry.
(:test)
function settings_goalRangeSnapsToNearestStep(logger as Logger) as Boolean {
    var range = settingRange("weeklyGoal");
    Test.assertEqual(range.size(), 43);
    Test.assertEqual(range.valueAt(0), 0);
    Test.assertEqual(range.valueAt(12), 600);
    Test.assertEqual(range.valueAt(42), 2100);
    expectIndex(range, 600, 12);
    expectIndex(range, 624, 12);   // off-step values from the phone app open at the nearest step
    expectIndex(range, 625, 13);
    expectIndex(range, -50, 0);
    expectIndex(range, 9000, 42);
    Test.assertEqual(range.label(0), "0");
    Test.assertEqual(range.label(600), "600");
    return true;
}

//! The max HR override: "Off" (0) first, then 100..240.
(:test)
function settings_zeroEntryComesFirst(logger as Logger) as Boolean {
    var range = settingRange("maxHrOverride");
    Test.assertEqual(range.size(), 142);
    Test.assertEqual(range.valueAt(0), 0);
    Test.assertEqual(range.valueAt(1), 100);
    Test.assertEqual(range.valueAt(141), 240);
    expectIndex(range, 0, 0);
    expectIndex(range, 185, 86);
    expectIndex(range, 50, 1);     // below the list but not off: nearest is 100
    expectIndex(range, 300, 141);
    Test.assertEqual(range.label(0), "Off");
    Test.assertEqual(range.label(185), "185");
    return true;
}

//! Every entry of every setting opens the picker on itself.
(:test)
function settings_everyValueRoundTrips(logger as Logger) as Boolean {
    for (var k = 0; k < SETTING_KEYS.size(); k++) {
        var range = settingRange(SETTING_KEYS[k]);
        for (var i = 0; i < range.size(); i++) {
            Test.assertEqualMessage(range.indexOf(range.valueAt(i)), i, SETTING_KEYS[k] + " index " + i);
        }
    }
    return true;
}
