import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.Timer;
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
    //! The columns' width and the gap between them on the Vivoactive 5's 390 px screen. Smaller
    //! screens scale them (#042): at 22 and 12 the fenix 7X's columns ran past its ring.
    const COLUMN_W = 22;
    const COLUMN_GAP = 12;
    const REF_WIDTH = 390;

    var data as WeekData;
    //! The goal-reached burst (ROADMAP #040): its frame, or -1 when it isn't playing, and the
    //! total the ring sweeps from.
    var burst as Number = -1;
    var burstFrom as Number = 0;
    private var _timer as Timer.Timer? = null;
    //! columnsBase, worked out on the first draw.
    private var _base as Number? = null;

    public function initialize(age as Number) {
        View.initialize();
        data = new WeekData(age);
    }

    public function show(age as Number) as Void {
        data = new WeekData(age);
        WatchUi.requestUpdate();
    }

    //! Back from the menus: every one of them is off the stack, and an answer or a manual
    //! entry may have changed the week. The first show after this week reaches the goal plays
    //! the burst, once.
    public function onShow() as Void {
        Refresh.reset();
        try {
            // The first open's questions (ROADMAP first-open-prompt). This runs again when they
            // leave, so the new goal loads and any burst plays then, not behind them.
            if (FirstOpen.start()) {
                return;
            }
        } catch (e) {
            System.println("STOREFAIL," + Clock.now().value() + ",firstopen");
        }
        data = new WeekData(data.age);
        try {
            if (burst < 0 && Celebrate.due(data)) {
                burstFrom = Celebrate.lastSeen(data);
                Celebrate.mark(data.start);
                burst = 0;
                var timer = new Timer.Timer();
                timer.start(method(:onFrame), Celebrate.FRAME_MS, true);
                _timer = timer;
                Celebrate.vibrate();
            }
            Celebrate.seen(data);
        } catch (e) {
            System.println("STOREFAIL," + Clock.now().value() + ",burst");
        }
        recordAppPeak();
    }

    public function onHide() as Void {
        stopBurst();
    }

    function onFrame() as Void {
        burst++;
        if (burst > Celebrate.FRAMES) {
            stopBurst();
        }
        WatchUi.requestUpdate();
    }

    function stopBurst() as Void {
        var timer = _timer;
        if (timer != null) {
            timer.stop();
            _timer = null;
        }
        burst = -1;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var r = w / 2 - RING_PEN / 2 - 4;
        // Through the burst, in thousandths: the ring sweeps in the first half, then the sparks
        // fly, the tally mark snaps in and the total turns green.
        var p = burst >= 0 ? burst * 1000 / Celebrate.FRAMES : 1000;
        var shown = data.low;
        if (p < 500) {
            shown = burstFrom + (data.low - burstFrom) * p / 500;
        }

        drawRing(dc, cx, h / 2, r, shown);

        if (burst >= 0 && p >= 500) {
            Marks.tally(dc, cx, h * 17 / 100, p < 600 ? 40 : 26, Palette.GOAL);
        } else {
            dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 17 / 100, Graphics.FONT_XTINY, title(), center);
        }
        if (burst >= 0 && p >= 350) {
            sparks(dc, cx, h / 2 - r, (p - 350) * 1000 / 650);
        }
        if (!data.exists) {
            dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, "Not recorded", center);
            return;
        }

        var reached = data.goal > 0 && data.low >= data.goal;
        var green = reached && p >= 500;
        // No "to check" or "manual" line (ROADMAP #038): the columns' colours and "?" say it, and
        // the day list leads with "To check". The columns get the room instead.
        var numberY = h * 31 / 100;
        dc.setColor(green ? Palette.SECOND_LAP : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, numberY, Graphics.FONT_NUMBER_MEDIUM, data.low.format("%d"), center);
        // "of 650 pts", or once reached "✓ Goal reached (650)", then the doubt in amber on the
        // same line: "+100?" pending, "+?" unknown. The points past the goal are only the ring's
        // second lap: as "+200" beside a tick they read as today's points (#047).
        var y = numberY + dc.getFontHeight(Graphics.FONT_NUMBER_MEDIUM) / 2 + dc.getFontHeight(Graphics.FONT_XTINY) / 2;
        var font = Graphics.FONT_XTINY;
        drawGoalLine(dc, cx, y, w, green);

        // The columns fill everything from under that line down to the day letters, less room
        // for a "?" only when a full column needs one over it.
        var base = _base;
        if (base == null) {
            base = columnsBase(dc, h, r, font);
            _base = base;
        }
        var top = y + dc.getFontHeight(font) / 2 + 4;
        if (fullAndTentative()) {
            top += dc.getFontHeight(font);
        }
        drawColumns(dc, cx, base, base - top);
    }

    //! The line under the total, centred on `y`: "of 650 pts", or once reached "✓ Goal reached
    //! (650)", then the doubt in amber. The widget's front screen draws it too (ROADMAP #052).
    function drawGoalLine(dc as Graphics.Dc, cx as Number, y as Number, w as Number, green as Boolean) as Void {
        var font = Graphics.FONT_XTINY;
        var of = "of " + data.goal.format("%d") + " pts";
        if (green) {
            of = "Goal reached (" + data.goal.format("%d") + ")";
        }
        var doubt = "";
        var pending = data.high - data.low;
        if (data.unknown) {
            doubt = pending > 0 ? "  +" + pending.format("%d") + "+?" : "  +?";
        } else if (pending > 0) {
            doubt = "  +" + pending.format("%d") + "?";
        }
        var tick = green ? dc.getFontHeight(font) * 2 / 5 + 6 : 0;
        // Words shrink before the doubt goes (D-033).
        if (green && tick + dc.getTextWidthInPixels(of + doubt, font) > w * 80 / 100) {
            of = "Goal reached";
        }
        var x = cx - (tick + dc.getTextWidthInPixels(of, font) + dc.getTextWidthInPixels(doubt, font)) / 2;
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        if (green) {
            x += Marks.tick(dc, x, y, tick - 6, Palette.SECOND_LAP) + 6;
        }
        dc.setColor(green ? Palette.SECOND_LAP : Palette.DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, of, left);
        dc.setColor(Palette.PENDING, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + dc.getTextWidthInPixels(of, font), y, font, doubt, left);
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
    //! `low` is the total to draw to: the week's, or part way there during the burst.
    function drawRing(dc as Graphics.Dc, cx as Number, cy as Number, r as Number, low as Number) as Void {
        dc.setPenWidth(RING_PEN);
        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, r);
        var goal = data.goal;
        if (goal <= 0 || !data.exists) {
            dc.setPenWidth(1);
            return;
        }
        var reached = low >= goal;
        dc.setPenWidth(RING_PEN / 4);
        Marks.arc(dc, cx, cy, r, data.low, data.high, goal, Palette.PENDING);
        var colours = goalColours();
        dc.setPenWidth(RING_PEN);
        Marks.arc(dc, cx, cy, r, 0, low, goal, reached ? colours[0] : Palette.WEEK);
        if (low > goal) {
            dc.setPenWidth(RING_PEN / 2);
            Marks.arc(dc, cx, cy, r, 0, low - goal, goal, colours[1]);
        }
        dc.setPenWidth(1);
    }

    //! The ring's first lap once the goal is reached, and its second lap: green here, purple on
    //! the widget's front screen (goal-met-colour).
    function goalColours() as Array<Number> {
        return [Palette.GOAL, Palette.SECOND_LAP] as Array<Number>;
    }

    //! Sparks flying off the top of the ring, `k` thousandths of the way out, shrinking as
    //! they go.
    function sparks(dc as Graphics.Dc, cx as Number, cy as Number, k as Number) as Void {
        var size = 4 - 3 * k / 1000;
        var reach = 8 + 48 * k / 1000;
        dc.setColor(k < 500 ? Palette.GOAL : Palette.SECOND_LAP, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < 9; i++) {
            var a = Math.toRadians(90 + (i - 4) * 18);
            dc.fillCircle(cx + (reach * Math.cos(a)).toNumber(), cy + (reach * Math.sin(a)).toNumber(), size);
        }
    }

    //! One column per day, Saturday first, a block per 50 points coloured by what earned them,
    //! pending blocks outlined above; "?" over a day that could still change, today underlined.
    function drawColumns(dc as Graphics.Dc, cx as Number, base as Number, full as Number) as Void {
        var pitch = full / COLUMN_BLOCKS;
        var width = columnW(cx * 2);
        var gap = columnGap(cx * 2);
        var x = cx - columnsWidth(cx * 2) / 2;
        var labelFont = Graphics.FONT_XTINY;
        for (var i = 0; i < 7; i++) {
            var model = data.days[i];
            var name = dayLetter(i);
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

    //! Where the day letters stand: 79% of the way down, lifted where the outer letters would
    //! reach the ring, on the fenix 7X's smaller screen and the Forerunner 165's taller letters
    //! (#042). The Vivoactive 5's clear it. The letters are capitals, so they end at the baseline,
    //! an ascent below their top. It checks the outer bottom corner of each letter's box, which
    //! has no ink in S or F, so it leaves out the 2 px the letters sit below the base. It depends
    //! only on the screen (every week starts on the same day), so onUpdate keeps it.
    function columnsBase(dc as Graphics.Dc, h as Number, r as Number, font as Graphics.FontType) as Number {
        var base = h * 79 / 100;
        var screen = dc.getWidth();
        var outer = dc.getTextWidthInPixels(dayLetter(0), font);
        var last = dc.getTextWidthInPixels(dayLetter(6), font);
        var reach = columnsWidth(screen) / 2 - columnW(screen) / 2 + (last > outer ? last : outer) / 2;
        var inner = r - RING_PEN / 2;
        if (reach < inner) {
            var lowest = h / 2 + Math.sqrt(inner * inner - reach * reach).toNumber() - Graphics.getFontAscent(font);
            if (lowest < base) {
                base = lowest;
            }
        }
        return base;
    }

    //! The letter under day `i` of the week: "S" for Saturday.
    function dayLetter(i as Number) as String {
        return dayName(data.start + i * Week.DAY).substring(0, 1) as String;
    }

    function columnW(screen as Number) as Number {
        return Scale.down(COLUMN_W, screen, REF_WIDTH);
    }

    function columnGap(screen as Number) as Number {
        return Scale.down(COLUMN_GAP, screen, REF_WIDTH);
    }

    //! The seven columns and the six gaps between them.
    function columnsWidth(screen as Number) as Number {
        return 7 * columnW(screen) + 6 * columnGap(screen);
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

    //! Blocks `from` to `to` (counted from the base), each a pitch high less a gap, rounded
    //! (#047), filled or, for pending points, outlined.
    function drawBlocks(dc as Graphics.Dc, x as Number, base as Number, width as Number, pitch as Number,
                        from as Number, to as Number, color as Number, outlined as Boolean) as Void {
        var gap = pitch > 5 ? 2 : 1;
        var radius = pitch > 10 ? 3 : 1;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        for (var b = from; b < to; b++) {
            if (outlined) {
                dc.drawRoundedRectangle(x, base - (b + 1) * pitch + gap, width, pitch - gap, radius);
            } else {
                dc.fillRoundedRectangle(x, base - (b + 1) * pitch + gap, width, pitch - gap, radius);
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
