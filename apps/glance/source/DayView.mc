import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

//! One day of this week: its points, and every item that competed for them (D-027, D-034):
//! each rebuilt session, the steps, and manual entries, with a green dot on the one that
//! counted. Swipe up and down for the next and previous day.
class DayView extends WatchUi.View {

    const COLOR_COUNTED = 0x00CC55;
    const COLOR_AMBER = 0xFFAA00;
    const COLOR_DIM = 0x999999;

    var data as WeekData;
    var index as Number;

    public function initialize(data as WeekData, index as Number) {
        View.initialize();
        self.data = data;
        self.index = index;
    }

    //! Back from the day's actions, an answer or a manual entry may have changed it.
    public function onShow() as Void {
        data = new WeekData(0);
    }

    function currentDay() as Number {
        return data.start + index * Week.DAY;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var model = data.days[index];
        if (model == null) {
            return;
        }
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var dayStart = data.start + index * Week.DAY;

        dc.setColor(COLOR_DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 15 / 100, Graphics.FONT_XTINY, dayName(dayStart) + " " + dayDate(dayStart), center);
        var low = model[Week.D_LOW];
        var high = model[Week.D_HIGH];
        var unknown = model[Week.D_UNKNOWN] == 1;
        var big = pointsText(low, high, unknown);
        var tentative = high > low || unknown;
        dc.setColor(tentative ? COLOR_AMBER : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        // The number fonts have digits only, so a range or a "+?" uses a text font.
        dc.drawText(cx, h * 29 / 100, tentative ? Graphics.FONT_MEDIUM : Graphics.FONT_NUMBER_MILD, big, center);

        var checks = new Checks();
        var items = items(dayStart, model, checks);
        var left = w * 16 / 100;
        var right = w - left;
        var y = h * 42 / 100;
        var titleFont = Graphics.FONT_SMALL;
        var detailFont = Graphics.FONT_XTINY;
        var rowHeight = dc.getFontHeight(titleFont) + dc.getFontHeight(detailFont) + 6;
        // "Tap to check" at the bottom when a session here is waiting for an answer (#029).
        var hint = toCheck(dayStart, checks);
        var bottom = hint ? h * 82 / 100 : h * 90 / 100;
        if (hint) {
            dc.setColor(COLOR_AMBER, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 89 / 100, detailFont, "Tap to check", center);
        }
        var counted = false;
        for (var i = 0; i < items.size() && y + rowHeight <= bottom; i++) {
            var item = items[i] as Array;
            var points = item[2] as String;
            // The first item worth the day's low end is the one that counted.
            if (!counted && (item[3] as Number) == low && low > 0) {
                counted = true;
                dc.setColor(COLOR_COUNTED, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(left - 12, y + dc.getFontHeight(titleFont) / 2, 5);
            }
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(left, y, titleFont, item[0] as String, Graphics.TEXT_JUSTIFY_LEFT);
            dc.setColor((item[4] as Boolean) ? COLOR_AMBER : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(right, y, titleFont, points, Graphics.TEXT_JUSTIFY_RIGHT);
            dc.setColor(COLOR_DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(left, y + dc.getFontHeight(titleFont), detailFont, item[1] as String, Graphics.TEXT_JUSTIFY_LEFT);
            y += rowHeight;
        }
    }

    //! Whether a session on the day is waiting for an answer.
    function toCheck(dayStart as Number, checks as Checks) as Boolean {
        for (var i = 0; i < checks.rows.size(); i++) {
            var row = checks.rows[i];
            if (checks.dayOfRow(row) == dayStart && checks.editable(row) && checks.question(row, false) != null) {
                return true;
            }
        }
        return false;
    }

    //! [title, detail, points text, low points, doubtful] per item: sessions in time order,
    //! then manual entries, then the steps.
    function items(dayStart as Number, model as Array<Number>, checks as Checks) as Array<Array> {
        var rows = checks.rows;
        var items = [] as Array<Array>;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i];
            if (checks.dayOfRow(row) != dayStart) {
                continue;
            }
            var minutes = row[Store.S_DURATION] / 60;
            var title = sportName(row[Store.S_SPORT]);
            var unknown = row[Store.S_HR_SOURCE] == Store.HR_NONE;
            var flags = row[Store.S_FLAGS];
            var answer = checks.answerFor(row[Store.S_START]);
            var detail;
            if (answer != null) {
                // The user's answer, not the watch's estimate (ROADMAP #029).
                detail = minutes.format("%d") + " min, " + Confirm.answerText(row, answer, checks.maxHr, false) + " checked";
            } else if (unknown) {
                detail = minutes.format("%d") + " min, " + ((flags & Store.FLAG_ABANDONED) != 0 ? "HR unreadable" : "no heart rate");
            } else {
                var bpm = (row[Store.S_AVG_X10] + 5) / 10;
                detail = minutes.format("%d") + " min, ~" + bpm.format("%d") + " bpm";
                if ((flags & Store.FLAG_SPARSE) != 0) {
                    detail += ", few samples";
                } else if ((flags & Store.FLAG_TENTATIVE) != 0) {
                    detail += " +/-" + Classifier.rebuiltBand(minutes).format("%d");
                }
            }
            var low = row[Store.S_LOW];
            var high = row[Store.S_HIGH];
            var text = unknown ? pointsText(low, low, high > low) : pointsText(low, high, false);
            items.add([title, detail, text, low, unknown ? high > low : high > low]);
        }
        var manual = checks.manual;
        for (var i = 0; i < manual.size(); i++) {
            if (manual[i][Store.M_DAY] == dayStart) {
                var points = manual[i][Store.M_POINTS];
                items.add([Manual.label(manual[i]), "Manual entry", points.format("%d"), points, false]);
            }
        }
        var steps = model[Week.D_STEPS];
        var stepPoints = model[Week.D_STEP_POINTS];
        items.add(["Steps", steps >= 0 ? thousands(steps) + " steps" : "not known", stepPoints.format("%d"), stepPoints, false]);
        return items;
    }
}

class DayDelegate extends WatchUi.BehaviorDelegate {

    private var _view as DayView;

    public function initialize(view as DayView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    //! The day's actions: check a session, edit a manual entry, or add one (ROADMAP #029).
    public function onSelect() as Boolean {
        var menu = new DayActions(_view.currentDay());
        WatchUi.pushView(menu, new DayActionsDelegate(menu), WatchUi.SLIDE_LEFT);
        return true;
    }

    public function onTap(event as WatchUi.ClickEvent) as Boolean {
        return onSelect();
    }

    public function onNextPage() as Boolean {
        if (_view.index < _view.data.today && _view.index < 6) {
            _view.index++;
            WatchUi.requestUpdate();
        }
        return true;
    }

    public function onPreviousPage() as Boolean {
        if (_view.index > 0) {
            _view.index--;
            WatchUi.requestUpdate();
        }
        return true;
    }
}
