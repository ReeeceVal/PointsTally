import Toybox.Lang;

//! ../standard/GlanceLayout.mc for the Forerunner 165 and 165 Music. Their glance is 124 px tall
//! from the top of the screen, so at 33% the tops of the text's last characters met the round
//! edge and the stale glance lost the last digit of "15:00" (CI's captures, 15 Nov). 42% lowers
//! the line 12 px, where the edge is far enough out; the tiles stay where they were.
(:glance)
module GlanceLayout {

    const TEXT_Y = 42;
}
