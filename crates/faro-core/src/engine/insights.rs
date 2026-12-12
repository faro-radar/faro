//! Asset memory and savings: year-over-year renewal timeline and the saving a
//! completed Action Window is worth.

use chrono::{Datelike, NaiveDate};
use serde::{Deserialize, Serialize};

use crate::domain::money::percent_change;
use crate::domain::{Category, Item, RenewalRecord, SavingsEntry, SavingsReason};
use crate::engine::action_window::{annual_promo_jump_risk, annualized_cost, return_window};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineEntry {
    pub record_id: i64,
    pub cycle_start_date: NaiveDate,
    pub cycle_end_date: NaiveDate,
    pub label: String,
    pub amount_paid_cents: Option<i64>,
    pub delta_cents: Option<i64>,
    pub delta_percent: Option<f64>,
}

/// Renewal history plus the current (live) cycle of `item`, with deltas.
pub fn asset_timeline_with_current(history: &[RenewalRecord], item: &Item) -> Vec<TimelineEntry> {
    let mut timeline = asset_timeline(history);
    if !item.recurrence_type.is_recurring() || timeline.is_empty() {
        return timeline;
    }
    let start = crate::domain::dates::step_recurrence(
        item.due_date,
        item.recurrence_type,
        item.recurrence_interval_days,
        -1,
    )
    .unwrap_or(item.due_date);
    let previous = timeline.iter().rev().find_map(|t| t.amount_paid_cents);
    let (delta, pct) = match (previous, item.amount_cents) {
        (Some(prev), Some(now)) => (Some(now - prev), percent_change(prev, now)),
        _ => (None, None),
    };
    timeline.push(TimelineEntry {
        record_id: 0,
        cycle_start_date: start,
        cycle_end_date: item.due_date,
        label: format!("{} · attuale", start.year()),
        amount_paid_cents: item.amount_cents,
        delta_cents: delta,
        delta_percent: pct,
    });
    timeline
}

