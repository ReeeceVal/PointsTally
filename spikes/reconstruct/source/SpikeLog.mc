import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;

//! Every spike record is one CSV line, written with System.println so it lands in
//! GARMIN/Apps/LOGS/RECONSPIKE.TXT (that file must already exist on the watch, as for the
//! field's log). tools/spike_reconstruct.py parses these lines.
//!
//! It is unknown whether println from a *background* process reaches the log file at all, so
//! every line is also kept in a capped Storage buffer that the foreground dumps when opened,
//! prefixed "BUF,". If the direct lines are there, the dump is harmless duplication; if they
//! are not, the buffer is the only record. Day one on the watch decides which (ROADMAP #027).
//!
//! Lines are gathered in memory during a wake and written to Storage once, because a background
//! process has 64 KB and 30 s, and a Storage write per line would spend both.
(:background)
module SpikeLog {

    const KEY_BUFFER = "buf";
    //! Storage allows 8 KB per value. 150 lines of about 60 characters stays well inside it.
    const MAX_BUFFER_LINES = 150;
    const MAX_BUFFER_CHARS = 6000;

    var _pending as Array<String> = [] as Array<String>;
    //! Lines dropped because the buffer was full, reported by DUMP so a gap is never silent.
    var _dropped as Number = 0;

    function line(text as String) as Void {
        System.println(text);
        _pending.add(text);
    }

    //! Appends this wake's lines to the Storage buffer. Called once before the task exits.
    function flush() as Void {
        if (_pending.size() == 0) {
            return;
        }
        var buffer = load();
        for (var i = 0; i < _pending.size(); i++) {
            buffer.add(_pending[i]);
        }
        _pending = [] as Array<String>;
        var dropped = 0;
        while (buffer.size() > MAX_BUFFER_LINES || charCount(buffer) > MAX_BUFFER_CHARS) {
            buffer = buffer.slice(1, null);  // oldest first out
            dropped++;
        }
        _dropped += dropped;
        Storage.setValue(KEY_BUFFER, buffer as Array<Storage.ValueType>);
        if (dropped > 0) {
            Storage.setValue("dropped", _dropped);
        }
    }

    function load() as Array<String> {
        var value = Storage.getValue(KEY_BUFFER);
        if (value == null) {
            return [] as Array<String>;
        }
        return value as Array<String>;
    }

    function charCount(buffer as Array<String>) as Number {
        var n = 0;
        for (var i = 0; i < buffer.size(); i++) {
            n += buffer[i].length();
        }
        return n;
    }

    //! Prints the buffered lines with a "BUF," prefix and clears it. The foreground calls this,
    //! where println is known to reach the log file.
    function dump() as Number {
        var buffer = load();
        var dropped = Storage.getValue("dropped");
        System.println("DUMP," + Time.now().value() + "," + buffer.size() + ","
            + (dropped != null ? dropped : 0));
        for (var i = 0; i < buffer.size(); i++) {
            System.println("BUF," + buffer[i]);
        }
        Storage.deleteValue(KEY_BUFFER);
        Storage.deleteValue("dropped");
        return buffer.size();
    }
}
