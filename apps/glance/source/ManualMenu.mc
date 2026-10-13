import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

//! "Today", "Yesterday", "Wed 1 Oct".
function dayLabel(day as Number) as String {
    var today = Clock.today().value();
    if (day == today) {
        return "Today";
    }
    if (day == today - Week.DAY) {
        return "Yesterday";
    }
    return dayName(day) + " " + dayDate(day);
}

//! The days a manual entry can go on, as a ChoiceMenu.
function dayChoice(current as Number, onPick as Method(value as Number) as Void) as Void {
    var days = Confirm.editableDays();
    var labels = [] as Array<String>;
    for (var i = 0; i < days.size(); i++) {
        labels.add(dayLabel(days[i]));
    }
    WatchUi.pushView(new ChoiceMenu("Day", labels, days, current), new ChoiceDelegate(onPick), WatchUi.SLIDE_LEFT);
}

function labelChoice(current as Number) as ChoiceMenu {
    var values = [] as Array<Number>;
    for (var i = 0; i < Manual.LABELS.size(); i++) {
        values.add(i);
    }
    return new ChoiceMenu("Label", Manual.LABELS, values, current);
}

function pointsChoice(current as Number) as ChoiceMenu {
    var labels = [] as Array<String>;
    for (var i = 0; i < Manual.POINTS.size(); i++) {
        labels.add(Manual.POINTS[i].format("%d"));
    }
    return new ChoiceMenu("Points", labels, Manual.POINTS, current);
}

function openManualEdit(id as Number) as Void {
    var menu = new ManualEditMenu(id);
    WatchUi.pushView(menu, new ManualEditDelegate(menu), WatchUi.SLIDE_LEFT);
}

//! Adding an entry: day (unless it came from a day), then label, then points. Each step
//! replaces the last, so Back from any of them returns to where the user started.
class ManualFlow {

    var day as Number;
    var label as Number = 0;

    //! `day` is -1 to ask for it.
    public function initialize(day as Number) {
        self.day = day;
    }

    function start() as Void {
        if (day < 0) {
            dayChoice(Clock.today().value(), method(:onDay));
        } else {
            WatchUi.pushView(labelChoice(0), new ChoiceDelegate(method(:onLabel)), WatchUi.SLIDE_LEFT);
        }
    }

    function onDay(value as Number) as Void {
        day = value;
        WatchUi.switchToView(labelChoice(0), new ChoiceDelegate(method(:onLabel)), WatchUi.SLIDE_LEFT);
    }

    function onLabel(value as Number) as Void {
        label = value;
        WatchUi.switchToView(pointsChoice(Manual.DEFAULT_POINTS), new ChoiceDelegate(method(:onPoints)), WatchUi.SLIDE_LEFT);
    }

    function onPoints(value as Number) as Void {
        var count = Store.manual().size();
        var saved = Manual.add(day, value, label);
        Refresh.all();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        if (saved) {
            toast(Manual.LABELS[label] + " " + value.format("%d") + " added");
        } else {
            toast(count >= Manual.MAX_ENTRIES ? "Too many entries" : "Couldn't save");
        }
    }
}

//! Every manual entry that can still change, newest day first, after "Add entry".
class ManualMenu extends RefreshMenu {

    public function initialize() {
        RefreshMenu.initialize("Manual entries");
        build();
    }

    function build() as Void {
        addItem(new WatchUi.MenuItem("Add entry", "Gym, class, event", "add", null));
        var entries = Manual.editable();
        for (var i = 0; i < entries.size(); i++) {
            var entry = entries[i];
            var day = entry[Store.M_DAY];
            addItem(new WatchUi.MenuItem(dayName(day) + " " + dayNumber(day) + "  " + Manual.label(entry),
                entry[Store.M_POINTS].format("%d") + " points", Manual.idOf(entry), null));
        }
        recordAppPeak();
    }
}

class ManualMenuDelegate extends WatchUi.Menu2InputDelegate {

