import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;

//! Manual sessions (D-034, ROADMAP #029): points the watch can't see, such as a gym check-in,
//! entered on the watch as a day, a points amount and a label. Each competes for its day like
//! any other session (Week.day already takes them), and is marked as manual wherever it shows.
//! The amount isn't checked against the rules: it's whatever the programme awarded.
//!
//! Only the foreground writes Store.KEY_MANUAL, so a background wake can't lose an entry.
module Manual {

    //! The amounts on offer (agreed 1 Oct 2026). One list, so it can be widened later; a much
    //! longer one would move to a Picker over NumberRange, as the settings do.
    const POINTS = [50, 100, 200, 300] as Array<Number>;
    const DEFAULT_POINTS = 100;
    //! Append-only: a stored label is an index into this list, so an entry never changes
    //! meaning. Generic words only.
    const LABELS = ["Gym", "Class", "Event", "Other"] as Array<String>;
    //! Sixteen days of entries is plenty; this keeps the Storage value small.
    const MAX_ENTRIES = 30;

    function label(entry as Array<Number>) as String {
        var id = entry[Store.M_LABEL];
        return id >= 0 && id < LABELS.size() ? LABELS[id] : "Manual";
    }

    function idOf(entry as Array<Number>) as Number {
        return entry.size() > Store.M_ID ? entry[Store.M_ID] : entry[Store.M_DAY];
    }

    function find(entries as Array<Array<Number>>, id as Number) as Number {
        for (var i = 0; i < entries.size(); i++) {
            if (idOf(entries[i]) == id) {
                return i;
            }
        }
        return -1;
    }

    //! The entries on days that can still change, newest day first.
    function editable() as Array<Array<Number>> {
        var days = Confirm.editableDays();
        var entries = Store.manual();
        var found = [] as Array<Array<Number>>;
        for (var d = 0; d < days.size(); d++) {
            for (var i = entries.size() - 1; i >= 0; i--) {
                if (entries[i][Store.M_DAY] == days[d]) {
                    found.add(entries[i]);
                }
            }
        }
        return found;
    }

    //! Adds an entry. False when there are too many or it couldn't be stored.
    function add(day as Number, points as Number, labelId as Number) as Boolean {
        var entries = kept(Store.manual());
        if (entries.size() >= MAX_ENTRIES || Confirm.editableDays().indexOf(day) < 0) {
            return false;
        }
        var id = Clock.now().value();
        while (find(entries, id) >= 0) {
            id++;
        }
        var entry = [day, points, labelId, id] as Array<Number>;
        entries.add(entry);
        return save(entries, "add", entry);
    }

    //! Changes an entry's day, points and label, keeping its id.
    function edit(id as Number, day as Number, points as Number, labelId as Number) as Boolean {
        var entries = kept(Store.manual());
        var index = find(entries, id);
        var days = Confirm.editableDays();
        if (index < 0 || days.indexOf(day) < 0 || days.indexOf(entries[index][Store.M_DAY]) < 0) {
            return false;
        }
        var entry = [day, points, labelId, id] as Array<Number>;
        entries[index] = entry;
        return save(entries, "edit", entry);
    }

    function remove(id as Number) as Boolean {
        var entries = kept(Store.manual());
        var index = find(entries, id);
        if (index < 0 || Confirm.editableDays().indexOf(entries[index][Store.M_DAY]) < 0) {
            return false;
        }
        var entry = entries[index];
        entries.remove(entry);
        return save(entries, "delete", entry);
    }

    //! MANUAL,<now>,<id>,<add|edit|delete>,<day_start>,<points>,<label_id>
    function save(entries as Array<Array<Number>>, action as String, entry as Array<Number>) as Boolean {
        if (!Store.put(Store.KEY_MANUAL, entries as Array<Storage.ValueType>)) {
            Rebuild.storeFail("manual");
            Confirm.finish();
            return false;
        }
        Week.update();
        Journal.result("MANUAL," + Clock.now().value() + "," + idOf(entry) + "," + action + ","
            + entry[Store.M_DAY] + "," + entry[Store.M_POINTS] + "," + entry[Store.M_LABEL]);
        Confirm.finish();
        return true;
    }

    //! The entries whose day is still inside the rows' keep period.
    function kept(entries as Array<Array<Number>>) as Array<Array<Number>> {
        var cutoff = Clock.today().value() - Store.KEEP_SEC;
        var kept = [] as Array<Array<Number>>;
        for (var i = 0; i < entries.size(); i++) {
            if (entries[i][Store.M_DAY] > cutoff) {
                kept.add(entries[i]);
            }
        }
        return kept;
    }

    //! The manual entry worth `points` on `day`, for naming what counted.
    function counted(day as Number, points as Number) as Array<Number>? {
        var entries = Store.manual();
        for (var i = 0; i < entries.size(); i++) {
            if (entries[i][Store.M_DAY] == day && entries[i][Store.M_POINTS] == points) {
                return entries[i];
            }
        }
        return null;
    }
}
