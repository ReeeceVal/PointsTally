import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! The app's first screen (ROADMAP #016): a ring of the week's progress towards the goal, the
//! total in the middle, and a column per day coloured by what earned it. Swipe down for earlier
//! weeks and up to come back; tap for the day list (this week only).
//!
//! Colour is never the only signal: everything tentative also carries a "?".
class WeekView extends WatchUi.View {

    const RING_PEN = 14;
    //! Day columns are stacks of 50-point blocks, 6 to a full column (300, the most a day earns).
    const BLOCK = 50;
    const COLUMN_BLOCKS = 6;

    var data as WeekData;

    public function initialize(age as Number) {
        View.initialize();
        data = new WeekData(age);
    }

    public function show(age as Number) as Void {
        data = new WeekData(age);
        WatchUi.requestUpdate();
    }

    //! Back from the menus: every one of them is off the stack, and an answer or a manual
    //! entry may have changed the week.
    public function onShow() as Void {
        Refresh.reset();
        data = new WeekData(data.age);
        recordAppPeak();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;

        drawRing(dc, cx, h / 2, w / 2 - RING_PEN / 2 - 4);

        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 17 / 100, Graphics.FONT_XTINY, title(), center);
        if (!data.exists) {
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, "Not recorded", center);
            return;
        }

        var reached = data.goal > 0 && data.low >= data.goal;
        // No "to check" or "manual" line (ROADMAP #038): the columns' colours and "?" say it, and
        // the day list leads with "To check". The columns get the room instead.
        var numberY = h * 31 / 100;
        dc.setColor(reached ? Palette.GOAL_PAST : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, numberY, Graphics.FONT_NUMBER_MEDIUM, data.low.format("%d"), center);
        // "of 600 pts", then the doubt in amber on the same line: "+100?" pending, "+?" unknown.
        var y = numberY + dc.getFontHeight(Graphics.FONT_NUMBER_MEDIUM) / 2 + dc.getFontHeight(Graphics.FONT_XTINY) / 2;
        var font = Graphics.FONT_XTINY;
        var of = "of " + data.goal.format("%d") + " pts";
        var doubt = "";
        var pending = data.high - data.low;
        if (data.unknown) {
            doubt = pending > 0 ? "  +" + pending.format("%d") + "+?" : "  +?";
        } else if (pending > 0) {
            doubt = "  +" + pending.format("%d") + "?";
        }
        var x = cx - (dc.getTextWidthInPixels(of, font) + dc.getTextWidthInPixels(doubt, font)) / 2;
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, of, left);
        dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + dc.getTextWidthInPixels(of, font), y, font, doubt, left);

        // The columns fill everything from under that line down to the day letters, less room
        // for a "?" only when a full column needs one over it.
        var base = h * 79 / 100;
        var top = y + dc.getFontHeight(font) / 2 + 4;
        if (fullAndTentative()) {
            top += dc.getFontHeight(font);
        }
        drawColumns(dc, cx, base, base - top);
    }

    //! Whether a day with a full column could still change, so its "?" goes above the column.
    function fullAndTentative() as Boolean {
        for (var i = 0; i < 7; i++) {
            var model = data.days[i];
            if (model != null && blocks(model[Week.D_HIGH]) == COLUMN_BLOCKS
                    && (model[Week.D_CODE] & (Week.F_TENTATIVE | Week.F_UNKNOWN)) != 0) {
                return true;
            }
        }
        return false;
    }

    //! "This week", "Last week", "19 Sep", or "since 14:20" when the rebuild has stalled.
    function title() as String {
        if (data.age == 0) {
            var week = Store.week();
            if (week != null && Clock.now().value() - week[Store.W_WHEN] > 3 * 3600) {
                var info = Gregorian.info(new Time.Moment(week[Store.W_WHEN]), Time.FORMAT_SHORT);
                return "Not updated since " + info.hour.format("%02d") + ":" + info.min.format("%02d");
            }
            return "This week";
        }
        return data.age == 1 ? "Last week" : "Week of " + dayDate(data.start);
    }

    //! The week's progress around the edge: the counted points solid, the pending ones a thin
    //! arc beyond them (ROADMAP #040: pending is never filled), and a lighter second lap past the
    //! goal, because points are never capped (D-011).
    function drawRing(dc as Graphics.Dc, cx as Number, cy as Number, r as Number) as Void {
        dc.setPenWidth(RING_PEN);
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, r);
        var goal = data.goal;
        if (goal <= 0 || !data.exists) {
            dc.setPenWidth(1);
            return;
        }
        var reached = data.low >= goal;
        dc.setPenWidth(RING_PEN / 4);
        arc(dc, cx, cy, r, data.low, data.high, goal, Palette.PENDING);
        dc.setPenWidth(RING_PEN);
        arc(dc, cx, cy, r, 0, data.low, goal, reached ? Palette.GOAL : Palette.STEPS);
        if (data.low > goal) {
            dc.setPenWidth(RING_PEN / 2);
            arc(dc, cx, cy, r, 0, data.low - goal, goal, Palette.GOAL_PAST);
        }
        dc.setPenWidth(1);
    }

    //! An arc from `from` to `to` points of `goal`, clockwise from the top, capped at one lap.
    function arc(dc as Graphics.Dc, cx as Number, cy as Number, r as Number, from as Number, to as Number,
                 goal as Number, color as Number) as Void {
        if (to <= from) {
            return;
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        if (to - from >= goal) {
            dc.drawCircle(cx, cy, r);
            return;
        }
        var start = 90 - 360 * from / goal;
        var end = 90 - 360 * to / goal;
        if (start - end < 1) {
            end = start - 1;
        }
        dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, start, end);
    }

    //! One column per day, Saturday first, a block per 50 points coloured by what earned them,
    //! pending blocks outlined above; "?" over a day that could still change, today underlined.
    function drawColumns(dc as Graphics.Dc, cx as Number, base as Number, full as Number) as Void {
        var pitch = full / COLUMN_BLOCKS;
        var width = 22;
        var gap = 12;
        var x = cx - (7 * width + 6 * gap) / 2;
        var labelFont = Graphics.FONT_XTINY;
        for (var i = 0; i < 7; i++) {
            var model = data.days[i];
            var name = dayName(data.start + i * Week.DAY).substring(0, 1);
            dc.setColor(i == data.today ? Graphics.COLOR_WHITE : Palette.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + width / 2, base + 2, labelFont, name, Graphics.TEXT_JUSTIFY_CENTER);
            if (i == data.today) {
                // A bar under the letter, not a box round the column (ROADMAP #040).
                dc.fillRectangle(x + 4, base + 4 + dc.getFontHeight(labelFont), width - 8, 2);
            }
            if (model != null) {
                var lowBlocks = blocks(model[Week.D_LOW]);
                var highBlocks = blocks(model[Week.D_HIGH]);
                var highH = highBlocks * pitch;
                if (lowBlocks > 0) {
                    drawBlocks(dc, x, base, width, pitch, 0, lowBlocks, columnColor(model[Week.D_CODE] & 3), false);
                } else {
                    dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
                    dc.fillRectangle(x, base - 3, width, 3);
                }
                drawBlocks(dc, x, base, width, pitch, lowBlocks, highBlocks, Palette.PENDING, true);
                var code = model[Week.D_CODE];
                if ((code & (Week.F_TENTATIVE | Week.F_UNKNOWN)) != 0) {
                    dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
                    dc.drawText(x + width / 2, base - highH - 2 - dc.getFontHeight(labelFont), labelFont, "?",
                        Graphics.TEXT_JUSTIFY_CENTER);
                }
            }
            x += width + gap;
        }
    }

    //! Blocks of BLOCK points (ROADMAP #038), capped at a full column. A part block, which the
    //! rules never give, shows as a whole one rather than vanish.
    function blocks(points as Number) as Number {
        if (points <= 0) {
            return 0;
        }
        var n = (points + BLOCK - 1) / BLOCK;
        return n > COLUMN_BLOCKS ? COLUMN_BLOCKS : n;
    }

    //! Blocks `from` to `to` (counted from the base), each a pitch high less a gap, filled or,
    //! for pending points, outlined.
    function drawBlocks(dc as Graphics.Dc, x as Number, base as Number, width as Number, pitch as Number,
                        from as Number, to as Number, color as Number, outlined as Boolean) as Void {
        var gap = pitch > 5 ? 2 : 1;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        for (var b = from; b < to; b++) {
            if (outlined) {
                dc.drawRectangle(x, base - (b + 1) * pitch + gap, width, pitch - gap);
            } else {
                dc.fillRectangle(x, base - (b + 1) * pitch + gap, width, pitch - gap);
            }
        }
    }

    function columnColor(what as Number) as Number {
        if (what == Week.C_SESSION) {
            return Palette.SESSION;
        }
        if (what == Week.C_MANUAL) {
            return Palette.MANUAL;
        }
        return Palette.STEPS;
    }
}

