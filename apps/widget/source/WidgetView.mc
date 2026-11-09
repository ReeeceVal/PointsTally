import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The widget's front screen (ROADMAP #052), the one the watch shows in its widget list: the
//! week view's ring and total, the goal line under it, then today's points and steps, and how
//! many sessions are waiting to be checked. No day columns: tap for the week view, which has
//! them, and everything behind it.
//!
//! Swipes are left to the watch, which moves through its widget list with them. The goal
//! burst plays on the week view, not here, so swiping past doesn't spend it.
class WidgetView extends WeekView {

    //! The glance's TallyGlance.STALE_SEC, which this build leaves out.
    const STALE_SEC = 6 * 3600;

    //! Whether the view has been shown, so the week built in initialize isn't built again for
    //! the first show.
    private var _shown as Boolean = false;

    public function initialize() {
        WeekView.initialize(0);
    }

    //! A fresh week every time the widget comes back into view: back from the week view, an
    //! answer or a manual entry may have changed it.
    public function onShow() as Void {
        Refresh.reset();
        if (_shown) {
            data = new WeekData(0);
        }
        _shown = true;
        recordAppPeak();
    }

    //! "This week", or "since 14:05" once the rebuild hasn't run for 6 hours, as the glance
    //! says it: the week view's "Not updated since 14:05" is wider than the 4S's ring there.
    function title() as String {
        var week = Store.week();
        if (week != null && Clock.now().value() - week[Store.W_WHEN] >= STALE_SEC) {
            var info = Gregorian.info(new Time.Moment(week[Store.W_WHEN]), Time.FORMAT_SHORT);
            return "since " + info.hour.format("%02d") + ":" + info.min.format("%02d");
        }
        return "This week";
    }

    //! Both laps purple once the goal is met, as the glance's tiles (goal-met-colour); the week
    //! view behind it keeps its green.
    function goalColours() as Array<Number> {
        return [Palette.GOAL_MET, Palette.GOAL_MET] as Array<Number>;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var r = w / 2 - Marks.RING_PEN / 2 - 4;
        drawRing(dc, cx, h / 2, r, data.low);

        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 20 / 100, Graphics.FONT_XTINY, title(), center);

        var reached = data.goal > 0 && data.low >= data.goal;
        var numberY = h * 38 / 100;
        dc.setColor(reached ? Palette.SECOND_LAP : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, numberY, Graphics.FONT_NUMBER_MEDIUM, data.low.format("%d"), center);
        var font = Graphics.FONT_XTINY;
        var lineH = dc.getFontHeight(font);
        var y = numberY + dc.getFontHeight(Graphics.FONT_NUMBER_MEDIUM) / 2 + lineH / 2;
        drawGoalLine(dc, cx, y, w, reached);

        // Today: its points (a range while a session is tentative) and the live step count.
        y = h * 66 / 100;
        var model = data.today >= 0 ? data.days[data.today] : null;
        var today = model != null
            ? pointsText(model[Week.D_LOW], model[Week.D_HIGH], model[Week.D_UNKNOWN] == 1)
            : "0";
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y, Graphics.FONT_SMALL, "Today " + today, center);
        y += dc.getFontHeight(Graphics.FONT_SMALL) / 2 + lineH / 2;
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y, font, StepAlert.thousands(Week.liveSteps(Clock.today().value())) + " steps", center);

        // In words as well as amber: colour is never the only signal (ROADMAP #040).
        if (data.toCheck > 0) {
            y += lineH;
            dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y, font, data.toCheck.format("%d") + " to check", center);
        }
    }
}

//! Tap or Start opens the week view, and from it the day list, checks, manual entries and
//! Settings, as in the glance app. Swipes and Back are the watch's.
class WidgetDelegate extends WatchUi.BehaviorDelegate {

    public function initialize() {
        BehaviorDelegate.initialize();
    }

    //! The opening rebuild runs here, not as the widget starts (WidgetApp says why).
    public function onSelect() as Boolean {
        Lifecycle.opened();
        var view = new WeekView(0);
        WatchUi.pushView(view, new WeekDelegate(view), WatchUi.SLIDE_LEFT);
        return true;
    }

    public function onTap(event as WatchUi.ClickEvent) as Boolean {
        return onSelect();
    }
}
