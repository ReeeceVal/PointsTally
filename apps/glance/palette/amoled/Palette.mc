import Toybox.Lang;

//! Every colour the glance and the app draw with: the set from before #040, which #047 brought
//! back. Colour is never the only signal: pending is also outlined and carries a "?", and today
//! is also underlined. No other file defines a colour; plain black and white come from Graphics.
//! The purple glance panel is the watch's preset theme (TallyApp.getGlanceTheme), not one of these.
//! This is the set for full-colour screens; MIP screens get ../mip/Palette.mc instead, through
//! monkey.jungle (#042). Change a colour in both.
(:glance)
module Palette {

    //! Steps: the day columns and the day list's icon.
    const STEPS = 0x3399FF;
    //! The week's points before today: the glance's tiles and the week ring.
    const WEEK = 0x0077CC;
    //! Today's points: the glance's tiles, and the day list's step hint.
    const TODAY = 0x55BBFF;
    const SESSION = 0xFF8800;
    const MANUAL = 0xAA66FF;
    //! Points still pending an answer (D-033), drawn as outlines, and every other warning:
    //! stale, unknown, "?".
    const PENDING = 0xFFAA00;
    const GOAL = 0x00AA44;
    //! Today's part once the goal is reached: the glance's tiles and total.
    const GOAL_TODAY = 0x55DD88;
    //! Past the goal: the ring's second lap, and the week view's total and line once reached.
    const SECOND_LAP = 0x88EEAA;
    const TRACK = 0x2A2A2A;
    const DIM = 0x999999;
}
