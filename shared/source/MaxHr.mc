import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;

module MaxHr {

    //! Today's max HR from the settings and the Garmin profile. Reads Properties and
    //! UserProfile, so callers that need it every second should cache it.
    function current(schema as Schema) as Number {
        return on(schema, Time.now());
    }

    //! The max HR on the day of `when`: today's settings, with the age on that day (ROADMAP #036).
    function on(schema as Schema, when as Time.Moment) as Number {
        // Each a switch plus a box (ROADMAP settings-switches); Switches says which applies.
        var overrideBpm = Switches.overrideBpm();
        return overrideBpm > 0 ? overrideBpm : byAge(schema, when);
    }

    //! on() without the override, which Weekly Points doesn't have.
    function byAge(schema as Schema, when as Time.Moment) as Number {
        var birthYear = Switches.birthYear();
        var birthMonth = Properties.getValue("birthMonth") as Number;
        var birthDay = Properties.getValue("birthDay") as Number;
        if (birthYear <= 0) {
            // The Garmin profile only has a birth year, so age may be a year out.
            birthMonth = 0;
            birthDay = 0;
            var profileYear = UserProfile.getProfile().birthYear;
            if (profileYear != null) {
                birthYear = profileYear;
            }
        }
        var today = Gregorian.info(when, Time.FORMAT_SHORT);
        var age = ageOn(birthYear, birthMonth, birthDay, today.year as Number, today.month as Number, today.day);
        return resolve(0, age, schema.maxHrFormula);
    }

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
