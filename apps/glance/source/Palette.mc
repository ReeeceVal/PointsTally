import Toybox.Lang;

//! Every colour the glance and the app draw with: the set from before #040, which #047 brought
//! back. Colour is never the only signal: pending is also outlined and carries a "?", and today
//! is also underlined. No other file defines a colour; plain black and white come from Graphics.
//! The purple glance panel is the watch's preset theme (TallyApp.getGlanceTheme), not one of these.
//! SESSION and TRACK depend on the screen, so they are in palette/<screen>/ScreenColours.mc,
//! chosen through monkey.jungle (#042).
(:glance)
module Palette {

    //! Steps: the day columns and the day list's icon.
    const STEPS = 0x3399FF;
    //! The week's points before today: the glance's tiles and the week ring.
    const WEEK = 0x0077CC;
    //! Today's points: the glance's tiles, and the question view's estimate.
    const TODAY = 0x55BBFF;
    const MANUAL = 0xAA66FF;
    //! Once the goal is met: the glance's tiles and the widget's ring (goal-met-colour). The
    //! manual entries' purple, by choice, never shown beside them.
    const GOAL_MET = MANUAL;
    //! Points still pending an answer (D-033), drawn as outlines, and every other warning:
    //! stale, unknown, "?".
    const PENDING = 0xFFAA00;
    //! The week view's ring, mark and burst once the goal is reached.
    const GOAL = 0x00AA44;
    //! The glance's total once the goal is reached.
    const GOAL_TODAY = 0x55DD88;
    //! Past the goal: the ring's second lap, and the week view's total and line once reached.
    const SECOND_LAP = 0x88EEAA;
    const DIM = 0x999999;
}
