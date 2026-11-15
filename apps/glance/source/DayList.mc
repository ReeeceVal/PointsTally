import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! This week as an achievement log (ROADMAP #040): today first, then back to Saturday, each
//! day's row naming the kind of activity that earned its points (Steps, Run, Gym; #047) with
//! the rule under it and the points at the right. "To check" comes first when a session is waiting for an
//! answer; Manual entries and Settings come last. It no longer repeats the week view's columns.
class DayMenu extends WatchUi.CustomMenu {

    var data as WeekData;
    //! The item last selected, kept across a rebuild (as RefreshMenu).
    var focus as Number = 0;

    public function initialize(data as WeekData) {
        var h = System.getDeviceSettings().screenHeight;
        CustomMenu.initialize(h * 26 / 100, Graphics.COLOR_BLACK, {:titleItemHeight => h * 18 / 100});
        self.data = data;
        Refresh.add(self);
        build();
    }

    function build() as Void {
        data = new WeekData(0);
        var checks = new Checks();
        var pending = checks.pending();
        if (pending.size() > 0) {
            // The newest one by name: "? 1 to check · Sun run".
            var row = pending[0];
            addItem(new ListRow("check", [
                "? " + pending.size().format("%d") + " to check · " + dayName(checks.dayOfRow(row)) + " "
                    + sportName(row[Store.S_SPORT]).toLower()
            ], ListRow.CHECK));
        }
        var rows = Store.sessions();
        var schema = PointsConfig.getSchema(PointsConfig.DEFAULT_SCHEMA_ID);
        for (var i = data.today < 6 ? data.today : 6; i >= 0; i--) {
            var model = data.days[i];
            if (model != null) {
                addItem(new ListRow(i, dayRow(model, rows, data.start + i * Week.DAY, i == data.today, schema), ListRow.DAY));
            }
        }
        var manual = data.manual > 0 ? data.manual.format("%d") + " counted this week" : "Gym, class, event";
        addItem(new ListRow("manual", ["Manual entries", manual], ListRow.PLAIN));
        addItem(new ListRow("settings", ["Settings", ""], ListRow.PLAIN));
    }

    //! [title, under, points, source, tentative, hint, bar per mille, short under] for one day:
    //! everything the row draws, worked out once here rather than on every frame.
    function dayRow(model as Array<Number>, rows as Array<Array<Number>>, dayStart as Number, today as Boolean,
                    schema as Schema) as Array {
        var what = model[Week.D_CODE] & 3;
        var low = model[Week.D_LOW];
        var high = model[Week.D_HIGH];
        var unknown = model[Week.D_UNKNOWN] == 1;
        // A manual entry's title is its label, so the rule underneath doesn't repeat it.
        var rule = what == Week.C_MANUAL ? "Manual entry" : ruleText(model, rows, dayStart);
        var when = today ? "Today" : dayName(dayStart) + " " + dayNumber(dayStart);
        var hint = "";
        var bar = -1;
        var next = today ? nextStepTier(model[Week.D_STEPS], low, schema) : null;
        if (next != null) {
            hint = thousands(next[0]) + " steps to " + next[1].format("%d");
            bar = model[Week.D_STEPS] * 1000 / next[2];
        }
        // The short line for a row too narrow for the long one (fr165-layout): today's is first in
        // the list, so it needs no "Today"; a past day keeps its name, without the date.
        var brief = today ? rule : dayName(dayStart) + " · " + rule;
        return [achievementText(model, rows, dayStart, today), when + " · " + rule, pointsText(low, high, unknown),
                low > 0 ? what : Week.C_NONE, high > low || unknown, hint, bar, brief];
    }

    public function drawTitle(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() * 65 / 100, Graphics.FONT_XTINY, "This week",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function refresh() as Void {
        for (var i = 0; i < 100 && getItem(0) != null; i++) {
            deleteItem(0);
        }
        build();
        setFocus(focus);
        WatchUi.requestUpdate();
    }

    function picked(item as MenuItem) as Void {
        var index = findItemById(item.getId() as Object);
        focus = index >= 0 ? index : 0;
    }
}

//! One row of the day list, drawn from circles, lines and system fonts.
class ListRow extends WatchUi.CustomMenuItem {

    enum {
        DAY,
        CHECK,
        PLAIN
    }

    var texts as Array;
    var kind as Number;
    //! Whether the focused row gets a box: only without a touch screen. On a touch screen it
    //! lagged behind the swipe and pointed at nothing (`day-list-tidy`); with buttons alone it
    //! is the only sign of which row Select opens.
    var boxed as Boolean;

    public function initialize(id as Object, texts as Array, kind as Number) {
        CustomMenuItem.initialize(id, {});
        self.texts = texts;
        self.kind = kind;
        boxed = !System.getDeviceSettings().isTouchScreen;
    }

    public function draw(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        // Wide rows: the middle row sits where the round display is widest.
        var left = w * 8 / 100;
        var right = w - left;
        var vcenter = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        if (boxed && isFocused()) {
            dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(left - 8, 3, right - left + 16, h - 6, 12);
        }
        if (kind == CHECK) {
            dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(2);
            dc.drawRoundedRectangle(left - 4, h * 22 / 100, right - left + 8, h * 56 / 100, 10);
            dc.setPenWidth(1);
            dc.drawText(w / 2, h / 2, fit(dc, texts[0] as String, Graphics.FONT_SMALL, right - left - 8),
                texts[0] as String, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        if (kind == PLAIN) {
            var sub = texts[1] as String;
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(left, sub.length() > 0 ? h * 36 / 100 : h / 2, Graphics.FONT_SMALL, texts[0] as String, vcenter);
            if (sub.length() > 0) {
                dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
                dc.drawText(left, h * 68 / 100, Graphics.FONT_XTINY, sub, vcenter);
            }
            return;
        }

        var hint = texts[5] as String;
        var titleY = hint.length() > 0 ? h * 22 / 100 : h * 36 / 100;
        var underY = hint.length() > 0 ? h * 46 / 100 : h * 68 / 100;
        var source = texts[3] as Number;
        icon(dc, left + 10, titleY, source);

        // The points first, so the title gets whatever room is left; a range shrinks to the
        // small font when the title wouldn't fit beside it even in that.
        var points = texts[2] as String;
        var title = texts[0] as String;
        var x = left + 28;
        var pointsFont = Graphics.FONT_TINY;
        if (dc.getTextWidthInPixels(points, pointsFont) + dc.getTextWidthInPixels(title, Graphics.FONT_XTINY) + 12 > right - x) {
            pointsFont = Graphics.FONT_XTINY;
        }
        dc.setColor((texts[4] as Boolean) ? Palette.PENDING : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(right, titleY, pointsFont, points, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
        var room = right - x - dc.getTextWidthInPixels(points, pointsFont) - 12;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, titleY, fit(dc, title, Graphics.FONT_SMALL, room), title, vcenter);
        var under = texts[1] as String;
        // Running off the row itself even in the smallest font: the short line. The Forerunner
        // 165's own menu narrows every row with its scroll bar (fr165-layout). The row's edge,
        // not `right`: the VA5's line reaches into that margin, and stays as it was.
        if (dc.getTextWidthInPixels(under, Graphics.FONT_XTINY) > w - x) {
            under = texts[7] as String;
        }
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, underY, fit(dc, under, Graphics.FONT_XTINY, right - x), under, vcenter);

        if (hint.length() > 0) {
            dc.setColor(Palette.TODAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, h * 68 / 100, Graphics.FONT_XTINY, hint, vcenter);
            var barY = h * 86 / 100;
            var width = right - x;
            var bar = texts[6] as Number;
            dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x, barY, width, 4);
            dc.setColor(Palette.STEPS, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x, barY, width * (bar > 1000 ? 1000 : bar) / 1000, 4);
        }
    }

    //! The source of the day's points, as a mark: steps two footprints, a session a pulse in a
    //! ring, a manual entry a plus in a ring, nothing a dim empty ring.
    function icon(dc as Graphics.Dc, cx as Number, cy as Number, source as Number) as Void {
        var r = 9;
        if (source == Week.C_STEPS) {
            dc.setColor(Palette.STEPS, Graphics.COLOR_TRANSPARENT);
            dc.fillEllipse(cx - 4, cy + 2, 3, 6);
            dc.fillEllipse(cx + 4, cy - 3, 3, 6);
            return;
        }
        dc.setPenWidth(2);
        if (source == Week.C_SESSION) {
            dc.setColor(Palette.SESSION, Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(cx, cy, r);
            dc.drawLine(cx - 6, cy, cx - 2, cy);
            dc.drawLine(cx - 2, cy, cx, cy - 5);
            dc.drawLine(cx, cy - 5, cx + 2, cy + 4);
            dc.drawLine(cx + 2, cy + 4, cx + 4, cy);
            dc.drawLine(cx + 4, cy, cx + 6, cy);
        } else if (source == Week.C_MANUAL) {
            dc.setColor(Palette.MANUAL, Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(cx, cy, r);
            dc.drawLine(cx - 4, cy, cx + 5, cy);
            dc.drawLine(cx, cy - 4, cx, cy + 5);
        } else {
            dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(cx, cy, r);
        }
        dc.setPenWidth(1);
    }
}

//! The first of `font`, FONT_TINY and FONT_XTINY the text fits `room` in (else the smallest).
function fit(dc as Graphics.Dc, text as String, font as Graphics.FontType, room as Number) as Graphics.FontType {
    if (dc.getTextWidthInPixels(text, font) <= room) {
        return font;
    }
    if (font != Graphics.FONT_TINY && dc.getTextWidthInPixels(text, Graphics.FONT_TINY) <= room) {
        return Graphics.FONT_TINY;
    }
    return Graphics.FONT_XTINY;
}

class DayMenuDelegate extends WatchUi.Menu2InputDelegate {

    private var _menu as DayMenu;

    public function initialize(menu as DayMenu) {
        Menu2InputDelegate.initialize();
        _menu = menu;
    }

    public function onSelect(item as MenuItem) as Void {
        _menu.picked(item);
        var id = item.getId();
        if (id instanceof Number) {
            var view = new DayView(_menu.data, id);
            WatchUi.pushView(view, new DayDelegate(view), WatchUi.SLIDE_LEFT);
            return;
        }
        if ("check".equals(id)) {
            var checks = new CheckMenu();
            WatchUi.pushView(checks, new CheckMenuDelegate(checks), WatchUi.SLIDE_LEFT);
            return;
        }
        if ("manual".equals(id)) {
            var manual = new ManualMenu();
            WatchUi.pushView(manual, new ManualMenuDelegate(manual), WatchUi.SLIDE_LEFT);
            return;
        }
        var settings = new SettingsMenu();
        WatchUi.pushView(settings, new SettingsMenuDelegate(settings), WatchUi.SLIDE_LEFT);
    }
}
