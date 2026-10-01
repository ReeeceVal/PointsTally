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

        var items = items(dayStart, model);
        var left = w * 16 / 100;
        var right = w - left;
        var y = h * 42 / 100;
        var titleFont = Graphics.FONT_SMALL;
        var detailFont = Graphics.FONT_XTINY;
        var rowHeight = dc.getFontHeight(titleFont) + dc.getFontHeight(detailFont) + 6;
        var counted = false;
        for (var i = 0; i < items.size() && y + rowHeight <= h * 90 / 100; i++) {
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

    //! [title, detail, points text, low points, doubtful] per item: sessions in time order,
    //! then manual entries, then the steps.
    function items(dayStart as Number, model as Array<Number>) as Array<Array> {
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        var rows = Store.sessions();
        var items = [] as Array<Array>;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i];
            var at = Week.sessionDay(row, schema);
            if (at < dayStart || at >= dayStart + Week.DAY) {
                continue;
            }
            var minutes = row[Store.S_DURATION] / 60;
            var title = sportName(row[Store.S_SPORT]);
            var unknown = row[Store.S_HR_SOURCE] == Store.HR_NONE;
            var flags = row[Store.S_FLAGS];
            var detail;
            if (unknown) {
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
        var manual = Store.manual();
        for (var i = 0; i < manual.size(); i++) {
            if (manual[i][0] == dayStart) {
                var points = manual[i][1];
                items.add(["Manual", "entered on the watch", points.format("%d"), points, false]);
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
