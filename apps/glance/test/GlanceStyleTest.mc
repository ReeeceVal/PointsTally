import Toybox.Lang;
import Toybox.Test;

// The Glance style setting (ROADMAP #040): anything but Ring draws Bars, so an old install, a
// missing property or a bad value never leaves the glance blank.

(:test)
function glanceStyle_unknownValuesReadAsBars(logger as Logger) as Boolean {
    Test.assertEqual(glanceStyle(GLANCE_RING), GLANCE_RING);
    Test.assertEqual(glanceStyle(GLANCE_BARS), GLANCE_BARS);
    Test.assertEqual(glanceStyle(null), GLANCE_BARS);
    Test.assertEqual(glanceStyle(2), GLANCE_BARS);
    Test.assertEqual(glanceStyle(-1), GLANCE_BARS);
    Test.assertEqual(glanceStyle("1"), GLANCE_BARS);
    Test.assertEqual(glanceStyle(true), GLANCE_BARS);
    return true;
}