    private var _menu as ManualMenu;

    public function initialize(menu as ManualMenu) {
        Menu2InputDelegate.initialize();
        _menu = menu;
    }

    public function onSelect(item as MenuItem) as Void {
        _menu.picked(item);
        var id = item.getId();
        if (id instanceof Number) {
            openManualEdit(id);
        } else {
            new ManualFlow(-1).start();
        }
    }
}

//! One entry: change its day, label or points, or delete it.
class ManualEditMenu extends RefreshMenu {

    var id as Number;
    //! [day, points, label, id], or null once it's gone.
    var entry as Array<Number>? = null;

    public function initialize(id as Number) {
        RefreshMenu.initialize("Manual entry");
        self.id = id;
        build();
    }

    function build() as Void {
        var entries = Store.manual();
        var index = Manual.find(entries, id);
        entry = index >= 0 ? entries[index] : null;
        var current = entry;
        if (current == null) {
            addItem(new WatchUi.MenuItem("Deleted", null, "none", null));
            return;
        }
        addItem(new WatchUi.MenuItem("Day", dayLabel(current[Store.M_DAY]), "day", null));
        addItem(new WatchUi.MenuItem("Label", Manual.label(current), "label", null));
        addItem(new WatchUi.MenuItem("Points", current[Store.M_POINTS].format("%d"), "points", null));
        addItem(new WatchUi.MenuItem("Delete", null, "delete", null));
    }

    function save(day as Number, points as Number, label as Number) as Void {
        var saved = Manual.edit(id, day, points, label);
        Refresh.all();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        if (!saved) {
            toast("Couldn't save");
        }
    }

    function onDay(value as Number) as Void {
        var current = entry;
        if (current != null) {
            save(value, current[Store.M_POINTS], current[Store.M_LABEL]);
        }
    }

    function onLabel(value as Number) as Void {
        var current = entry;
        if (current != null) {
            save(current[Store.M_DAY], current[Store.M_POINTS], value);
        }
    }

    function onPoints(value as Number) as Void {
        var current = entry;
        if (current != null) {
            save(current[Store.M_DAY], value, current[Store.M_LABEL]);
        }
    }

    //! 1 deletes, 0 keeps. A menu rather than WatchUi.Confirmation, so both views can be popped.
    function onDelete(value as Number) as Void {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        if (value != 1) {
            return;
        }
        var removed = Manual.remove(id);
        Refresh.all();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        toast(removed ? "Deleted" : "Couldn't save");
    }
}

class ManualEditDelegate extends WatchUi.Menu2InputDelegate {

    private var _menu as ManualEditMenu;

    public function initialize(menu as ManualEditMenu) {
        Menu2InputDelegate.initialize();
        _menu = menu;
    }

    public function onSelect(item as MenuItem) as Void {
        var current = _menu.entry;
        if (current == null) {
            return;
        }
        _menu.picked(item);
        var id = item.getId();
        if ("day".equals(id)) {
            dayChoice(current[Store.M_DAY], _menu.method(:onDay));
        } else if ("label".equals(id)) {
            WatchUi.pushView(labelChoice(current[Store.M_LABEL]), new ChoiceDelegate(_menu.method(:onLabel)),
                WatchUi.SLIDE_LEFT);
        } else if ("points".equals(id)) {
            WatchUi.pushView(pointsChoice(current[Store.M_POINTS]), new ChoiceDelegate(_menu.method(:onPoints)),
                WatchUi.SLIDE_LEFT);
        } else if ("delete".equals(id)) {
            var title = "Delete " + Manual.label(current) + " " + current[Store.M_POINTS].format("%d") + "?";
            WatchUi.pushView(new ChoiceMenu(title, ["Delete", "Keep"] as Array<String>, [1, 0] as Array<Number>, -1),
                new ChoiceDelegate(_menu.method(:onDelete)), WatchUi.SLIDE_LEFT);
        }
    }
}