/// Renewal history in chronological order with deltas vs the previous cycle.
pub fn asset_timeline(history: &[RenewalRecord]) -> Vec<TimelineEntry> {
    let mut sorted: Vec<&RenewalRecord> = history.iter().collect();
    sorted.sort_by_key(|r| (r.cycle_start_date, r.id));
    let mut previous: Option<i64> = None;
    sorted
        .into_iter()
        .map(|record| {
            let (delta, pct) = match (previous, record.amount_paid_cents) {
                (Some(prev), Some(now)) => (Some(now - prev), percent_change(prev, now)),
                _ => (None, None),
            };
            if record.amount_paid_cents.is_some() {
                previous = record.amount_paid_cents;
            }
            let label = if record.cycle_start_date.year() == record.cycle_end_date.year() {
                record.cycle_start_date.year().to_string()
            } else {
                format!(
                    "{}–{}",
                    record.cycle_start_date.year(),
                    record.cycle_end_date.year()
                )
            };
            TimelineEntry {
                record_id: record.id,
                cycle_start_date: record.cycle_start_date,
                cycle_end_date: record.cycle_end_date,
                label,
                amount_paid_cents: record.amount_paid_cents,
                delta_cents: delta,
                delta_percent: pct,
            }
        })
        .collect()
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SavingSuggestion {
    pub reason: SavingsReason,
    pub amount_cents: i64,
    pub explanation: String,
}

/// What closing this item now is worth (used to pre-fill "Registra Risparmio").
pub fn suggested_saving(item: &Item, today: NaiveDate) -> Option<SavingSuggestion> {
    let returns_open = return_window(item, today).is_some_and(|r| r.is_open);
    match item.category {
        Category::WarrantyReturn if returns_open => {
            item.amount_cents.map(|amount| SavingSuggestion {
                reason: SavingsReason::ReturnCompleted,
                amount_cents: amount,
                explanation: "Reso completato entro la finestra: importo rimborsato.".into(),
            })
        }
        Category::WarrantyReturn => item.amount_cents.map(|amount| SavingSuggestion {
            reason: SavingsReason::WarrantyClaimed,
            amount_cents: amount,
            explanation: "Riparazione o sostituzione in garanzia: valore del bene recuperato."
                .into(),
        }),
        Category::SubscriptionTrial
            if item.is_promo_cliff && item.amount_cents.unwrap_or(0) == 0 =>
        {
            let post = item.post_promo_amount_cents?;
            let per_year = item
                .recurrence_type
                .periods_per_year(item.recurrence_interval_days)
                .unwrap_or(12.0);
            Some(SavingSuggestion {
                reason: SavingsReason::TrialCancelled,
                amount_cents: crate::domain::money::scale_cents(post, per_year),
                explanation: "Prova disdetta prima dell'addebito: un anno di canone evitato."
                    .into(),
            })
        }
        Category::ContractPromo if item.is_promo_cliff => {
            annual_promo_jump_risk(item).map(|risk| SavingSuggestion {
                reason: SavingsReason::PromoRenegotiated,
                amount_cents: risk,
                explanation: "Promo Cliff evitato: 12 mesi di rincaro risparmiati.".into(),
            })
        }
        _ => annualized_cost(item)
            .filter(|c| *c > 0)
            .map(|cost| SavingSuggestion {
                reason: SavingsReason::SubscriptionCut,
                amount_cents: cost,
                explanation: "Costo ricorrente eliminato: risparmio su base annua.".into(),
            }),
    }
}

/// Sum of savings recorded in `year`.
pub fn savings_in_year(entries: &[SavingsEntry], year: i32) -> i64 {
    entries
        .iter()
        .filter(|e| e.recorded_at.year() == year)
        .map(|e| e.saved_amount_cents)
        .sum()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::{ItemDraft, RecurrenceType};

    fn d(y: i32, m: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, day).expect("date")
    }

    fn record(id: i64, start: NaiveDate, end: NaiveDate, amount: i64) -> RenewalRecord {
        RenewalRecord {
            id,
            item_id: 1,
            cycle_start_date: start,
            cycle_end_date: end,
            amount_paid_cents: Some(amount),
            currency: "EUR".into(),
            notes: None,
            attachment_path: None,
            completed_at: "2026-01-07T09:00:00Z".into(),
        }
    }

    #[test]
    fn timeline_shows_year_over_year_delta() {
        let history = vec![
            record(2, d(2026, 1, 7), d(2027, 1, 7), 54_800),
            record(1, d(2025, 1, 7), d(2026, 1, 7), 61_200),
        ];
        let timeline = asset_timeline(&history);
        assert_eq!(timeline[0].label, "2025–2026");
        assert_eq!(timeline[0].delta_cents, None);
        assert_eq!(timeline[1].delta_cents, Some(-6_400));
        let pct = timeline[1].delta_percent.expect("pct");
        assert!((pct + 10.457).abs() < 0.01);
    }

    #[test]
    fn timeline_appends_the_live_cycle() {
        let history = vec![record(1, d(2025, 1, 7), d(2026, 1, 7), 61_200)];
        let mut draft = ItemDraft::new(1, "RCA", Category::VehicleAsset, d(2027, 1, 7));
        draft.recurrence_type = RecurrenceType::Annual;
        draft.amount_cents = Some(54_800);
        let item = Item::from_draft(1, draft, "t");
        let timeline = asset_timeline_with_current(&history, &item);
        assert_eq!(timeline.len(), 2);
        assert_eq!(timeline[1].label, "2026 · attuale");
        assert_eq!(timeline[1].delta_cents, Some(-6_400));
    }

    #[test]
    fn savings_suggestions_by_situation() {
        let today = d(2026, 12, 12);
        let mut trial = ItemDraft::new(1, "Adobe", Category::SubscriptionTrial, d(2026, 12, 13));
        trial.amount_cents = Some(0);
        trial.post_promo_amount_cents = Some(2_459);
        trial.is_promo_cliff = true;
        trial.recurrence_type = RecurrenceType::Monthly;
        let s = suggested_saving(&Item::from_draft(1, trial, "t"), today).expect("trial");
        assert_eq!(s.reason, SavingsReason::TrialCancelled);
        assert_eq!(s.amount_cents, 29_508);

        let mut purchase = ItemDraft::new(1, "Cuffie", Category::WarrantyReturn, d(2028, 12, 7));
        purchase.purchase_date = Some(d(2026, 12, 7));
        purchase.return_window_days = Some(14);
        purchase.amount_cents = Some(39_900);
        let s = suggested_saving(&Item::from_draft(2, purchase, "t"), today).expect("return");
        assert_eq!(s.reason, SavingsReason::ReturnCompleted);
        assert_eq!(s.amount_cents, 39_900);

        let entries = vec![SavingsEntry {
            id: 1,
            item_id: None,
            title: "x".into(),
            reason: SavingsReason::SubscriptionCut,
            saved_amount_cents: 1_000,
            currency: "EUR".into(),
            recorded_at: d(2026, 3, 1),
        }];
        assert_eq!(savings_in_year(&entries, 2026), 1_000);
        assert_eq!(savings_in_year(&entries, 2025), 0);
    }
}
