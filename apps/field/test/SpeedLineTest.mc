import Toybox.Activity;
import Toybox.Lang;
import Toybox.Test;

//! The line the field's speed row shows: the sport's lowest speed tier, none for other sports.
(:test)
function field_speedTierForSport(logger as Logger) as Boolean {
    var run = speedTierFor(Activity.SPORT_RUNNING, testSchema());
    Test.assert(run != null);
    Test.assertEqual((run as SpeedTier).minMetresPerHour, 5500);
    Test.assertEqual((speedTierFor(Activity.SPORT_SWIMMING, testSchema()) as SpeedTier).minMetresPerHour, 1500);
    Test.assertEqual((speedTierFor(Activity.SPORT_CYCLING, testSchema()) as SpeedTier).minMetresPerHour, 10000);
    Test.assert(speedTierFor(Activity.SPORT_WALKING, testSchema()) == null);
    Test.assert(speedTierFor(null, testSchema()) == null);
    return true;
}
