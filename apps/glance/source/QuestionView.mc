import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! One yes/no question about a tentative session (D-033, ROADMAP #029), with the line as the
//! headline (ROADMAP #040):
//!
//!            TUE 6 · WALK 45 MIN
//!             Was your average
//!                133+ bpm?
//!        ----|-----[==o==]--------    133 = 70% over the watch's ~129 +/-4
//!        From the activity's history
//!          [  No   ]   [  Yes  ]
//!          [100 pts]   [200 pts]
//!
//! The strip shows why it asks: the watch's estimate and its band reach across the line. Tapping
//! No or Yes answers; Start, or a tap elsewhere, opens the answer list, which says what each
//! answer does to the day. When an answer leaves another line that matters, the same view asks
//! it next ("One more"), so a session needing two answers is settled in one go.
class QuestionView extends WatchUi.View {

    var start as Number;
    //! Ask from the session as rebuilt, ignoring earlier answers ("Answer again").
    var restart as Boolean;
    var followUp as Boolean = false;
    var row as Array<Number>? = null;
    //! [line bpm, points below, points from there], or null when there's nothing to ask.
    var question as Array<Number>? = null;
    var maxHr as Number = 0;
    //! The day the session counts on (D-008).
    var day as Number = 0;
    //! Where the No and Yes buttons start, for taps: 0 until drawn.
    var buttonsTop as Number = 0;

    public function initialize(start as Number, restart as Boolean) {
        View.initialize();
        self.start = start;
        self.restart = restart;
        reload();
    }

    function reload() as Void {
        var checks = new Checks();
        row = Store.sessionAt(checks.rows, start);
        var current = row;
        maxHr = current != null ? checks.maxHrFor(current) : 0;
        question = current != null ? checks.question(current, restart) : null;
        day = current != null ? checks.dayOfRow(current) : 0;
        recordAppPeak();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        buttonsTop = 0;
        var h = dc.getHeight();
        var current = row;
        if (current == null) {
            return;
        }
        var minutes = current[Store.S_DURATION] / 60;
        header(dc, h * 14 / 100, sportName(current[Store.S_SPORT]) + " " + minutes.format("%d") + " min");

        var q = question;
        if (maxHr <= 0) {
            line(dc, h * 40 / 100, Graphics.FONT_SMALL, "Set your birth year", Graphics.COLOR_WHITE);
            line(dc, h * 50 / 100, Graphics.FONT_SMALL, "in Settings to score", Graphics.COLOR_WHITE);
            line(dc, h * 60 / 100, Graphics.FONT_SMALL, "heart rate", Graphics.COLOR_WHITE);
            return;
        }
        if (q == null) {
            line(dc, h * 42 / 100, Graphics.FONT_SMALL, "Nothing to ask:", Graphics.COLOR_WHITE);
            line(dc, h * 52 / 100, Graphics.FONT_SMALL, "it can't change " + dayName(day), Graphics.COLOR_WHITE);
            return;
        }
        var bpm = q[0];
        line(dc, h * 24 / 100, Graphics.FONT_TINY, "Was your average", Graphics.COLOR_WHITE);
        line(dc, h * 34 / 100, Graphics.FONT_LARGE, bpm.format("%d") + "+ bpm?", Palette.PENDING);
        if (current[Store.S_HR_SOURCE] == Store.HR_NONE || current[Store.S_AVG_X10] < 0) {
            line(dc, h * 50 / 100, Graphics.FONT_TINY, "The watch kept no", Graphics.COLOR_WHITE);
            line(dc, h * 58 / 100, Graphics.FONT_TINY, "heart rate for it", Palette.PENDING);
        } else {
            strip(dc, h * 52 / 100, bpm, (current[Store.S_AVG_X10] + 5) / 10, Rebuild.band(minutes));
            line(dc, h * 67 / 100, Graphics.FONT_XTINY, "From the activity's history", Palette.DIM);
        }
        buttons(dc, h * 72 / 100, q);
    }

    //! The line and the watch's estimate on one scale: the line a white mark labelled with its
    //! % of max HR above, the estimate a dot with its band as a bar, labelled below.
    function strip(dc as Graphics.Dc, y as Number, bpm as Number, estimate as Number, band as Number) as Void {
        var w = dc.getWidth();
        var x0 = w * 20 / 100;
        var x1 = w - x0;
        // Wide enough for the band either side of whichever is further out.
        var span = (estimate - bpm).abs() + band + 3;
        var lo = bpm - span;
        var scale = (x1 - x0).toFloat() / (2 * span);
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var font = Graphics.FONT_XTINY;
        var small = dc.getFontHeight(font);

        dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x0, y - 2, x1 - x0, 4);
        var e = x0 + ((estimate - lo) * scale).toNumber();
        var b = (band * scale).toNumber();
        dc.setColor(Palette.TODAY, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(e - b, y - 4, 2 * b, 8);
        dc.fillCircle(e, y, 6);
        dc.drawText(e, y + small * 9 / 10, font, "watch ~" + estimate.format("%d"), center);

        var lx = x0 + ((bpm - lo) * scale).toNumber();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(lx - 1, y - 10, 3, 20);
        // The line's % of max HR, rounded up as the tiers compare it (D-024).
        var pct = (bpm * 100 + maxHr - 1) / maxHr;
        dc.drawText(lx, y - small * 9 / 10, font, bpm.format("%d") + " = " + pct.format("%d") + "%", center);
    }

    //! No and Yes, side by side, each with the points the session would earn.
    function buttons(dc as Graphics.Dc, top as Number, q as Array<Number>) as Void {
        var w = dc.getWidth();
        var cx = w / 2;
        var bw = w * 28 / 100;
        var bh = dc.getHeight() * 17 / 100;
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var labels = ["No", "Yes"] as Array<String>;
        var points = [q[1], q[2]] as Array<Number>;
        for (var i = 0; i < 2; i++) {
            var x = i == 0 ? cx - 5 - bw : cx + 5;
            dc.setColor(Palette.TRACK, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x, top, bw, bh, 12);
            dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawRoundedRectangle(x, top, bw, bh, 12);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + bw / 2, top + bh * 33 / 100, Graphics.FONT_TINY, labels[i], center);
            dc.setColor(Palette.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + bw / 2, top + bh * 74 / 100, Graphics.FONT_XTINY, points[i].format("%d") + " pts", center);
        }
        buttonsTop = top;
    }

    //! "ONE MORE · WED 28 · TRAINING 40 MIN" at `y`, or as much of it as fits there: on the
    //! vivoactive 4's 260 px screen the whole line ran past both edges (ROADMAP #052). The date
    //! goes first, then "One more", then the day; the session itself always stays.
    function header(dc as Graphics.Dc, y as Number, session as String) as Void {
        var more = followUp ? "One more · " : "";
        var name = dayName(day);
        var tries = [more + name + " " + dayNumber(day) + " · " + session, more + name + " · " + session,
                     name + " · " + session, session] as Array<String>;
        // The screen's full width there, less 4 px a side: the line's own 90% margin would cut
        // the vivoactive 5's "TUE 6 · WALK 45 MIN", which fits.
        var room = chord(dc, y).toNumber() - 8;
        var text = tries[tries.size() - 1].toUpper();
        for (var i = 0; i < tries.size(); i++) {
            var upper = tries[i].toUpper();
            if (dc.getTextWidthInPixels(upper, Graphics.FONT_XTINY) <= room) {
                text = upper;
                break;
            }
        }
        line(dc, y, Graphics.FONT_XTINY, text, Palette.DIM);
    }

    //! The round screen's width at `y`.
    function chord(dc as Graphics.Dc, y as Number) as Float {
        var r = dc.getWidth() / 2;
        var dy = (y - dc.getHeight() / 2).abs();
        return dy < r ? (2 * Math.sqrt(r * r - dy * dy)).toFloat() : 0.0;
    }

    //! Centred text at `y`, dropped to the smallest font when it's wider than 90% of the round
    //! screen's chord there.
    function line(dc as Graphics.Dc, y as Number, font as Graphics.FontType, text as String, color as Number) as Void {
        var r = dc.getWidth() / 2;
        if (dc.getTextWidthInPixels(text, font) > (chord(dc, y) * 0.9).toNumber()) {
            font = Graphics.FONT_XTINY;
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(r, y, font, text, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

class QuestionDelegate extends WatchUi.BehaviorDelegate {

    private var _view as QuestionView;

    public function initialize(view as QuestionView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    public function onSelect() as Boolean {
        var q = _view.question;
        var row = _view.row;
        if (q == null || row == null) {
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
            return true;
        }
        var menu = new AnswerMenu(_view, row, q);
        WatchUi.pushView(menu, new AnswerDelegate(_view, q[0]), WatchUi.SLIDE_LEFT);
        return true;
    }

    //! On the No or Yes button: that answer, by the same route as the answer list. Anywhere
    //! else: the answer list.
    public function onTap(event as WatchUi.ClickEvent) as Boolean {
        var q = _view.question;
        var xy = event.getCoordinates();
        if (q != null && _view.row != null && _view.buttonsTop > 0 && xy[1] >= _view.buttonsTop) {
            answerQuestion(_view, xy[0] >= System.getDeviceSettings().screenWidth / 2, q[0]);
            return true;
        }
        return onSelect();
    }
}

//! Saves an answer and moves on: the next question on the same view, or back to where the
//! question was opened from, with a toast of the day's new points. Every answer goes through
//! here, so Confirm and the journal see one route.
function answerQuestion(view as QuestionView, yes as Boolean, line as Number) as Void {
    var saved = Confirm.answer(view.start, yes, line, view.restart);
    view.restart = false;
    view.reload();
    Refresh.all();
    if (!saved) {
        toast("Couldn't save");
        return;
    }
    if (view.question != null) {
        view.followUp = true;
        WatchUi.requestUpdate();
        return;
    }
    WatchUi.popView(WatchUi.SLIDE_RIGHT);
    var row = view.row;
    if (row != null) {
        var checks = new Checks();
        var day = checks.dayOfRow(row);
        toast(dayName(day) + ": " + checks.dayWith(row, false)[Week.D_LOW].format("%d"));
    }
}

//! Yes or no, each saying what it does to the day: "Tue becomes 200", "Tue stays 100", or
//! "Then one more question".
class AnswerMenu extends WatchUi.Menu2 {

    public function initialize(view as QuestionView, row as Array<Number>, question as Array<Number>) {
        Menu2.initialize({:title => "Your answer"});
        var checks = new Checks();
        var line = question[0];
        var day = checks.dayOfRow(row);
        var now = checks.dayWith(row, false)[Week.D_LOW];
        addItem(new WatchUi.MenuItem("Yes, " + line.format("%d") + " or more",
            outcome(checks, row, true, line, view.restart, day, now), :yes, null));
        addItem(new WatchUi.MenuItem("No, under " + line.format("%d"),
            outcome(checks, row, false, line, view.restart, day, now), :no, null));
    }

    function outcome(checks as Checks, row as Array<Number>, yes as Boolean, line as Number, restart as Boolean,
                     day as Number, now as Number) as String {
        var preview = checks.preview(row, yes, line, restart);
        if (preview[1] == 1) {
            return "Then one more question";
        }
        return dayName(day) + (preview[0] != now ? " becomes " : " stays ") + preview[0].format("%d");
    }
}

class AnswerDelegate extends WatchUi.Menu2InputDelegate {

    private var _view as QuestionView;
    private var _line as Number;

    public function initialize(view as QuestionView, line as Number) {
        Menu2InputDelegate.initialize();
        _view = view;
        _line = line;
    }

    public function onSelect(item as MenuItem) as Void {
        // Off the answer list first, then on as a tap would.
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        answerQuestion(_view, item.getId() == :yes, _line);
    }
}
