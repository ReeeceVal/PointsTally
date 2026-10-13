import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

//! One day of this week (ROADMAP #040): its points first, then every item that competed for
//! them (D-027, D-034), each rebuilt session, the manual entries and the steps, as rows with a
//! colour bar for their source; the one that counted says "✓ COUNTS". A range reads "100" with
//! "-200?" beside it and what each end means under it. When a session here is waiting for an
//! answer, a button at the bottom offers the check. Swipe up and down for the next and previous day.
class DayView extends WatchUi.View {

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
        var vcenter = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        var dayStart = data.start + index * Week.DAY;

        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 12 / 100, Graphics.FONT_XTINY, dayName(dayStart) + " " + dayDate(dayStart), center);

        // The points that count now lead; the rest of a range, or a "+?", sits beside them in amber.
        var low = model[Week.D_LOW];
        var high = model[Week.D_HIGH];
        var unknown = model[Week.D_UNKNOWN] == 1;
        var big = low.format("%d");
        var rest = high > low ? "-" + high.format("%d") + (unknown ? "+?" : "?") : (unknown ? "+?" : "");
        var numberFont = Graphics.FONT_NUMBER_MILD;
        var numberY = h * 24 / 100;
        var x = cx - (dc.getTextWidthInPixels(big, numberFont) + dc.getTextWidthInPixels(rest, Graphics.FONT_SMALL)) / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, numberY, numberFont, big, vcenter);
        x += dc.getTextWidthInPixels(big, numberFont);
        dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, numberY, Graphics.FONT_SMALL, rest, vcenter);
        var y = numberY + dc.getFontHeight(numberFont) / 2;
        if (rest.length() > 0) {
            var meaning = low.format("%d") + " now · " + (high > low ? high.format("%d") + " if checked" : "could be more");
            dc.drawText(cx, y + dc.getFontHeight(Graphics.FONT_XTINY) / 2, Graphics.FONT_XTINY, meaning, center);
            y += dc.getFontHeight(Graphics.FONT_XTINY);
        }

        var checks = new Checks();
        var items = items(dayStart, model, checks);
        var left = w * 16 / 100;
        var right = w - left;
        y += 8;
        var titleFont = Graphics.FONT_TINY;
        var detailFont = Graphics.FONT_XTINY;
        var titleH = dc.getFontHeight(titleFont);
        var rowHeight = titleH + dc.getFontHeight(detailFont) + 6;
        // "Check the run" at the bottom when a session here is waiting for an answer (#029).
        var check = toCheck(dayStart, checks);
        var bottom = check != null ? h * 77 / 100 : h * 88 / 100;
        if (check != null) {
            var label = "Check the " + sportName(check[Store.S_SPORT]).toLower();
            var bw = dc.getTextWidthInPixels(label, titleFont) + 28;
            var bh = titleH + 8;
            var by = h * 85 / 100;
            dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(cx - bw / 2, by - bh / 2, bw, bh, bh / 2);
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, by, titleFont, label, center);
        }
        var counted = false;
        var detailH = dc.getFontHeight(detailFont);
        for (var i = 0; i < items.size(); i++) {
            var item = items[i] as Array;
            // The first item worth the day's low end is the one that counted, said in words on
            // a line of its own: beside a range there's no room on the title line.
            var counts = !counted && (item[3] as Number) == low && low > 0;
            var height = counts ? rowHeight + detailH : rowHeight;
            if (y + height > bottom) {
                break;
            }
            counted = counted || counts;
            var points = item[2] as String;
            var titleY = y + titleH / 2;
            dc.setColor(sourceColor(item[5] as Number), Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(left - 12, y + 2, 4, height - 8);
            dc.setColor((item[4] as Boolean) ? Palette.PENDING : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(right, titleY, titleFont, points, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            var room = right - left - dc.getTextWidthInPixels(points, titleFont) - 8;
            var title = item[0] as String;
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(left, titleY, fit(dc, title, titleFont, room), title, vcenter);
            var detail = item[1] as String;
            dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(left, y + titleH + detailH / 2, fit(dc, detail, detailFont, right - left), detail, vcenter);
            if (counts) {
                var lineY = y + titleH + detailH + detailH / 2;
                var x2 = left + Marks.tick(dc, left, lineY, detailH * 2 / 5, Palette.GOAL) + 6;
                dc.drawText(x2, lineY, detailFont, "COUNTS", vcenter);
            }
            y += height;
        }
    }

    function sourceColor(source as Number) as Number {
        if (source == Week.C_SESSION) {
            return Palette.SESSION;
        }
        return source == Week.C_MANUAL ? Palette.MANUAL : Palette.STEPS;
    }

    //! The first session on the day waiting for an answer, or null.
    function toCheck(dayStart as Number, checks as Checks) as Array<Number>? {
        for (var i = 0; i < checks.rows.size(); i++) {
            var row = checks.rows[i];
            if (checks.dayOfRow(row) == dayStart && checks.editable(row) && checks.question(row, false) != null) {
                return row;
            }
        }
        return null;
    }

    //! [title, detail, points text, low points, doubtful, source] per item: sessions in time
    //! order, then manual entries, then the steps.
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
                detail = minutes.format("%d") + " min · " + Confirm.answerText(row, answer, checks.maxHr, false) + " checked";
            } else if (unknown) {
                detail = minutes.format("%d") + " min · " + ((flags & Store.FLAG_ABANDONED) != 0 ? "HR unreadable" : "no heart rate");
            } else {
                var bpm = (row[Store.S_AVG_X10] + 5) / 10;
                detail = minutes.format("%d") + " min · ~" + bpm.format("%d") + " bpm";
                if ((flags & Store.FLAG_SPARSE) != 0) {
                    detail += ", few samples";
                } else if ((flags & Store.FLAG_TENTATIVE) != 0) {
                    detail += " +/-" + Classifier.rebuiltBand(minutes).format("%d");
                }
            }
            var low = row[Store.S_LOW];
            var high = row[Store.S_HIGH];
            var text = unknown ? pointsText(low, low, high > low) : pointsText(low, high, false);
            items.add([title, detail, text, low, high > low, Week.C_SESSION]);
        }
        var manual = checks.manual;
        for (var i = 0; i < manual.size(); i++) {
            if (manual[i][Store.M_DAY] == dayStart) {
                var points = manual[i][Store.M_POINTS];
                items.add([Manual.label(manual[i]), "Manual entry", points.format("%d"), points, false, Week.C_MANUAL]);
            }
        }
        var steps = model[Week.D_STEPS];
        var stepPoints = model[Week.D_STEP_POINTS];
        items.add(["Steps", steps >= 0 ? thousands(steps) + " steps" : "not known", stepPoints.format("%d"), stepPoints,
            false, Week.C_STEPS]);
        return items;
    }
}

class DayDelegate extends WatchUi.BehaviorDelegate {

    private var _view as DayView;

    public function initialize(view as DayView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    //! The day's actions: check a session, edit a manual entry, or add one (ROADMAP #029). The
    //! "Check the run" button opens them too, as a tap anywhere always has.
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
