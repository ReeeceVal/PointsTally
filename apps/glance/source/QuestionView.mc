import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Time;
import Toybox.WatchUi;

//! One yes/no question about a tentative session (D-033, ROADMAP #029):
//!
//!               Tue 29 Sep
//!              Walk 45 min
//!     Average heart rate looked like
//!               ~129 bpm
//!         132 or more earns 200
//!        Check it in the watch's
//!           activity history:
//!          was it 132 or more?
//!             Tap to answer
//!
//! Tap or Start opens the answers. When an answer leaves another line that matters, the same
//! view asks it next ("One more"), so a session needing two answers is settled in one go.
class QuestionView extends WatchUi.View {

    const COLOR_AMBER = 0xFFAA00;
    const COLOR_DIM = 0x999999;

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

    public function initialize(start as Number, restart as Boolean) {
        View.initialize();
        self.start = start;
        self.restart = restart;
        reload();
    }

    function reload() as Void {
        var checks = new Checks();
        maxHr = checks.maxHr;
        row = Store.sessionAt(checks.rows, start);
        var current = row;
        question = current != null ? checks.question(current, restart) : null;
        day = current != null ? checks.dayOfRow(current) : 0;
        recordAppPeak();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var h = dc.getHeight();
        var current = row;
        if (current == null) {
            return;
        }
        var minutes = current[Store.S_DURATION] / 60;
        var what = sportName(current[Store.S_SPORT]);
        line(dc, h * 14 / 100, Graphics.FONT_XTINY, dayName(day) + " " + dayDate(day), COLOR_DIM);
        line(dc, h * 21 / 100, Graphics.FONT_XTINY,
            (followUp ? "One more: " : "") + what + " " + minutes.format("%d") + " min", Graphics.COLOR_WHITE);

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
        var bpm = q[0].format("%d");
        if (current[Store.S_HR_SOURCE] == Store.HR_NONE || current[Store.S_AVG_X10] < 0) {
            line(dc, h * 32 / 100, Graphics.FONT_SMALL, "The watch kept no", Graphics.COLOR_WHITE);
            line(dc, h * 42 / 100, Graphics.FONT_SMALL, "heart rate for it", COLOR_AMBER);
        } else {
            line(dc, h * 32 / 100, Graphics.FONT_SMALL, "Average heart rate looked like", Graphics.COLOR_WHITE);
            // A text font: the number fonts have no "~".
            line(dc, h * 42 / 100, Graphics.FONT_MEDIUM,
                "~" + ((current[Store.S_AVG_X10] + 5) / 10).format("%d") + " bpm", COLOR_AMBER);
        }
        line(dc, h * 53 / 100, Graphics.FONT_SMALL, bpm + " or more earns " + q[2].format("%d"), Graphics.COLOR_WHITE);
        line(dc, h * 62 / 100, Graphics.FONT_XTINY, "Check it in the watch's", COLOR_DIM);
        line(dc, h * 68 / 100, Graphics.FONT_XTINY, "activity history:", COLOR_DIM);
        line(dc, h * 76 / 100, Graphics.FONT_SMALL, "was it " + bpm + " or more?", Graphics.COLOR_WHITE);
        line(dc, h * 87 / 100, Graphics.FONT_XTINY, "Tap to answer", COLOR_AMBER);
    }

    //! Centred text at `y`, dropped to the smallest font when it's wider than the round
    //! screen's chord there.
    function line(dc as Graphics.Dc, y as Number, font as Graphics.FontType, text as String, color as Number) as Void {
        var r = dc.getWidth() / 2;
        var dy = (y - dc.getHeight() / 2).abs();
        var chord = dy < r ? (2 * Math.sqrt(r * r - dy * dy) * 0.9).toNumber() : 0;
        if (dc.getTextWidthInPixels(text, font) > chord) {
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

    public function onTap(event as WatchUi.ClickEvent) as Boolean {
        return onSelect();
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
        var saved = Confirm.answer(_view.start, item.getId() == :yes, _line, _view.restart);
        _view.restart = false;
        _view.reload();
        Refresh.all();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        if (!saved) {
            toast("Couldn't save");
            return;
        }
        if (_view.question != null) {
            _view.followUp = true;
            WatchUi.requestUpdate();
            return;
        }
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        var row = _view.row;
        if (row != null) {
            var checks = new Checks();
            var day = checks.dayOfRow(row);
            toast(dayName(day) + ": " + checks.dayWith(row, false)[Week.D_LOW].format("%d"));
        }
    }
}
