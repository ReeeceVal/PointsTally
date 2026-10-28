import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// The widget's own values (ROADMAP #052): the wider band and the 2-minute HR samples, as the
// glance app's rebuild applies them. The rebuild itself is tested in the glance app's build.

//! A rebuilt 40-minute walk two hours ago, averaging `bpm` over `samples` samples, at max HR 190.
function widgetRow(bpm as Number, samples as Number) as Array<Number> {
    Journal._pending = [] as Array<String>;
    Properties.setValue("maxHrOverride", 190);
    var start = Time.now().value() - 2 * 3600 - 2400;
    var row = Rebuild.scoreRow([start, 2400, 3000, Activity.SPORT_WALKING] as Array<Number>, bpm.toFloat(), samples, 0);
    Properties.setValue("maxHrOverride", 0);
    return row;
}

(:test)
function widget_bandIsWider(logger as Logger) as Boolean {
    // 1.4 times 3 / 4 / 5 bpm, rounded up.
    Test.assertEqual(Rebuild.band(120), 5);
    Test.assertEqual(Rebuild.band(90), 5);
    Test.assertEqual(Rebuild.band(45), 6);
    Test.assertEqual(Rebuild.band(30), 6);
    Test.assertEqual(Rebuild.band(29), 7);
    Test.assertEqual(Rebuild.band(0), 7);
    return true;
}

(:test)
function widget_twoMinuteSamplesAreEnough(logger as Logger) as Boolean {
    // 20 samples is every 2 minutes for 40 minutes: full coverage on these watches. At 122
    // the band (116-128 of 190) stays inside 60-69%, so it's firm at 100.
    var row = widgetRow(122, 20);
    Test.assertEqual(row[Store.S_FLAGS], 0);
    Test.assertEqual(row[Store.S_LOW], 100);
    Test.assertEqual(row[Store.S_HIGH], 100);
    return true;
}

(:test)
function widget_fewerSamplesAreSparse(logger as Logger) as Boolean {
    // 12 samples cover 24 of 40 minutes, under 80%: the low end is the score without HR.
    var row = widgetRow(122, 12);
    Test.assertEqual(row[Store.S_FLAGS], Store.FLAG_TENTATIVE | Store.FLAG_SPARSE);
    Test.assertEqual(row[Store.S_LOW], 0);
    return true;
}

(:test)
function widget_widerBandIsTentativeSooner(logger as Logger) as Boolean {
    // 127 is 6 bpm under the 70% line (133): firm with the glance app's ±4, tentative with ±6.
    var row = widgetRow(127, 20);
    Test.assertEqual(row[Store.S_FLAGS], Store.FLAG_TENTATIVE);
    Test.assertEqual(row[Store.S_LOW], 100);
    Test.assertEqual(row[Store.S_HIGH], 200);
    return true;
}
