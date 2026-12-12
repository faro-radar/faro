//! Calendar arithmetic without panics: month math clamps to the end of the month
//! (31 Jan + 1 month = 28/29 Feb), day math saturates at chrono's bounds.

use chrono::{Datelike, Months, NaiveDate, TimeDelta};

use super::error::{FaroError, FaroResult};
use super::types::RecurrenceType;

pub const MONTHS_IT: [&str; 12] = [
    "gennaio",
    "febbraio",
    "marzo",
    "aprile",
    "maggio",
    "giugno",
    "luglio",
    "agosto",
    "settembre",
    "ottobre",
    "novembre",
    "dicembre",
];

pub const MONTHS_IT_SHORT: [&str; 12] = [
    "gen", "feb", "mar", "apr", "mag", "giu", "lug", "ago", "set", "ott", "nov", "dic",
];

/// Parses a strict ISO `YYYY-MM-DD` date.
pub fn parse_iso_date(value: &str) -> FaroResult<NaiveDate> {
    NaiveDate::parse_from_str(value.trim(), "%Y-%m-%d")
        .map_err(|_| FaroError::InvalidDate(value.to_owned()))
}

/// Formats a date as ISO `YYYY-MM-DD`.
pub fn to_iso(date: NaiveDate) -> String {
    date.format("%Y-%m-%d").to_string()
}

/// Adds (or subtracts, when negative) whole months, clamping the day to the
/// last valid day of the target month. Saturates at the representable range.
pub fn add_months(date: NaiveDate, months: i32) -> NaiveDate {
    let magnitude = Months::new(months.unsigned_abs());
    let shifted = if months >= 0 {
        date.checked_add_months(magnitude)
    } else {
        date.checked_sub_months(magnitude)
    };
    shifted.unwrap_or(if months >= 0 {
        NaiveDate::MAX
    } else {
        NaiveDate::MIN
    })
}

/// Adds (or subtracts) days, saturating at the representable range.
pub fn add_days(date: NaiveDate, days: i64) -> NaiveDate {
    TimeDelta::try_days(days)
        .and_then(|delta| date.checked_add_signed(delta))
        .unwrap_or(if days >= 0 {
            NaiveDate::MAX
        } else {
            NaiveDate::MIN
        })
}

/// Signed number of days from `from` to `to` (positive when `to` is later).
pub fn days_between(from: NaiveDate, to: NaiveDate) -> i64 {
    to.signed_duration_since(from).num_days()
}

/// Moves `anchor` by `steps` recurrence periods. Month-based recurrences are
/// computed from the anchor (no cumulative end-of-month drift). Returns `None`
/// for non-recurring items or an invalid custom interval.
pub fn step_recurrence(
    anchor: NaiveDate,
    recurrence: RecurrenceType,
    interval_days: Option<u32>,
    steps: i32,
) -> Option<NaiveDate> {
    if let Some(months) = recurrence.months() {
        return Some(add_months(anchor, months.saturating_mul(steps)));
    }
    match recurrence {
        RecurrenceType::CustomDays => {
            let interval = i64::from(interval_days.filter(|d| *d > 0)?);
            Some(add_days(anchor, interval.saturating_mul(i64::from(steps))))
        }
        _ => None,
    }
}

/// Last day of the month containing `date`.
pub fn end_of_month(date: NaiveDate) -> NaiveDate {
    let first = first_of_month(date);
    add_days(add_months(first, 1), -1)
}

/// First day of the month containing `date`.
pub fn first_of_month(date: NaiveDate) -> NaiveDate {
    date.with_day(1).unwrap_or(date)
}

/// `15 nov 2027`
pub fn format_short_it(date: NaiveDate) -> String {
    format!(
        "{} {} {}",
        date.day(),
        MONTHS_IT_SHORT[date.month0() as usize],
        date.year()
    )
}

/// `15 novembre 2027`
pub fn format_long_it(date: NaiveDate) -> String {
    format!(
        "{} {} {}",
        date.day(),
        MONTHS_IT[date.month0() as usize],
        date.year()
    )
}

/// `gen 2027`
pub fn month_label_it(year: i32, month: u32) -> String {
    let idx = month.clamp(1, 12) as usize - 1;
    format!("{} {}", MONTHS_IT_SHORT[idx], year)
}

/// Human phrase for a day distance: `oggi`, `domani`, `tra 12 giorni`, `ieri`, `3 giorni fa`.
pub fn relative_days_it(days: i64) -> String {
    match days {
        0 => "oggi".to_owned(),
        1 => "domani".to_owned(),
        -1 => "ieri".to_owned(),
        d if d > 1 => format!("tra {d} giorni"),
        d => format!("{} giorni fa", d.unsigned_abs()),
    }
}

/// Builds a date if valid, otherwise `None` (never panics).
pub fn ymd(year: i32, month: u32, day: u32) -> Option<NaiveDate> {
    NaiveDate::from_ymd_opt(year, month, day)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn d(y: i32, m: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, day).expect("valid test date")
    }

    #[test]
    fn month_math_clamps_to_end_of_month() {
        assert_eq!(add_months(d(2027, 1, 31), 1), d(2027, 2, 28));
        assert_eq!(add_months(d(2028, 1, 31), 1), d(2028, 2, 29));
        assert_eq!(add_months(d(2028, 2, 29), 12), d(2029, 2, 28));
        assert_eq!(add_months(d(2028, 3, 31), -1), d(2028, 2, 29));
    }

    #[test]
    fn recurrence_steps_from_anchor_without_drift() {
        let anchor = d(2027, 1, 31);
        let r = RecurrenceType::Monthly;
        assert_eq!(step_recurrence(anchor, r, None, 1), Some(d(2027, 2, 28)));
        assert_eq!(step_recurrence(anchor, r, None, 2), Some(d(2027, 3, 31)));
        assert_eq!(step_recurrence(anchor, r, None, -1), Some(d(2026, 12, 31)));
        assert_eq!(
            step_recurrence(anchor, RecurrenceType::CustomDays, Some(10), 3),
            Some(d(2027, 3, 2))
        );
        assert_eq!(
            step_recurrence(anchor, RecurrenceType::CustomDays, Some(0), 1),
            None
        );
        assert_eq!(step_recurrence(anchor, RecurrenceType::None, None, 1), None);
    }

    #[test]
    fn saturates_instead_of_panicking() {
        assert_eq!(add_days(NaiveDate::MAX, 10), NaiveDate::MAX);
        assert_eq!(add_days(NaiveDate::MIN, -10), NaiveDate::MIN);
        assert_eq!(add_months(NaiveDate::MAX, 1), NaiveDate::MAX);
    }

    #[test]
    fn iso_roundtrip_and_errors() {
        let date = parse_iso_date("2028-02-29").expect("leap day");
        assert_eq!(to_iso(date), "2028-02-29");
        assert!(parse_iso_date("2027-02-29").is_err());
        assert!(parse_iso_date("15/11/2027").is_err());
    }

    #[test]
    fn italian_formatting() {
        assert_eq!(format_short_it(d(2027, 11, 15)), "15 nov 2027");
        assert_eq!(format_long_it(d(2027, 8, 18)), "18 agosto 2027");
        assert_eq!(month_label_it(2027, 1), "gen 2027");
        assert_eq!(relative_days_it(0), "oggi");
        assert_eq!(relative_days_it(12), "tra 12 giorni");
        assert_eq!(relative_days_it(-3), "3 giorni fa");
        assert_eq!(end_of_month(d(2028, 2, 10)), d(2028, 2, 29));
    }
}
