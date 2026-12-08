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
//! So: every line goes into a ring of Storage pages, tagged with a tier. Each line has a
//! sequence number, and the foreground and the glance print only the lines added since the last
//! print, so in normal use each line reaches the text log exactly once and nothing is printed
//! when nothing happened. "Write log" in the settings reprints the whole journal.
//!
//! Why pages (ROADMAP journal-memory): the journal used to be one value, loaded and written back
//! whole by every flush. Loading costs about 1.65 bytes a character (measured 29 Oct), and with
//! a 4.5 K journal, background wakes began to die of Out Of Memory in that write. Now a flush
//! loads and writes only the newest page, and a full ring drops its oldest page whole.
//!
//! Stored entry: "<tier><seq>|<line>". The line itself is what reaches the log file, so the PC
//! tools parse the same RECON lines as before.
(:background, :glance)
module Journal {

    //! The old single-value journal: printed once by print(), then deleted. Never loaded in the
    //! background, where loading it whole is what ran out of memory.
    const KEY = "jnl";
    //! The newest page's number, counting up forever; page n is stored at pageKey(n).
    const KEY_PAGE = "jpage";
    const KEY_SEQ = "jseq";
    const KEY_PRINTED = "jprinted";
    //! The old evicted counter, deleted with the old journal: the JOURNAL line now works the
    //! count out from the sequence number.
    const KEY_EVICTED = "jevicted";
    const PAGES = 4;
    //! 6,000 characters in all, as the single value had. A full page loads as about 2.5 KB.
    const PAGE_CHARS = 1500;

    enum {
        T_RESULT = 1,   // RECON, WEEK, STEPS: what the app concluded
        T_PROBLEM = 2,  // ABANDON, STOREFAIL, REGISTER_FAIL, KILLED: what went wrong
        T_DIAG = 3      // COMPLETED, UAH, CHUNK, MAXHR, MIGRATE: how it got there
    }

    //! This process's new lines, written to Storage once by flush().
    var _pending as Array<String> = [] as Array<String>;
    //! Tests only: print() adds its lines here instead of printing them.
    var printedForTest as Array<String>? = null;

    function result(line as String) as Void {
        _pending.add(T_RESULT.toString() + line);
    }

    function problem(line as String) as Void {
        _pending.add(T_PROBLEM.toString() + line);
    }

    function diag(line as String) as Void {
        _pending.add(T_DIAG.toString() + line);
    }

    //! Adds this process's lines to the newest page, numbered. A line that would take the page
    //! past PAGE_CHARS starts the next page, which overwrites the oldest.
    function flush() as Void {
        if (_pending.size() == 0) {
            return;
        }
        var n = Store.number(KEY_PAGE, 0);
        var entries = page(n);
        var chars = 0;
        for (var i = 0; i < entries.size(); i++) {
            chars += entries[i].length();
        }
        var seq = Store.number(KEY_SEQ, 0);
        try {
            for (var i = 0; i < _pending.size(); i++) {
                var text = _pending[i];
                seq++;
                var entry = part(text, 0, 1) + seq + "|" + part(text, 1, text.length());
                if (chars + entry.length() > PAGE_CHARS && entries.size() > 0) {
                    Storage.setValue(pageKey(n), entries as Array<Storage.ValueType>);
                    n++;
                    entries = [] as Array<String>;
                    chars = 0;
                }
                entries.add(entry);
                chars += entry.length();
            }
            Storage.setValue(pageKey(n), entries as Array<Storage.ValueType>);
            Storage.setValue(KEY_PAGE, n);
            Storage.setValue(KEY_SEQ, seq);
        } catch (e) {
            // Printed in case this is the foreground, where println reaches the file.
            System.println("STOREFAIL," + Clock.now().value() + ",journal");
        }
        _pending = [] as Array<String>;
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

    //! Walks the old single value while it is still there, then the pages oldest first, one in
    //! memory at a time.
    function print(all as Boolean) as Void {
        var printed = Store.number(KEY_PRINTED, 0);
        var n = Store.number(KEY_PAGE, -1);
        var from = n - PAGES + 1;
        if (from < 0) {
            from = 0;
        }
        var first = -1;
        var last = printed;
        var stored = 0;
        var hadOld = false;
        for (var p = from - 1; p <= n; p++) {
            var value = Storage.getValue(p < from ? KEY : pageKey(p));
            if (value == null) {
                continue;
            }
            hadOld = hadOld || p < from;
            var entries = value as Array<String>;
            stored += entries.size();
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
                say(part(entry, bar + 1, entry.length()));
                if (first < 0) {
                    first = seq;
                }
                if (seq > last) {
                    last = seq;
                }
            }
        }
        if (hadOld) {
            // Its new lines were printed above.
            Storage.deleteValue(KEY);
            Storage.deleteValue(KEY_EVICTED);
        }
        if (last != printed) {
            Store.put(KEY_PRINTED, last);
        }
        if (first < 0 && !all) {
            return;
        }
        say(Health.line());
        // The last column, lines evicted: every line ever numbered, less the ones still stored.
        say("JOURNAL," + Clock.now().value() + "," + first + "," + last + ","
            + (Store.number(KEY_SEQ, 0) - stored));
    }

    function say(line as String) as Void {
        var sink = printedForTest;
        if (sink != null) {
            sink.add(line);
        } else {
            System.println(line);
        }
    }

    //! substring, which is typed as nullable, as a String.
    function part(text as String, from as Number, to as Number) as String {
        var piece = text.substring(from, to);
        return piece != null ? piece : "";
    }

    function pageKey(n as Number) as String {
        return KEY + (n % PAGES);
    }

    //! Page n's entries.
    function page(n as Number) as Array<String> {
        var value = Storage.getValue(pageKey(n));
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
        // history-walk-cap, appended the same way:
        H_HISTORY,        // history entries the last walk saw; over Rebuild.MAX_HISTORY_WALK = cut short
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
    //! lands at its index and the version stays the last column. The version carries the build
    //! (dev-channel): "1.0.1+dev.3f2a9c1", "1.0.1+beta" or "1.0.1+release".
    function line() as String {
        var values = values();
        var text = "HEALTH," + Clock.now().value();
        for (var i = 0; i < values.size(); i++) {
            text += "," + values[i];
        }
        text += "," + Build.logged();
        return text;
    }
}
