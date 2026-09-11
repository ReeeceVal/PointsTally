import Toybox.Lang;

module MaxHr {

    //! Returns 0 when there isn't enough information to calculate a max HR.
    function resolve(overrideBpm as Number, age as Number?, formula as Number) as Number {
        if (overrideBpm > 0) {
            return overrideBpm;
        }
        if (age == null || age <= 0) {
            return 0;
        }
        return fromAge(age, formula);
    }

    //! Age in whole years on the given date. birthMonth/birthDay of 0 mean unknown,
    //! in which case the age is year-only and can be a year out. Null if no birth year.
    function ageOn(birthYear as Number, birthMonth as Number, birthDay as Number,
                   year as Number, month as Number, day as Number) as Number? {
        if (birthYear <= 0 || birthYear > year) {
            return null;
        }
        var age = year - birthYear;
        if (birthMonth > 0) {
            var beforeBirthday = month < birthMonth || (month == birthMonth && birthDay > 0 && day < birthDay);
            if (beforeBirthday) {
                age -= 1;
            }
        }
        return age;
    }

    function fromAge(age as Number, formula as Number) as Number {
        if (formula == PointsConfig.MAXHR_TANAKA) {
            return (208 - 0.7 * age + 0.5).toNumber();
        }
        return 220 - age;
    }
}
