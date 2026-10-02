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

    const COLOR_TRACK = 0x222222;
    const COLOR_WEEK = 0x0077CC;
    const COLOR_PENDING = 0x8A6400;
    const COLOR_GOAL = 0x00AA44;
    const COLOR_SECOND_LAP = 0x88EEAA;
    const COLOR_STEPS = 0x3399FF;
    const COLOR_SESSION = 0xFF8800;
    const COLOR_MANUAL = 0xAA66FF;
    const COLOR_AMBER = 0xFFAA00;
    const COLOR_DIM = 0x888888;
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
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;

        drawRing(dc, cx, h / 2, w / 2 - RING_PEN / 2 - 4);

        dc.setColor(COLOR_DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 17 / 100, Graphics.FONT_XTINY, title(), center);
        if (!data.exists) {
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, "Not recorded", center);
            return;
        }

        var reached = data.goal > 0 && data.low >= data.goal;
        // "2 to check" (ROADMAP #029) and "incl. 100 manual" (D-034) take a line under the total,
        // so with either the number sits higher and the day columns are shorter.
        var check = data.toCheck > 0 ? data.toCheck.format("%d") + " to check" : "";
        var manual = data.manual > 0 ? "incl. " + data.manual.format("%d") + " manual" : "";
        var extra = check.length() + manual.length() > 0;
        var numberY = extra ? h * 31 / 100 : h * 35 / 100;
        dc.setColor(reached ? COLOR_SECOND_LAP : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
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
        dc.setColor(COLOR_DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, of, left);
        dc.setColor(COLOR_AMBER, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + dc.getTextWidthInPixels(of, font), y, font, doubt, left);

        if (check.length() > 0 && manual.length() > 0) {
            check += "  ";
            // Inside the ring: drop the "incl." before anything else.
            if (dc.getTextWidthInPixels(check + manual, font) > w * 72 / 100) {
                manual = data.manual.format("%d") + " manual";
            }
        }
        if (extra) {
            y += dc.getFontHeight(font);
            x = cx - (dc.getTextWidthInPixels(check, font) + dc.getTextWidthInPixels(manual, font)) / 2;
            dc.setColor(COLOR_AMBER, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y, font, check, left);
            dc.setColor(COLOR_MANUAL, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + dc.getTextWidthInPixels(check, font), y, font, manual, left);
        }

        drawColumns(dc, cx, h * 79 / 100, extra ? h * 10 / 100 : h * 13 / 100);
    }

    //! "This week", "Last week", "19 Sep", or "since 14:20" when the rebuild has stalled.
    function title() as String {
        if (data.age == 0) {
            var week = Store.week();
            if (week != null && Time.now().value() - week[Store.W_WHEN] > 3 * 3600) {
                var info = Gregorian.info(new Time.Moment(week[Store.W_WHEN]), Time.FORMAT_SHORT);
                return "Not updated since " + info.hour.format("%02d") + ":" + info.min.format("%02d");
            }
            return "This week";
        }
        return data.age == 1 ? "Last week" : "Week of " + dayDate(data.start);
    }

    //! The week's progress around the edge: the counted points solid, the pending ones dim, and
    //! a lighter second lap past the goal, because points are never capped (D-011).
    function drawRing(dc as Graphics.Dc, cx as Number, cy as Number, r as Number) as Void {
        dc.setPenWidth(RING_PEN);
        dc.setColor(COLOR_TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, r);
        var goal = data.goal;
        if (goal <= 0 || !data.exists) {
            dc.setPenWidth(1);
            return;
        }
        var reached = data.low >= goal;
        arc(dc, cx, cy, r, 0, data.high, goal, COLOR_PENDING);
        arc(dc, cx, cy, r, 0, data.low, goal, reached ? COLOR_GOAL : COLOR_WEEK);
        if (data.low > goal) {
            dc.setPenWidth(RING_PEN / 2);
            arc(dc, cx, cy, r, 0, data.low - goal, goal, COLOR_SECOND_LAP);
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
    //! pending blocks in amber above; "?" over a day that could still change, today outlined.
    function drawColumns(dc as Graphics.Dc, cx as Number, base as Number, full as Number) as Void {
        var pitch = full / COLUMN_BLOCKS;
        full = pitch * COLUMN_BLOCKS;
        var width = 22;
        var gap = 12;
        var x = cx - (7 * width + 6 * gap) / 2;
        var labelFont = Graphics.FONT_XTINY;
        for (var i = 0; i < 7; i++) {
            var model = data.days[i];
            var name = dayName(data.start + i * Week.DAY).substring(0, 1);
            dc.setColor(i == data.today ? Graphics.COLOR_WHITE : COLOR_DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + width / 2, base + 2, labelFont, name, Graphics.TEXT_JUSTIFY_CENTER);
            if (model != null) {
                var lowBlocks = blocks(model[Week.D_LOW]);
                var highBlocks = blocks(model[Week.D_HIGH]);
                var highH = highBlocks * pitch;
                if (lowBlocks > 0) {
                    drawBlocks(dc, x, base, width, pitch, 0, lowBlocks, columnColor(model[Week.D_CODE] & 3));
                } else {
                    dc.setColor(COLOR_TRACK, Graphics.COLOR_TRANSPARENT);
                    dc.fillRectangle(x, base - 3, width, 3);
                }
                drawBlocks(dc, x, base, width, pitch, lowBlocks, highBlocks, COLOR_PENDING);
                var code = model[Week.D_CODE];
                if ((code & (Week.F_TENTATIVE | Week.F_UNKNOWN)) != 0) {
                    dc.setColor(COLOR_AMBER, Graphics.COLOR_TRANSPARENT);
                    dc.drawText(x + width / 2, base - highH - 2 - dc.getFontHeight(labelFont), labelFont, "?",
                        Graphics.TEXT_JUSTIFY_CENTER);
                }
                if (i == data.today) {
                    dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                    dc.drawRectangle(x - 3, base - full - 3, width + 6, full + 6);
                }
            }
            x += width + gap;
        }
    }

    //! Blocks of BLOCK points (ROADMAP #037), capped at a full column. A part block, which the
    //! rules never give, shows as a whole one rather than vanish.
    function blocks(points as Number) as Number {
        if (points <= 0) {
            return 0;
        }
        var n = (points + BLOCK - 1) / BLOCK;
        return n > COLUMN_BLOCKS ? COLUMN_BLOCKS : n;
    }

    //! Blocks `from` to `to` (counted from the base), each a pitch high less a gap.
    function drawBlocks(dc as Graphics.Dc, x as Number, base as Number, width as Number, pitch as Number,
                        from as Number, to as Number, color as Number) as Void {
        var gap = pitch > 5 ? 2 : 1;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        for (var b = from; b < to; b++) {
            dc.fillRectangle(x, base - (b + 1) * pitch + gap, width, pitch - gap);
        }
    }

    function columnColor(what as Number) as Number {
        if (what == Week.C_SESSION) {
            return COLOR_SESSION;
        }
        if (what == Week.C_MANUAL) {
            return COLOR_MANUAL;
        }
        return COLOR_STEPS;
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
        // Today first (ROADMAP #037).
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
