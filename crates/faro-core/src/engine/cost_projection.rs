//! "Mesi Pesanti": a 12-month rolling projection of real payment dates.
//!
//! Recurring items are expanded from their due date in both directions
//! (anchor-based, no end-of-month drift); Promo Cliff items switch to the
//! post-promo price from the cliff date onwards (the scenario where nobody acts).
//! Purchases (warranty items) are past expenses and are never projected.

use std::collections::BTreeMap;

use chrono::{Datelike, NaiveDate};
use serde::{Deserialize, Serialize};

use crate::domain::dates::{add_months, first_of_month, month_label_it, step_recurrence};
use crate::domain::{Category, Item, ItemStatus, RecurrenceType};

/// Months above `average × peak_factor` are "heavy".
pub const DEFAULT_PEAK_FACTOR: f64 = 1.3;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProjectedPayment {
    pub item_id: i64,
    pub title: String,
    pub date: NaiveDate,
    pub amount_cents: i64,
    pub category: Category,
    pub space_id: i64,
    /// True when the payment is at the post-promo (cliff) price.
    pub is_post_promo: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MonthBucket {
    pub year: i32,
    pub month: u32,
    pub label: String,
    pub total_cents: i64,
    pub is_heavy: bool,
    pub payments: Vec<ProjectedPayment>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CategoryShare {
    pub category: Category,
    pub total_cents: i64,
    pub ratio: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SpaceShare {
    pub space_id: i64,
    pub total_cents: i64,
    pub ratio: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CostProjection {
    pub start: NaiveDate,
    pub end_exclusive: NaiveDate,
    pub months: Vec<MonthBucket>,
    pub total_cents: i64,
    pub monthly_average_cents: i64,
    pub peak_threshold_cents: i64,
    pub heavy_month_indices: Vec<usize>,
    pub by_category: Vec<CategoryShare>,
    pub by_space: Vec<SpaceShare>,
    /// Extra cost inside the window caused by Promo Cliffs nobody acted on.
    pub promo_cliff_exposure_cents: i64,
}

/// Every payment of `item` inside `[start, end)`.
pub fn payments_in_window(item: &Item, start: NaiveDate, end: NaiveDate) -> Vec<ProjectedPayment> {
    if item.status != ItemStatus::Active || item.category == Category::WarrantyReturn {
        return Vec::new();
    }
    let base = item.amount_cents.unwrap_or(0);
    let post = item.post_promo_amount_cents.filter(|_| item.is_promo_cliff);
    let price_at = |date: NaiveDate| -> (i64, bool) {
        match post {
            Some(p) if date >= item.due_date => (p, true),
            _ => (base, false),
        }
    };
    let make = |date: NaiveDate| {
        let (amount, is_post_promo) = price_at(date);
        ProjectedPayment {
            item_id: item.id,
            title: item.title.clone(),
            date,
            amount_cents: amount,
            category: item.category,
            space_id: item.space_id,
            is_post_promo,
        }
    };
    let mut out = Vec::new();
    if item.recurrence_type == RecurrenceType::None {
        if item.due_date >= start && item.due_date < end && base > 0 {
            out.push(make(item.due_date));
        }
        return out;
    }
    // Walk back to the first occurrence at/after `start`, then forward.
    let mut k: i32 = 0;
    let mut guard = 0;
    while let Some(d) = step_recurrence(
        item.due_date,
        item.recurrence_type,
        item.recurrence_interval_days,
        k,
    ) {
        if d < start || guard > 5_000 {
            break;
        }
        k -= 1;
        guard += 1;
    }
    while let Some(d) = step_recurrence(
        item.due_date,
        item.recurrence_type,
        item.recurrence_interval_days,
        k,
    ) {
        if d >= end || guard > 10_000 {
            break;
        }
        if d >= start {
            let payment = make(d);
            if payment.amount_cents > 0 {
                out.push(payment);
            }
        }
        k += 1;
        guard += 1;
    }
    out
}

/// Projects the 12 calendar months starting with the month of `today`.
pub fn project_12_months(items: &[Item], today: NaiveDate, peak_factor: f64) -> CostProjection {
    let start = first_of_month(today);
    let end = add_months(start, 12);
    let mut months: Vec<MonthBucket> = (0..12)
        .map(|offset| {
            let first = add_months(start, offset);
            MonthBucket {
                year: first.year(),
                month: first.month(),
                label: month_label_it(first.year(), first.month()),
                total_cents: 0,
                is_heavy: false,
                payments: Vec::new(),
            }
        })
        .collect();
    let mut by_category: BTreeMap<Category, i64> = BTreeMap::new();
    let mut by_space: BTreeMap<i64, i64> = BTreeMap::new();
    let mut exposure = 0;
    for item in items {
        for payment in payments_in_window(item, start, end) {
            let index = ((payment.date.year() - start.year()) * 12 + payment.date.month() as i32
                - start.month() as i32) as usize;
            if let Some(bucket) = months.get_mut(index) {
                if payment.is_post_promo {
                    exposure += payment.amount_cents - item.amount_cents.unwrap_or(0);
                }
                *by_category.entry(payment.category).or_default() += payment.amount_cents;
                *by_space.entry(payment.space_id).or_default() += payment.amount_cents;
                bucket.total_cents += payment.amount_cents;
                bucket.payments.push(payment);
            }
        }
    }
    for bucket in &mut months {
        bucket
            .payments
            .sort_by(|a, b| a.date.cmp(&b.date).then(a.item_id.cmp(&b.item_id)));
    }
    let total: i64 = months.iter().map(|m| m.total_cents).sum();
    let average = total / 12;
    let threshold = (average as f64 * peak_factor).round() as i64;
    let mut heavy = Vec::new();
    for (index, bucket) in months.iter_mut().enumerate() {
        if bucket.total_cents > 0 && bucket.total_cents > threshold {
            bucket.is_heavy = true;
            heavy.push(index);
        }
    }
    let share = |value: i64| {
        if total > 0 {
            value as f64 / total as f64
        } else {
            0.0
        }
    };
    let mut categories: Vec<CategoryShare> = by_category
        .into_iter()
        .map(|(category, total_cents)| CategoryShare {
            category,
            total_cents,
            ratio: share(total_cents),
        })
        .collect();
    categories.sort_by(|a, b| {
        b.total_cents
            .cmp(&a.total_cents)
            .then(a.category.cmp(&b.category))
    });
    let mut spaces: Vec<SpaceShare> = by_space
        .into_iter()
        .map(|(space_id, total_cents)| SpaceShare {
            space_id,
            total_cents,
            ratio: share(total_cents),
        })
        .collect();
    spaces.sort_by(|a, b| {
        b.total_cents
            .cmp(&a.total_cents)
            .then(a.space_id.cmp(&b.space_id))
    });
    CostProjection {
        start,
        end_exclusive: end,
        months,
        total_cents: total,
        monthly_average_cents: average,
        peak_threshold_cents: threshold,
        heavy_month_indices: heavy,
        by_category: categories,
        by_space: spaces,
        promo_cliff_exposure_cents: exposure,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::ItemDraft;

    fn d(y: i32, m: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, day).expect("date")
    }

    fn recurring(id: i64, due: NaiveDate, rt: RecurrenceType, amount: i64) -> Item {
        let mut draft = ItemDraft::new(1, format!("Item {id}"), Category::SubscriptionTrial, due);
        draft.recurrence_type = rt;
        draft.amount_cents = Some(amount);
        Item::from_draft(id, draft, "2026-01-01T00:00:00Z")
    }

    #[test]
    fn monthly_items_pay_every_month() {
        let items = [recurring(1, d(2027, 1, 5), RecurrenceType::Monthly, 1_399)];
        let p = project_12_months(&items, d(2026, 12, 12), DEFAULT_PEAK_FACTOR);
        assert_eq!(p.months.len(), 12);
        assert!(p.months.iter().all(|m| m.total_cents == 1_399));
        assert_eq!(p.total_cents, 16_788);
        assert!(p.heavy_month_indices.is_empty());
        assert_eq!(p.months[0].label, "dic 2026");
        assert_eq!(p.months[0].payments[0].date, d(2026, 12, 5));
    }

    #[test]
    fn annual_payments_create_heavy_months() {
        let items = [
            recurring(1, d(2027, 1, 5), RecurrenceType::Monthly, 1_000),
            recurring(2, d(2027, 1, 7), RecurrenceType::Annual, 54_800),
            recurring(3, d(2027, 3, 20), RecurrenceType::Annual, 12_000),
        ];
        let p = project_12_months(&items, d(2026, 12, 12), DEFAULT_PEAK_FACTOR);
        assert_eq!(p.months[1].total_cents, 55_800);
        assert!(p.months[1].is_heavy);
        assert!(p.heavy_month_indices.contains(&1));
        assert_eq!(p.total_cents, 12 * 1_000 + 54_800 + 12_000);
        assert_eq!(p.by_category[0].category, Category::SubscriptionTrial);
        assert!((p.by_category[0].ratio - 1.0).abs() < 1e-9);
    }

    #[test]
    fn promo_cliff_switches_price_at_due_date() {
        let mut fibra = recurring(1, d(2027, 3, 15), RecurrenceType::Monthly, 2_490);
        fibra.category = Category::ContractPromo;
        fibra.is_promo_cliff = true;
        fibra.post_promo_amount_cents = Some(3_990);
        let p = project_12_months(&[fibra], d(2026, 12, 12), DEFAULT_PEAK_FACTOR);
        assert_eq!(p.months[0].total_cents, 2_490); // dic
        assert_eq!(p.months[2].total_cents, 2_490); // feb
        assert_eq!(p.months[3].total_cents, 3_990); // mar: cliff
        assert!(p.months[3].payments[0].is_post_promo);
        assert_eq!(p.promo_cliff_exposure_cents, 9 * 1_500);
    }

    #[test]
    fn purchases_and_resolved_items_are_excluded() {
        let mut purchase = recurring(1, d(2028, 12, 1), RecurrenceType::None, 29_900);
        purchase.category = Category::WarrantyReturn;
        let mut resolved = recurring(2, d(2027, 2, 1), RecurrenceType::Monthly, 999);
        resolved.status = ItemStatus::Resolved;
        let one_off = recurring(3, d(2027, 5, 10), RecurrenceType::None, 11_600);
        let p = project_12_months(
            &[purchase, resolved, one_off],
            d(2026, 12, 12),
            DEFAULT_PEAK_FACTOR,
        );
        assert_eq!(p.total_cents, 11_600);
        assert_eq!(p.months[5].total_cents, 11_600);
        assert_eq!(p.heavy_month_indices, vec![5]);
    }

    #[test]
    fn biennial_and_custom_intervals() {
        let items = [
            recurring(1, d(2025, 6, 1), RecurrenceType::Biennial, 7_900),
            recurring(2, d(2027, 1, 1), RecurrenceType::CustomDays, 1_000),
        ];
        let mut custom = items[1].clone();
        custom.recurrence_interval_days = Some(90);
        let p = project_12_months(
            &[items[0].clone(), custom],
            d(2026, 12, 12),
            DEFAULT_PEAK_FACTOR,
        );
        // biennial: 2025-06-01 → 2027-06-01 is inside the window
        assert_eq!(
            p.months[6]
                .payments
                .iter()
                .filter(|x| x.item_id == 1)
                .count(),
            1
        );
        // every 90 days from 2027-01-01: Jan, Apr, Jul, Sep/Oct, Dec... count inside window
        let custom_count: usize = p
            .months
            .iter()
            .map(|m| m.payments.iter().filter(|x| x.item_id == 2).count())
            .sum();
        assert_eq!(custom_count, 4);
    }
}
