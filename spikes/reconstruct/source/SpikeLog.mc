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
//!
//! **What overflows matters.** The buffer used to drop its oldest lines, and a reconstruction
//! logs its raw HR samples before its results: one real session would have pushed out the UAH
//! row and both SensorHistory estimators — including SH-T, the one the glance shows — and left
//! the ActivityMonitor tail behind. So the raw HRS samples are dropped first, oldest first, and
//! only then anything else. The samples are a nice-to-have that says where an error came from;
//! the RECON, BUDGET and UAH lines are the spike's findings (Q12).
//!
//! Measured on the VA5, 20–27 Sep 2026: println from the background **never** reaches the log
//! file, so the buffer is the only record, and the watch keeps only about 5 KB per log file
//! (plus one .BAK). The glance now dumps the buffer whenever it is shown, so the log is
//! recovered without opening the app, and the dump's summary line comes last so it is the last
//! thing to rotate away.
(:background, :glance)
module SpikeLog {

    const KEY_BUFFER = "buf";
    //! Storage allows 8 KB per value. 150 lines of about 60 characters stays well inside it.
    const MAX_BUFFER_LINES = 150;
    const MAX_BUFFER_CHARS = 6000;

    var _pending as Array<String> = [] as Array<String>;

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
        var dropped = trim(buffer);
        buffer = _trimmed;
        _trimmed = [] as Array<String>;
        // Each wake is a fresh process, so the running count lives in Storage, not in a
        // module variable (which restarted at 0 every wake and under-reported every gap).
        var before = Storage.getValue("dropped");
        dropped += before != null ? before as Number : 0;
        // A write that throws would end the wake and lose everything in it, so the failure is
        // printed instead: if this line is in the log file, the direct print works anyway.
        try {
            Storage.setValue(KEY_BUFFER, buffer as Array<Storage.ValueType>);
            if (dropped > 0) {
                Storage.setValue("dropped", dropped);
            }
        } catch (e) {
            System.println("STOREFAIL," + Time.now().value() + ",buf");
        }
    }

    //! Cuts the buffer down to its limits and returns how many lines went, leaving the kept
    //! lines in _trimmed (Monkey C has no tuple return, and a wrapper object in a 64 KB process
    //! is not worth the bytes). HRS sample lines go first, oldest first, because they are
    //! evidence about an error rather than a finding.
    var _trimmed as Array<String> = [] as Array<String>;

    function trim(buffer as Array<String>) as Number {
        var lines = buffer.size();
        var chars = charCount(buffer);
        if (lines <= MAX_BUFFER_LINES && chars <= MAX_BUFFER_CHARS) {
            _trimmed = buffer;
            return 0;
        }
        var drop = new [lines] as Array<Boolean>;
        for (var i = 0; i < lines; i++) {
            drop[i] = false;
        }
        var dropped = 0;
        // The expendable lines first, oldest first ...
        for (var i = 0; i < lines && over(lines - dropped, chars); i++) {
            if (isKind(buffer[i], "HRS,")) {
                drop[i] = true;
                dropped++;
                chars -= buffer[i].length();
            }
        }
        // ... and only then the findings, if that still was not enough.
        for (var i = 0; i < lines && over(lines - dropped, chars); i++) {
            if (!drop[i]) {
                drop[i] = true;
                dropped++;
                chars -= buffer[i].length();
            }
        }
        var kept = [] as Array<String>;
        for (var i = 0; i < lines; i++) {
            if (!drop[i]) {
                kept.add(buffer[i]);
            }
        }
        _trimmed = kept;
        return dropped;
    }

    function over(lines as Number, chars as Number) as Boolean {
        return lines > MAX_BUFFER_LINES || chars > MAX_BUFFER_CHARS;
    }

    function isKind(text as String, prefix as String) as Boolean {
        if (text.length() < prefix.length()) {
            return false;
        }
        // substring is typed as returning null, so the head is bound before it is compared.
        var head = text.substring(0, prefix.length());
        return head != null && head.equals(prefix);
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
        if (buffer.size() == 0) {
            return 0;
        }
        var dropped = Storage.getValue("dropped");
        for (var i = 0; i < buffer.size(); i++) {
            System.println("BUF," + buffer[i]);
        }
        System.println("DUMP," + Time.now().value() + "," + buffer.size() + ","
            + (dropped != null ? dropped : 0));
        try {
            Storage.deleteValue(KEY_BUFFER);
            Storage.deleteValue("dropped");
        } catch (e) {
            System.println("STOREFAIL," + Time.now().value() + ",buf_clear");
        }
        return buffer.size();
    }
}
