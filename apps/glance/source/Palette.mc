import Toybox.Lang;

//! Every colour the glance and the app draw with (ROADMAP #040), brighter than before and based
//! on the Okabe-Ito colour-blind-safe set. Colour is never the only signal: pending is also
//! outlined and carries a "?", today is also underlined, and what counted says so in words.
//! No other file defines a colour; plain black and white come from Graphics.
(:glance)
module Palette {

    const STEPS = 0x38B6FF;
    //! Today's part of the steps colour.
    const STEPS_TODAY = 0xA6E0FF;
    const SESSION = 0xFF5A1F;
    const MANUAL = 0xE77BD0;
    //! Points still pending an answer (D-033), and every other warning: stale, unknown, "?".
    const PENDING = 0xFFD12E;
    const GOAL = 0x19E3A0;
    //! Past the goal: the second lap, and the glance's tiles once the goal is reached.
    const GOAL_PAST = 0x9BF5D6;
    const TRACK = 0x1E252E;
    const DIM = 0x8D99A8;
}