class WeekDelegate extends WatchUi.BehaviorDelegate {

    private var _view as WeekView;

    public function initialize(view as WeekView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    //! The day list, for this week only: a past week keeps its tally, not its sessions.
    public function onSelect() as Boolean {
        if (_view.data.age != 0) {
            return true;
        }
        var menu = new DayMenu(_view.data);
        WatchUi.pushView(menu, new DayMenuDelegate(menu), WatchUi.SLIDE_LEFT);
        return true;
    }

    public function onTap(event as WatchUi.ClickEvent) as Boolean {
        return onSelect();
    }

    //! Swipe down: the week before.
    public function onPreviousPage() as Boolean {
        var age = _view.data.age;
        if (age < WeekData.pastCount() && age < Week.KEEP_WEEKS) {
            _view.show(age + 1);
        }
        return true;
    }

    //! Swipe up: back towards this week.
    public function onNextPage() as Boolean {
        var age = _view.data.age;
        if (age > 0) {
            _view.show(age - 1);
        }
        return true;
    }
}

//! This week's days so far, today first, each with its points and the rule that earned them,
//! then the manual entries and the settings. "To check" comes first when a session is waiting for an answer.
class DayMenu extends RefreshMenu {

    var data as WeekData;

    public function initialize(data as WeekData) {
        RefreshMenu.initialize("This week");
        self.data = data;
        build();
    }

    function build() as Void {
        data = new WeekData(0);
        if (data.toCheck > 0) {
            addItem(new WatchUi.MenuItem("To check (" + data.toCheck.format("%d") + ")", "Settle a range", "check", null));
        }
        var rows = Store.sessions();
        // Today first (ROADMAP #038).
        for (var i = data.today < 6 ? data.today : 6; i >= 0; i--) {
            var model = data.days[i];
            if (model == null) {
                continue;
            }
            var dayStart = data.start + i * Week.DAY;
            var label = dayName(dayStart) + " " + dayDate(dayStart).substring(0, 2) + "   "
                + pointsText(model[Week.D_LOW], model[Week.D_HIGH], model[Week.D_UNKNOWN] == 1);
            addItem(new WatchUi.MenuItem(label, ruleText(model, rows, dayStart), i, null));
        }
        var manual = data.manual > 0 ? data.manual.format("%d") + " counted this week" : "Gym, class, event";
        addItem(new WatchUi.MenuItem("Manual entries", manual, "manual", null));
        addItem(new WatchUi.MenuItem("Settings", null, "settings", null));
    }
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
