import Toybox.Graphics;
import Toybox.Lang;

//! Fewer words for the app's longer lines, for the watches where they don't fit (#022).
(:glance)
module Short {

    //! Data's states and what they shorten to.
    const STATES = [
        ["Connect your phone", "No phone yet"],
        ["No steps received", "No steps"],
        ["Key not accepted", "Key refused"],
        ["Not updated yet", "No data yet"]
    ] as Array<Array<String> >;

    //! `words`, or fewer of them where they're wider than `room` in the smallest font.
    function fit(dc as Graphics.Dc, words as String, room as Number) as String {
        return dc.getTextWidthInPixels(words, Graphics.FONT_XTINY) > room ? of(words) : words;
    }

    //! "Updated 5 h ago" as "5 h ago", "No phone, 5 h ago" as "No phone, 5 h" and
    //! "goal reached, 1200 points" as "reached 1200".
    function of(words as String) as String {
        var length = words.length();
        if (words.find("Updated ") == 0) {
            return words.substring(8, length) as String;
        }
        if (words.find("No phone, ") == 0) {
            return words.substring(0, length - 4) as String;
        }
        if (words.find("goal reached, ") == 0) {
            return "reached " + (words.substring(14, length - 7) as String);
        }
        for (var i = 0; i < STATES.size(); i++) {
            if (STATES[i][0].equals(words)) {
                return STATES[i][1];
            }
        }
        return words;
    }
}
