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
