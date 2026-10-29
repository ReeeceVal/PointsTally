import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;

//! The app's record of what it did, kept in Storage and copied to the text log a little at a
//! time (ROADMAP #016, the log half of #032).
//!
//! Why not just println: measured on the VA5 (#027), println from a background process never
//! reaches the log file, and the file keeps only about 5 KB plus one .BAK. The spike buffered
//! every line in Storage and dumped the whole buffer, plus a GLANCE line, every time the glance
//! was shown; 64 GLANCE lines took most of a pull's log, and days of findings rotated away.
//!
//! So: every line goes into one Storage value with a byte budget, tagged with a tier. Over
//! budget, diagnostics go first (oldest first), then problems, and results last. Each line has
//! a sequence number, and the foreground and the glance print only the lines added since the
//! last print, so in normal use each line reaches the text log exactly once and nothing is
//! printed when nothing happened. "Write log" in the settings reprints the whole journal.
//!
//! Stored entry: "<tier><seq>|<line>". The line itself is what reaches the log file, so the PC
//! tools parse the same RECON lines as before.
(:background, :glance)
module Journal {

    const KEY = "jnl";
    const KEY_SEQ = "jseq";
    const KEY_PRINTED = "jprinted";
    const KEY_EVICTED = "jevicted";
    //! Storage allows 8 KB per value.
    const BUDGET_CHARS = 6000;

    enum {
        T_RESULT = 1,   // RECON, WEEK, STEPS: what the app concluded
        T_PROBLEM = 2,  // ABANDON, STOREFAIL, REGISTER_FAIL, KILLED: what went wrong
        T_DIAG = 3      // COMPLETED, UAH, CHUNK, MAXHR, MIGRATE: how it got there
    }

    //! This process's new lines, written to Storage once by flush().
    var _pending as Array<String> = [] as Array<String>;

    function result(line as String) as Void {
        _pending.add(T_RESULT.toString() + line);
    }

    function problem(line as String) as Void {
        _pending.add(T_PROBLEM.toString() + line);
    }

    function diag(line as String) as Void {
        _pending.add(T_DIAG.toString() + line);
    }

    //! Adds this process's lines to the stored journal, numbered, and trims it to budget.
    function flush() as Void {
        if (_pending.size() == 0) {
            return;
        }
        var entries = load();
        var seq = Store.number(KEY_SEQ, 0);
        for (var i = 0; i < _pending.size(); i++) {
            var text = _pending[i];
            seq++;
            entries.add(part(text, 0, 1) + seq + "|" + part(text, 1, text.length()));
        }
        _pending = [] as Array<String>;
        var kept = trim(entries, BUDGET_CHARS);
        var evicted = entries.size() - kept.size();
        try {
            Storage.setValue(KEY, kept as Array<Storage.ValueType>);
            Storage.setValue(KEY_SEQ, seq);
            if (evicted > 0) {
                Storage.setValue(KEY_EVICTED, Store.number(KEY_EVICTED, 0) + evicted);
            }
        } catch (e) {
            // Printed in case this is the foreground, where println reaches the file.
            System.println("STOREFAIL," + Clock.now().value() + ",journal");
        }
    }

    //! The entries that fit `budget` characters: diagnostics are dropped first, oldest first,
    //! then problems, then results.
    function trim(entries as Array<String>, budget as Number) as Array<String> {
        var chars = 0;
        for (var i = 0; i < entries.size(); i++) {
            chars += entries[i].length();
        }
        if (chars <= budget) {
            return entries;
        }
        var drop = new [entries.size()] as Array<Boolean>;
        for (var tier = T_DIAG; tier >= T_RESULT && chars > budget; tier--) {
            var tag = tier.toString();
            for (var i = 0; i < entries.size() && chars > budget; i++) {
                if (drop[i] != true && part(entries[i], 0, 1).equals(tag)) {
                    drop[i] = true;
                    chars -= entries[i].length();
                }
            }
        }
        var kept = [] as Array<String>;
        for (var i = 0; i < entries.size(); i++) {
            if (drop[i] != true) {
                kept.add(entries[i]);
            }
        }
        return kept;
    }

