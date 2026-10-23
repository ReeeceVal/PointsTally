import Toybox.Lang;

//! Sizes laid out on the Vivoactive 5, shrunk on watches with less room (ROADMAP #042).
(:glance)
module Scale {

    //! `value`, as drawn where there are `ref` pixels, scaled to `size` pixels: never up, since
    //! a bigger screen keeps the Vivoactive 5's sizes.
    function down(value as Number, size as Number, ref as Number) as Number {
        return size >= ref ? value : value * size / ref;
    }
}
