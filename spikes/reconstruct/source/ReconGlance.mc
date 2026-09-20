import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

//! Q9: how much of the 64 KB glance budget a minimal glance needs. It draws only what Storage
//! already holds — the latest reconstructed result and today's steps — and no rule code loads
//! in glance scope, which is the shape #016's glance would have to take.
(:glance)
class ReconGlance extends WatchUi.GlanceView {

    //! One GLANCE line per launch. onUpdate runs on every redraw, and logging each one put
    //! about a hundred lines into a log that rotates — crowding out the RECON lines the spike
    //! exists to collect (Q12). The number Q9 wants is the same on every draw anyway.
    private var _logged as Boolean = false;

    public function initialize() {
        GlanceView.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_TRANSPARENT, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);

        var results = SpikeStore.resultList();
        var line = "no sessions yet";
        if (results.size() > 0) {
            var latest = results[results.size() - 1];
            line = (latest[SpikeStore.R_POINTS] as Number) + " pts  "
                + ((latest[SpikeStore.R_AVG_HR_X10] as Number) / 10) + " bpm";
        }
        var steps = SpikeStore.steps();
        var second = steps != null ? steps[0] + " steps" : "no steps";

        dc.drawText(0, dc.getHeight() / 2, Graphics.FONT_GLANCE, line + "  |  " + second,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        // Peak glance memory, the number Q9 asks for.
        if (!_logged) {
            _logged = true;
            System.println("GLANCE," + Time.now().value() + "," + System.getSystemStats().usedMemory);
        }
    }
}
