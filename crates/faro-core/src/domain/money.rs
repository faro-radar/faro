//! Integer-cent money helpers: no floating point ever touches a stored amount.

/// Formats cents the Italian way: `€ 1.299,00`, `€ 24,90`, `-€ 64,00`.
pub fn format_eur_it(cents: i64) -> String {
    format_money_it(cents, "EUR")
}

/// Formats cents with a currency symbol and Italian separators.
pub fn format_money_it(cents: i64, currency: &str) -> String {
    let symbol = currency_symbol(currency);
    let negative = cents < 0;
    let abs = cents.unsigned_abs();
    let units = abs / 100;
    let fraction = abs % 100;
    let digits = units.to_string();
    let mut grouped = String::with_capacity(digits.len() + digits.len() / 3);
    for (index, ch) in digits.chars().enumerate() {
        if index > 0 && (digits.len() - index).is_multiple_of(3) {
            grouped.push('.');
        }
        grouped.push(ch);
    }
    format!(
        "{}{} {},{:02}",
        if negative { "-" } else { "" },
        symbol,
        grouped,
        fraction
    )
}

/// Formats cents the English way: `€1,299.00`.
pub fn format_money_en(cents: i64, currency: &str) -> String {
    let symbol = currency_symbol(currency);
    let negative = cents < 0;
    let abs = cents.unsigned_abs();
    let digits = (abs / 100).to_string();
    let mut grouped = String::with_capacity(digits.len() + digits.len() / 3);
    for (index, ch) in digits.chars().enumerate() {
        if index > 0 && (digits.len() - index).is_multiple_of(3) {
            grouped.push(',');
        }
        grouped.push(ch);
    }
    format!(
        "{}{}{}.{:02}",
        if negative { "-" } else { "" },
        symbol,
        grouped,
        abs % 100
    )
}

/// Currency symbol for the most common ISO codes, otherwise the code itself.
pub fn currency_symbol(currency: &str) -> &str {
    match currency {
        "EUR" => "€",
        "USD" => "$",
        "GBP" => "£",
        "CHF" => "CHF",
        other => other,
    }
}

/// Multiplies cents by a rational factor and rounds half away from zero.
/// Used for annualization (`× 12`, `× 0.5`, `× 365/73`) without drift.
pub fn scale_cents(cents: i64, factor: f64) -> i64 {
    let scaled = cents as f64 * factor;
    if scaled.is_finite() {
        scaled.round() as i64
    } else {
        0
    }
}

/// Percentage change between two amounts, `None` when the base is zero.
pub fn percent_change(previous: i64, current: i64) -> Option<f64> {
    if previous == 0 {
        return None;
    }
    Some((current - previous) as f64 / previous as f64 * 100.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn italian_money_formatting() {
        assert_eq!(format_eur_it(2_490), "€ 24,90");
        assert_eq!(format_eur_it(129_900), "€ 1.299,00");
        assert_eq!(format_eur_it(-6_400), "-€ 64,00");
        assert_eq!(format_eur_it(5), "€ 0,05");
        assert_eq!(format_money_it(123_456_789, "USD"), "$ 1.234.567,89");
    }

    #[test]
    fn scaling_and_percentages() {
        assert_eq!(scale_cents(2_490, 12.0), 29_880);
        assert_eq!(scale_cents(7_900, 0.5), 3_950);
        assert_eq!(scale_cents(1, 0.5), 1);
        let change = percent_change(61_200, 54_800).expect("non-zero base");
        assert!((change - (-10.457)).abs() < 0.01);
        assert_eq!(percent_change(0, 10), None);
    }
}
