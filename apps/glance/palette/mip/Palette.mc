import Toybox.Lang;

//! The colours for MIP screens (the fenix 7X, ROADMAP #042), chosen through monkey.jungle in
//! place of ../amoled/Palette.mc. A MIP screen has four levels per channel (0x00, 0x55, 0xAA,
//! 0xFF), and the watch draws each colour as the nearest of them. Two of the full-colour set
//! collapse there: SESSION's orange becomes PENDING's amber, and TRACK becomes black, which
//! hid the ring's track and the glance's empty tiles. Those two are set here to levels the
//! screen has; the rest are the full-colour values, which stay distinct. Change a colour in both.
(:glance)
module Palette {

    //! Steps: the day columns and the day list's icon.
    const STEPS = 0x3399FF;
    //! The week's points before today: the glance's tiles and the week ring.
    const WEEK = 0x0077CC;
    //! Today's points: the glance's tiles, and the day list's step hint.
    const TODAY = 0x55BBFF;
    //! Redder than the full-colour 0xFF8800, which shows as PENDING's amber on MIP.
    const SESSION = 0xFF5500;
    const MANUAL = 0xAA66FF;
    //! Points still pending an answer (D-033), drawn as outlines, and every other warning:
    //! stale, unknown, "?".
    const PENDING = 0xFFAA00;
    const GOAL = 0x00AA44;
    //! Today's part once the goal is reached: the glance's tiles and total.
    const GOAL_TODAY = 0x55DD88;
    //! Past the goal: the ring's second lap, and the week view's total and line once reached.
    const SECOND_LAP = 0x88EEAA;
    //! The darkest grey MIP has; the full-colour 0x2A2A2A shows as black.
    const TRACK = 0x555555;
    const DIM = 0x999999;
}