    //! Prints the lines added since the last print, then a HEALTH and a JOURNAL line. Nothing
    //! at all when there is nothing new. Only the foreground and the glance call this.
    function printNew() as Void {
        print(false);
    }

    //! Prints the whole journal, for "Write log" just before a pull.
    function printAll() as Void {
        print(true);
    }

    function print(all as Boolean) as Void {
        var printed = Store.number(KEY_PRINTED, 0);
        var entries = load();
        var first = -1;
        var last = printed;
        for (var i = 0; i < entries.size(); i++) {
            var entry = entries[i];
            var bar = entry.find("|");
            if (bar == null) {
                continue;
            }
            var seq = part(entry, 1, bar).toNumber();
            if (seq == null || (!all && seq <= printed)) {
                continue;
            }
            System.println(part(entry, bar + 1, entry.length()));
            if (first < 0) {
                first = seq;
            }
            if (seq > last) {
                last = seq;
            }
        }
        if (first < 0 && !all) {
            return;
        }
        System.println(Health.line());
        System.println("JOURNAL," + Clock.now().value() + "," + first + "," + last + ","
            + Store.number(KEY_EVICTED, 0));
        if (last != printed) {
            Store.put(KEY_PRINTED, last);
        }
    }

    //! substring, which is typed as nullable, as a String.
    function part(text as String, from as Number, to as Number) as String {
        var piece = text.substring(from, to);
        return piece != null ? piece : "";
    }

    function load() as Array<String> {
        var value = Storage.getValue(KEY);
        return value != null ? value as Array<String> : [] as Array<String>;
    }
}

//! Counters that say whether the app is keeping up, kept apart from the journal so they are
//! never evicted. Printed as a HEALTH line with every journal print; ROADMAP #032's health
//! screen reads them. One Storage write per process, in save().
(:background, :glance)
module Health {

    const KEY = "health";

    enum {
        H_LAST_WAKE,      // epoch of the last rebuild wake
        H_TRIGGER,        // what woke it: Rebuild.TRIGGER_*
        H_WAKES,
        H_CHUNKS,         // HR history chunks read
        H_ABANDONS,       // rebuilds given up as unknown
        H_STORE_FAILS,
        H_NEWEST,         // start epoch of the newest activity seen in the history
        H_GLANCE_PEAK,    // bytes
        H_BG_PEAK,        // bytes, background wakes only
        H_BG_MS,          // the longest background wake
        // ROADMAP #032 part B, appended so older counter arrays still load (missing reads as 0):
        H_KILLED,         // wakes that never finished: killed by the watchdog, or crashed
        H_WAITING,        // activities in the history with no session row, at the last count
        H_APP_PEAK,       // bytes, the app's own screens
        H_SIZE
    }

    var _values as Array<Number>? = null;

    function values() as Array<Number> {
        var values = _values;
        if (values == null) {
            var stored = Storage.getValue(KEY);
            values = stored != null ? stored as Array<Number> : [] as Array<Number>;
            while (values.size() < H_SIZE) {
                values.add(0);
            }
            _values = values;
        }
        return values;
    }

    function set(index as Number, value as Number) as Void {
        values()[index] = value;
    }

    function bump(index as Number) as Void {
        values()[index] += 1;
    }

    //! Raises the counter to `value`; returns whether it rose.
    function atLeast(index as Number, value as Number) as Boolean {
        var values = values();
        if (value <= values[index]) {
            return false;
        }
        values[index] = value;
        return true;
    }

    function save() as Void {
        var values = _values;
        if (values != null) {
            Store.put(KEY, values as Array<Storage.ValueType>);
        }
    }

    //! The counters, then the version (ROADMAP #046) last, so a counter appended later still
    //! lands at its index and the version stays the last column.
    function line() as String {
        var values = values();
        var text = "HEALTH," + Clock.now().value();
        for (var i = 0; i < values.size(); i++) {
            text += "," + values[i];
        }
        text += "," + Version.VERSION;
        return text;
    }
}
