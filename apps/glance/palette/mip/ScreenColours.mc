import Toybox.Lang;

//! The colours of ../../source/Palette.mc that depend on the screen, for MIP screens (the
//! fenix 7X, ROADMAP #042), chosen through monkey.jungle in place of ../amoled/. A MIP screen has
//! four levels per channel (0x00, 0x55, 0xAA, 0xFF), and the watch draws each colour as the
//! nearest of them. Two of the full-colour set collapse there: SESSION's orange becomes PENDING's
//! amber, and TRACK becomes black, which hid the ring's track and the glance's empty tiles. These
//! are levels the screen has; the rest of the palette stays distinct on MIP.
(:glance)
module Palette {

    //! Redder than the full-colour 0xFF8800, which shows as PENDING's amber on MIP.
    const SESSION = 0xFF5500;
    //! The darkest grey MIP has; the full-colour 0x2A2A2A shows as black.
    const TRACK = 0x555555;
}
