import Toybox.Application;
import Toybox.Background;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! The probe build's entry (tools/apiprobe): the real app, same app ID and settings, with the
//! probe's menu in front of the week and T2 in the background when the app asked for it.
(:background, :glance_only)
class ProbeApp extends TallyApp {

    public function initialize() {
        TallyApp.initialize();
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    public function getInitialView() as [Views] or [Views, InputDelegates] {
        // Only the journal printed, as the app's open does: no ask of its own to get in the way.
        Journal.printNew();
        var menu = new WatchUi.Menu2({:title => "API probe"});
        menu.addItem(new WatchUi.MenuItem("T1 speed", "30 reads", :t1, null));
        menu.addItem(new WatchUi.MenuItem("T3 date", "4 day reads", :t3, null));
        menu.addItem(new WatchUi.MenuItem("T2 background", "then close the app", :t2, null));
        return [menu, new ProbeMenuDelegate()];
    }

    (:typecheck(disableGlanceCheck))
    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new ProbeService()];
    }
}

//! T2 instead of the API ask, after the wake's usual work, when the app asked for it.
(:background, :glance_only)
class ProbeService extends TallyService {

    public function initialize() {
        TallyService.initialize();
    }

    public function onTemporalEvent() as Void {
        if (Store.get(Probe.KEY_PENDING) == null) {
            TallyService.onTemporalEvent();
            return;
        }
        Journal.diag("PROBE2,wake," + Time.now().value() + "," + Probe.free() + "," + Probe.used());
        Rebuild.wake(Rebuild.TRIGGER_TEMPORAL);
        Probe.start(2, true);
    }
}

(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
class ProbeMenuDelegate extends WatchUi.Menu2InputDelegate {

    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :t2) {
            Store.put(Probe.KEY_PENDING, 1);
            // As soon as the watch allows: a Moment within 5 minutes of the last temporal wake
            // throws (the 8 Dec crash), so never before then.
            var at = Time.now().value() + 10;
            var last = Background.getLastTemporalEventTime();
            if (last != null && at < last.value() + 305) {
                at = last.value() + 305;
            }
            try {
                Background.registerForTemporalEvent(new Time.Moment(at));
                Probe.status = "T2 set for " + ((at - Time.now().value()) / 60 + 1) + " min:\nclose the app";
            } catch (e) {
                Probe.status = "T2 not set:\n" + e.getErrorMessage();
            }
        } else {
            Probe.status = "Starting";
            Probe.start(id == :t1 ? 1 : 3, false);
        }
        WatchUi.pushView(new ProbeView(), new WatchUi.BehaviorDelegate(), WatchUi.SLIDE_LEFT);
    }
}

(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
class ProbeView extends WatchUi.View {

    function initialize() {
        View.initialize();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2, Graphics.FONT_SMALL, Probe.status,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
