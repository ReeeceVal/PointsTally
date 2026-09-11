import Toybox.Lang;

//! The values a settings picker offers: min..max in steps of step, optionally
//! preceded by 0 meaning "not set" (off, or use the Garmin profile). No UI or
//! Properties access, so the index maths can be tested.
class NumberRange {

    public var min as Number;
    public var max as Number;
    public var step as Number;
    //! Shown for 0 when it comes first in the list; null means no leading 0.
    public var zeroLabel as String?;

    //! (max - min) must be a multiple of step.
    public function initialize(min as Number, max as Number, step as Number, zeroLabel as String?) {
        self.min = min;
        self.max = max;
        self.step = step;
        self.zeroLabel = zeroLabel;
    }

    public function size() as Number {
        return (max - min) / step + 1 + offset();
    }

    public function valueAt(index as Number) as Number {
        if (zeroLabel != null) {
            if (index == 0) {
                return 0;
            }
            index -= 1;
        }
        return min + index * step;
    }

    //! The index of the nearest value, so a setting made elsewhere (the phone app
    //! accepts any number) still opens the picker next to it.
    public function indexOf(value as Number) as Number {
        if (zeroLabel != null && value <= 0) {
            return 0;
        }
        if (value <= min) {
            return offset();
        }
        if (value >= max) {
            return size() - 1;
        }
        return offset() + (value - min + step / 2) / step;
    }

    public function label(value as Number) as String {
        var zero = zeroLabel;
        if (zero != null && value == 0) {
            return zero;
        }
        return value.format("%d");
    }

    private function offset() as Number {
        return zeroLabel != null ? 1 : 0;
    }
}
