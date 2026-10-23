import Toybox.Lang;
import Toybox.Test;

//! FieldDisplay is the field's own drawing code, so its tests stay with the field.

(:test)
function preview_hrScalePosition(logger as Logger) as Boolean {
    // 40-100% across 300 px: 20 px per 4%, readings outside pinned to the ends.
    Test.assertEqual(FieldDisplay.scaleOffset(40.0, 300), 0);
    Test.assertEqual(FieldDisplay.scaleOffset(70.0, 300), 150);
    Test.assertEqual(FieldDisplay.scaleOffset(100.0, 300), 300);
    Test.assertEqual(FieldDisplay.scaleOffset(25.0, 300), 0);
    Test.assertEqual(FieldDisplay.scaleOffset(112.5, 300), 300);
    return true;
}

//! The speed row's km/h, rounded down so the line never shows as reached before it is.
(:test)
function display_kmhRoundsDown(logger as Logger) as Boolean {
    Test.assertEqual(FieldDisplay.kmh(5500), "5.5");
    Test.assertEqual(FieldDisplay.kmh(5499), "5.4");
    Test.assertEqual(FieldDisplay.kmh(10585), "10.5");
    Test.assertEqual(FieldDisplay.kmh(1500), "1.5");
    Test.assertEqual(FieldDisplay.kmh(0), "0.0");
    return true;
}
