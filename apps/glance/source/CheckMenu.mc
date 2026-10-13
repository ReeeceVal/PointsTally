import Toybox.Lang;
import Toybox.WatchUi;

//! "Walk 45 min", the name a session goes by in the menus.
function sessionTitle(row as Array<Number>) as String {
    return sportName(row[Store.S_SPORT]) + " " + (row[Store.S_DURATION] / 60).format("%d") + " min";
}

//! "Checked 128+ bpm".
function checkedText(checks as Checks, row as Array<Number>) as String {
    var answer = checks.answerFor(row[Store.S_START]);
    return answer != null ? "Checked " + Confirm.answerText(row, answer, checks.maxHr, true) : "Checked";
}

//! "100-200?" for a tentative session, "0+?" for one with no heart rate, as the day view says.
function rangeText(row as Array<Number>) as String {
    var low = row[Store.S_LOW];
    var high = row[Store.S_HIGH];
    return row[Store.S_HR_SOURCE] == Store.HR_NONE ? pointsText(low, low, high > low) : pointsText(low, high, false);
}

//! Opens what a menu item stands for: [0, start] a question, [1, start] an answered session.
function openSession(id as Array<Number>) as Void {
    if (id[0] == 0) {
        var view = new QuestionView(id[1], false);
        WatchUi.pushView(view, new QuestionDelegate(view), WatchUi.SLIDE_LEFT);
    } else {
        var menu = new AnsweredMenu(id[1]);
        WatchUi.pushView(menu, new AnsweredDelegate(menu), WatchUi.SLIDE_LEFT);
    }
}

//! Every session waiting for an answer in this week and an open last week, newest first, then
//! the answered ones, which can be answered again or cleared until their week freezes.
class CheckMenu extends RefreshMenu {

    public function initialize() {
        RefreshMenu.initialize("To check");
        build();
    }

    function build() as Void {
        var checks = new Checks();
        var pending = checks.pending();
        for (var i = 0; i < pending.size(); i++) {
            var row = pending[i];
            addItem(new WatchUi.MenuItem(sessionTitle(row), when(checks, row) + rangeText(row),
                [0, row[Store.S_START]] as Array<Number>, null));
        }
        var answered = checks.answered();
        for (var i = 0; i < answered.size(); i++) {
            var row = answered[i];
            if (pending.indexOf(row) < 0) {
                addItem(new WatchUi.MenuItem(sessionTitle(row), when(checks, row) + checkedText(checks, row),
                    [1, row[Store.S_START]] as Array<Number>, null));
            }
        }
        if (pending.size() == 0 && answered.size() == 0) {
            addItem(new WatchUi.MenuItem("Nothing to check", null, "none", null));
        }
        recordAppPeak();
    }

    //! "Tue 30: ", before the range or the answer in the sublabel.
    function when(checks as Checks, row as Array<Number>) as String {
        var day = checks.dayOfRow(row);
        return dayName(day) + " " + dayNumber(day) + ": ";
    }
}

class CheckMenuDelegate extends WatchUi.Menu2InputDelegate {

    private var _menu as RefreshMenu;

    public function initialize(menu as RefreshMenu) {
        Menu2InputDelegate.initialize();
        _menu = menu;
    }

    public function onSelect(item as MenuItem) as Void {
        _menu.picked(item);
        var id = item.getId();
        if (id instanceof Array) {
            openSession(id as Array<Number>);
        }
    }
}

//! A day's actions (from the day view): check or re-check its sessions, edit its manual
//! entries, or add one.
class DayActions extends RefreshMenu {

    var day as Number;

    public function initialize(day as Number) {
        RefreshMenu.initialize(dayName(day) + " " + dayDate(day));
        self.day = day;
        build();
    }

    function build() as Void {
        var checks = new Checks();
        var editable = Confirm.editableDays().indexOf(day) >= 0;
        for (var i = 0; i < checks.rows.size(); i++) {
            var row = checks.rows[i];
            if (checks.dayOfRow(row) != day || !editable) {
                continue;
            }
            if (checks.question(row, false) != null) {
                addItem(new WatchUi.MenuItem("Check " + sessionTitle(row),
                    rangeText(row), [0, row[Store.S_START]] as Array<Number>, null));
            } else if (checks.answerFor(row[Store.S_START]) != null) {
                addItem(new WatchUi.MenuItem(sessionTitle(row), checkedText(checks, row),
                    [1, row[Store.S_START]] as Array<Number>, null));
            }
        }
        if (!editable) {
            addItem(new WatchUi.MenuItem("Week closed", "It can no longer change", "none", null));
            return;
        }
        for (var i = 0; i < checks.manual.size(); i++) {
            var entry = checks.manual[i];
            if (entry[Store.M_DAY] == day) {
                addItem(new WatchUi.MenuItem(Manual.label(entry) + "  " + entry[Store.M_POINTS].format("%d"),
                    "Manual entry", Manual.idOf(entry), null));
            }
        }
        addItem(new WatchUi.MenuItem("Add entry", "Gym, class, event", "add", null));
    }
}

class DayActionsDelegate extends WatchUi.Menu2InputDelegate {

    private var _menu as DayActions;

    public function initialize(menu as DayActions) {
        Menu2InputDelegate.initialize();
        _menu = menu;
    }

    public function onSelect(item as MenuItem) as Void {
        _menu.picked(item);
        var id = item.getId();
        if (id instanceof Array) {
            openSession(id as Array<Number>);
        } else if (id instanceof Number) {
            openManualEdit(id);
        } else if ("add".equals(id)) {
            new ManualFlow(_menu.day).start();
        }
    }
}

//! An answered session: ask again from scratch, or forget the answers.
class AnsweredMenu extends RefreshMenu {

    var start as Number;

    public function initialize(start as Number) {
        RefreshMenu.initialize("Checked");
        self.start = start;
        build();
    }

    function build() as Void {
        var checks = new Checks();
        var row = Store.sessionAt(checks.rows, start);
        if (row != null) {
            addItem(new WatchUi.MenuItem(sessionTitle(row), checkedText(checks, row), "info", null));
        }
        addItem(new WatchUi.MenuItem("Answer again", "Start the questions over", "again", null));
        addItem(new WatchUi.MenuItem("Clear", "Use the watch's estimate", "clear", null));
    }
}

class AnsweredDelegate extends WatchUi.Menu2InputDelegate {

    private var _menu as AnsweredMenu;

    public function initialize(menu as AnsweredMenu) {
        Menu2InputDelegate.initialize();
        _menu = menu;
    }

    public function onSelect(item as MenuItem) as Void {
        var id = item.getId();
        if ("again".equals(id)) {
            var view = new QuestionView(_menu.start, true);
            WatchUi.switchToView(view, new QuestionDelegate(view), WatchUi.SLIDE_LEFT);
        } else if ("clear".equals(id)) {
            var cleared = Confirm.clear(_menu.start);
            Refresh.all();
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
            toast(cleared ? "Cleared" : "Couldn't save");
        }
    }
}
