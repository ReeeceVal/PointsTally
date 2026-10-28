import Toybox.Activity;
import Toybox.Lang;
import Toybox.Time.Gregorian;

//! Every points rule lives in this file. The annual rule change should touch nothing else.
//! Human-readable source tables live in reference/.
//!
//! The weekly goal isn't a rule here: it's dynamic per member, so the user enters
//! their current goal in settings (default 600).
module PointsConfig {

    enum MaxHrFormula {
        MAXHR_220_MINUS_AGE,
        MAXHR_TANAKA // 208 - 0.7 * age
    }

    enum DurationSource {
        DURATION_TIMER,  // moving time; excludes pauses
        DURATION_ELAPSED // wall-clock time including pauses
    }

    //! How the HR percentage is turned into the number compared with tier thresholds.
    enum HrPctRounding {
        HR_PCT_EXACT, // the raw percentage: 59.2% misses a 60% tier
        HR_PCT_CEIL   // rounded up to a whole number: 59.2% counts as 60%, exactly 60% stays 60%
    }

    //! How far a heart rate rebuilt from the watch's minute samples may be from the activity's
    //! own average, in ± bpm, by session length: a session is tentative when its points could
    //! change anywhere inside the band (D-033). Shorter sessions have fewer samples and err more
    //! (D-036). Each band applies from its minutes up to the next one. Not a programme rule but
    //! a property of rebuilding; assumed, measured on 16 FIT sessions, recalibrated by #032.
    const REBUILT_BAND_FROM_MINUTES = [90, 30, 0] as Array<Number>;
    const REBUILT_BAND_BPM = [3, 4, 5] as Array<Number>;
    //! A rebuilt window holding fewer samples than this share of its minutes is tentative
    //! whatever its average (D-033).
    const REBUILT_MIN_COVERAGE_PCT = 80;

    //! All users are assumed to be 18–64 for now.
    const DEFAULT_SCHEMA_ID = "2026-18-64";

    //! Only one schema for now. User-selectable and custom schemas come later.
    function getSchema(id as String) as Schema {
        return adults2026();
    }

    //! Tiers verified against reference/fitness_points_2026_18-64.csv. Upper bounds
    //! in that table ("30 – 59 minutes", "60% - 69%") are implied by the best
    //! qualifying tier winning, so only lower bounds are listed here.
    //! The heart-rate tiers apply to every activity type. The speed tiers, from
    //! reference/fitness_points_speed_2026_18-64.csv, apply only to their own sport (D-023).
    //! The step tiers are in the same CSV as the heart-rate tiers; a day earns the better of
    //! its step points and its best session (D-027).
    function adults2026() as Schema {
        var schema = new Schema(
            DEFAULT_SCHEMA_ID,
            [
                new Tier(60, 30, 100),
                new Tier(60, 60, 200),
                new Tier(60, 90, 300),
                new Tier(70, 15, 100),
                new Tier(70, 30, 200),
                new Tier(70, 60, 300),
                new Tier(80, 30, 300)
            ] as Array<Tier>,
            MAXHR_220_MINUS_AGE,    // confirmed: exactly 220 - age
            DURATION_ELAPSED,       // confirmed: paused time counts towards duration
            HR_PCT_CEIL,            // assumed (D-024): HR % rounded up before comparing with tiers
            null,                   // confirmed: no minimum speed limit
            null,                   // confirmed: no maximum speed limit
            Gregorian.DAY_SATURDAY, // confirmed: week starts Saturday 00:00
            true                    // confirmed: only the best session per day counts
        );
        // assumed: a session past midnight counts towards the next day
        schema.sessionDayByEnd = true;
        // confirmed: 30+ min speed workout = 100, at these averages (km/h x 1000)
        // assumed: only when that activity type is selected; its sub-sports count too
        schema.speedTiers = [
            new SpeedTier(Activity.SPORT_RUNNING, 5500, 30, 100),
            new SpeedTier(Activity.SPORT_SWIMMING, 1500, 30, 100),
            new SpeedTier(Activity.SPORT_CYCLING, 10000, 30, 100)
        ] as Array<SpeedTier>;
        // assumed: average speed over timer time, as Garmin records it
        schema.speedDurationSource = DURATION_TIMER;
        // confirmed (D-027): 5,000-9,999 steps = 50, 10,000+ = 100
        schema.stepTiers = [new StepTier(5000, 50), new StepTier(10000, 100)] as Array<StepTier>;
        return schema;
    }
}
