//! Action Window Engine.
//!
//! For every item it computes *when* the user can still act (the Action Window),
//! how pressing that is ([`HorizonStatus`]), where "today" sits inside the current
//! cycle (Dual-Zone bar ratios), the cost exposure (annualized cost and Promo
//! Cliff jump) and an Italian one-line headline.
//!
//! The focus deadline is the due date, except while a return window is open:
//! then the return deadline is the actionable one (the whole return window is
//! an Action Window), and the item falls back to its due date afterwards.

use chrono::NaiveDate;
use serde::{Deserialize, Serialize};

use crate::domain::dates::{
    add_days, add_months, days_between, format_short_it, relative_days_it, step_recurrence,
};
use crate::domain::money::{format_eur_it, scale_cents};
use crate::domain::{Category, HorizonStatus, Item, ItemStatus, RecurrenceType};

/// Items whose Action Window opens within this many days are "approaching".
pub const APPROACH_DAYS: i64 = 30;

/// Which deadline drives the current status.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FocusKind {
    Due,
    ReturnWindow,
}

/// State of the statutory / commercial return window.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReturnWindowState {
    pub deadline: NaiveDate,
    pub window_days: u32,
    pub days_left: i64,
    pub is_open: bool,
}

/// Everything the UI needs to render an item on the horizon.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Horizon {
    pub item_id: i64,
    pub status: HorizonStatus,
    pub focus: FocusKind,
    pub focus_date: NaiveDate,
    pub due_date: NaiveDate,
    pub action_window_start: NaiveDate,
    pub days_until_due: i64,
    pub days_until_focus: i64,
    pub days_until_action_window: i64,
    pub urgent_threshold_days: i64,
    pub cycle_start: NaiveDate,
    /// Elapsed share of the current cycle (`0.0..=1.0`).
    pub progress_ratio: f64,
    /// Where the Action Window begins inside the cycle (`0.0..=1.0`).
    pub action_zone_start_ratio: f64,
    pub return_window: Option<ReturnWindowState>,
    pub warranty_end: Option<NaiveDate>,
    pub annualized_cost_cents: Option<i64>,
    pub monthly_equivalent_cents: Option<i64>,
    /// `(post_promo - amount) × periods per year` (× 12 for monthly promos).
    pub annual_promo_jump_risk_cents: Option<i64>,
    pub is_snoozed: bool,
    pub headline: String,
}

/// Days before the focus date at which an open window becomes urgent:
/// a quarter of the notice period, at least 1 and at most 30 days.
pub fn urgent_threshold(notice_days: u32) -> i64 {
    let quarter = (i64::from(notice_days) + 3) / 4;
    quarter.clamp(1, 30)
}

/// Warranty end (`purchase + warranty months`), when both are known.
pub fn warranty_end(item: &Item) -> Option<NaiveDate> {
    let purchase = item.purchase_date?;
    let months = item.warranty_months.filter(|m| *m > 0)?;
    Some(add_months(
        purchase,
        i32::try_from(months).unwrap_or(i32::MAX),
    ))
}

/// Return window state (`purchase + return days`), when both are known.
pub fn return_window(item: &Item, today: NaiveDate) -> Option<ReturnWindowState> {
    let purchase = item.purchase_date?;
    let days = item.return_window_days.filter(|d| *d > 0)?;
    let deadline = add_days(purchase, i64::from(days));
    let days_left = days_between(today, deadline);
    Some(ReturnWindowState {
        deadline,
        window_days: days,
        days_left,
        is_open: today >= purchase && days_left >= 0,
    })
}

/// Annualized cost of a recurring item, in cents.
pub fn annualized_cost(item: &Item) -> Option<i64> {
    let amount = item.amount_cents?;
    let per_year = item
        .recurrence_type
        .periods_per_year(item.recurrence_interval_days)?;
    Some(scale_cents(amount, per_year))
}

/// Yearly extra cost if the Promo Cliff hits and nobody acts.
pub fn annual_promo_jump_risk(item: &Item) -> Option<i64> {
    if !item.is_promo_cliff {
        return None;
    }
    let post = item.post_promo_amount_cents?;
    let current = item.amount_cents.unwrap_or(0);
    let delta = post - current;
    if delta <= 0 {
        return None;
    }
    let per_year = item
        .recurrence_type
        .periods_per_year(item.recurrence_interval_days)
        .unwrap_or(12.0);
    Some(scale_cents(delta, per_year))
}

/// Start of the cycle that ends at `due` (used for the Dual-Zone bar).
///
/// Normally one recurrence back from the deadline. When the deadline is more
/// than one cycle away (a monthly plan whose promo ends next year) the bar
/// starts at the purchase date, or today: otherwise the cursor would sit
/// before the bar and the safe zone would be invisible.
fn cycle_start_for(
    item: &Item,
    focus: FocusKind,
    focus_date: NaiveDate,
    window_start: NaiveDate,
    today: NaiveDate,
) -> NaiveDate {
    let candidate = match focus {
        FocusKind::ReturnWindow => item.purchase_date,
        FocusKind::Due => {
            let cycle = step_recurrence(
                focus_date,
                item.recurrence_type,
                item.recurrence_interval_days,
                -1,
            );
            // Bought or started inside the current cycle (a 7-day trial that
            // becomes a monthly plan): the story begins there, not before.
            let started = item.purchase_date.filter(|start| *start < focus_date);
            match (cycle, started) {
                (Some(cycle), Some(started)) => Some(cycle.max(started)),
                (cycle, started) => cycle.or(started),
            }
        }
    };
    let fallback = {
        let notice = days_between(window_start, focus_date).max(0);
        add_days(focus_date, -(notice * 2).max(30))
    };
    let mut start = candidate.unwrap_or(fallback);
    if start > today {
        start = item
            .purchase_date
            .filter(|purchase| *purchase <= today)
            .unwrap_or(today)
            .min(window_start);
    }
    if start >= focus_date {
        add_days(focus_date, -1)
    } else {
        start
    }
}

fn ratio(from: NaiveDate, point: NaiveDate, to: NaiveDate) -> f64 {
    let span = days_between(from, to);
    if span <= 0 {
        return 1.0;
    }
    (days_between(from, point) as f64 / span as f64).clamp(0.0, 1.0)
}

/// Evaluates a single item against `today`.
pub fn evaluate(item: &Item, today: NaiveDate) -> Horizon {
    let returns = return_window(item, today);
    let (focus, focus_date, notice_days) = match &returns {
        Some(state) if state.is_open => {
            (FocusKind::ReturnWindow, state.deadline, state.window_days)
        }
        _ => (FocusKind::Due, item.due_date, item.notice_period_days),
    };

    let action_window_start = add_days(focus_date, -i64::from(notice_days));
    let days_until_due = days_between(today, item.due_date);
    let days_until_focus = days_between(today, focus_date);
    let days_until_action_window = days_between(today, action_window_start);
    let urgent_days = urgent_threshold(notice_days);
    let is_snoozed = item
        .snoozed_until
        .is_some_and(|until| until > today && days_until_focus >= 0);

    let status = if item.status != ItemStatus::Active {
        HorizonStatus::Resolved
    } else if days_until_focus < 0 {
        HorizonStatus::Expired
    } else if is_snoozed {
        HorizonStatus::Approaching
    } else if days_until_focus <= urgent_days && today >= action_window_start {
        HorizonStatus::Urgent
    } else if today >= action_window_start {
        HorizonStatus::ActionWindow
    } else if days_until_action_window <= APPROACH_DAYS {
        HorizonStatus::Approaching
    } else {
        HorizonStatus::Calm
    };

    let cycle_start = cycle_start_for(item, focus, focus_date, action_window_start, today);
    let progress_ratio = ratio(cycle_start, today, focus_date);
    let action_zone_start_ratio = ratio(cycle_start, action_window_start, focus_date);

    let annualized = annualized_cost(item);
    let promo_risk = annual_promo_jump_risk(item);
    let headline = headline_for(
        item,
        status,
        focus,
        days_until_focus,
        days_until_action_window,
        promo_risk,
    );

    Horizon {
        item_id: item.id,
        status,
        focus,
        focus_date,
        due_date: item.due_date,
        action_window_start,
        days_until_due,
        days_until_focus,
        days_until_action_window,
        urgent_threshold_days: urgent_days,
        cycle_start,
        progress_ratio,
        action_zone_start_ratio,
        return_window: returns,
        warranty_end: warranty_end(item),
        annualized_cost_cents: annualized,
        monthly_equivalent_cents: annualized.map(|a| scale_cents(a, 1.0 / 12.0)),
        annual_promo_jump_risk_cents: promo_risk,
        is_snoozed,
        headline,
    }
}

fn headline_for(
    item: &Item,
    status: HorizonStatus,
    focus: FocusKind,
    days_until_focus: i64,
    days_until_window: i64,
    promo_risk: Option<i64>,
) -> String {
    let when = relative_days_it(days_until_focus);
    match status {
        HorizonStatus::Resolved => match item.status {
            ItemStatus::Archived => "Archiviato".to_owned(),
            _ => "Risolto".to_owned(),
        },
        HorizonStatus::Expired => {
            let ago = days_until_focus.unsigned_abs();
            if ago == 1 {
                "Scaduto ieri".to_owned()
            } else {
                format!("Scaduto da {ago} giorni")
            }
        }
        HorizonStatus::Urgent | HorizonStatus::ActionWindow => match focus {
            FocusKind::ReturnWindow => match days_until_focus {
                0 => "Ultimo giorno per il reso".to_owned(),
                1 => "Reso possibile fino a domani".to_owned(),
                d => format!("Reso possibile ancora {d} giorni"),
            },
            FocusKind::Due => match item.category {
                Category::SubscriptionTrial => match days_until_focus {
                    0 => "La prova termina oggi: disdici ora".to_owned(),
                    1 => "La prova termina domani".to_owned(),
                    d => format!("La prova termina tra {d} giorni"),
                },
                Category::ContractPromo if promo_risk.is_some() => {
                    let monthly_jump = item
                        .post_promo_amount_cents
                        .zip(item.amount_cents)
                        .map(|(post, now)| post - now)
                        .unwrap_or_default();
                    let jump = format_eur_it(monthly_jump);
                    match days_until_focus {
                        0 => format!("Il prezzo sale oggi: +{jump}/mese"),
                        1 => format!("Agisci entro domani: poi +{jump}/mese"),
                        d => format!("Agisci entro {d} giorni: poi +{jump}/mese"),
                    }
                }
                Category::IdentityDocument => format!("Rinnova ora: scade {when}"),
                Category::WarrantyReturn => format!("Garanzia in scadenza {when}"),
                _ => format!("Scade {when}"),
            },
        },
        HorizonStatus::Approaching => {
            if item.snoozed_until.is_some() && days_until_window <= 0 {
                format!("Posticipato · scade {when}")
            } else if days_until_window <= 1 {
                "Finestra d'azione da domani".to_owned()
            } else {
                format!("Finestra d'azione tra {days_until_window} giorni")
            }
        }
        HorizonStatus::Calm => format!("Sereno · scade il {}", format_short_it(item.due_date)),
    }
}

/// Aggregate shown in the Living Horizon header.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HorizonSummary {
    pub headline: String,
    pub tone: HorizonStatus,
    pub urgent_count: u32,
    pub action_window_count: u32,
    pub approaching_count: u32,
    pub calm_count: u32,
    pub expired_count: u32,
    pub resolved_count: u32,
    pub monthly_equivalent_cents: i64,
    pub annual_promo_risk_cents: i64,
    pub next_focus_date: Option<NaiveDate>,
}

/// Summarizes evaluated items ("Orizzonte Sereno", "2 Finestre Aperte", ...).
pub fn summarize(horizons: &[Horizon]) -> HorizonSummary {
    let mut summary = HorizonSummary {
        headline: String::new(),
        tone: HorizonStatus::Calm,
        urgent_count: 0,
        action_window_count: 0,
        approaching_count: 0,
        calm_count: 0,
        expired_count: 0,
        resolved_count: 0,
        monthly_equivalent_cents: 0,
        annual_promo_risk_cents: 0,
        next_focus_date: None,
    };
    for h in horizons {
        match h.status {
            HorizonStatus::Urgent => summary.urgent_count += 1,
            HorizonStatus::ActionWindow => summary.action_window_count += 1,
            HorizonStatus::Approaching => summary.approaching_count += 1,
            HorizonStatus::Calm => summary.calm_count += 1,
            HorizonStatus::Expired => summary.expired_count += 1,
            HorizonStatus::Resolved => summary.resolved_count += 1,
        }
        if h.status != HorizonStatus::Resolved {
            summary.monthly_equivalent_cents += h.monthly_equivalent_cents.unwrap_or(0);
            summary.annual_promo_risk_cents += h.annual_promo_jump_risk_cents.unwrap_or(0);
            if h.days_until_focus >= 0 && summary.next_focus_date.is_none_or(|d| h.focus_date < d) {
                summary.next_focus_date = Some(h.focus_date);
            }
        }
    }
    let plural = |n: u32, one: &str, many: &str| {
        if n == 1 {
            format!("1 {one}")
        } else {
            format!("{n} {many}")
        }
    };
    (summary.headline, summary.tone) = if summary.urgent_count > 0 {
        (
            plural(summary.urgent_count, "Azione Urgente", "Azioni Urgenti"),
            HorizonStatus::Urgent,
        )
    } else if summary.action_window_count > 0 {
        (
            plural(
                summary.action_window_count,
                "Finestra Aperta",
                "Finestre Aperte",
            ),
            HorizonStatus::ActionWindow,
        )
    } else if summary.expired_count > 0 {
        (
            plural(
                summary.expired_count,
                "Scadenza Superata",
                "Scadenze Superate",
            ),
            HorizonStatus::Expired,
        )
    } else {
        ("Orizzonte Sereno".to_owned(), HorizonStatus::Calm)
    };
    summary
}

/// Sorts by pressure: urgent, expired, open windows, approaching, calm, resolved;
/// ties by the nearest focus date, then by id for full determinism.
pub fn sort_by_urgency(horizons: &mut [Horizon]) {
    horizons.sort_by(|a, b| {
        a.status
            .rank()
            .cmp(&b.status.rank())
            .then(a.days_until_focus.cmp(&b.days_until_focus))
            .then(a.item_id.cmp(&b.item_id))
    });
}

/// Radar horizon filter (30 days, 90 days, 1 year): open windows are always shown.
pub fn within_horizon(h: &Horizon, horizon_days: i64) -> bool {
    h.status.needs_action() || h.days_until_focus <= horizon_days
}

/// Sections of the "Sull'Orizzonte" list.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum HorizonBucket {
    ActNow,
    ThisWeek,
    ThisMonth,
    NextThreeMonths,
    Later,
    Done,
}

impl HorizonBucket {
    pub fn label_it(self) -> &'static str {
        match self {
            HorizonBucket::ActNow => "Finestra Aperta — Agisci Ora",
            HorizonBucket::ThisWeek => "Questa settimana",
            HorizonBucket::ThisMonth => "Questo mese",
            HorizonBucket::NextThreeMonths => "Prossimi 3 mesi",
            HorizonBucket::Later => "Più avanti",
            HorizonBucket::Done => "Risolti",
        }
    }
}

/// Assigns the list section for an evaluated item.
pub fn bucket(h: &Horizon) -> HorizonBucket {
    match h.status {
        HorizonStatus::Resolved => HorizonBucket::Done,
        s if s.needs_action() => HorizonBucket::ActNow,
        _ => match h.days_until_focus {
            d if d <= 7 => HorizonBucket::ThisWeek,
            d if d <= 31 => HorizonBucket::ThisMonth,
            d if d <= 92 => HorizonBucket::NextThreeMonths,
            _ => HorizonBucket::Later,
        },
    }
}

/// A deadline node on the Horizon Radar arc.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RadarNode {
    pub item_id: i64,
    /// Position along the arc: 0 = today, 1 = end of the selected horizon.
    pub t: f32,
    /// Vertical lane (0..1), deterministic per item to avoid overlaps.
    pub lane: f32,
    pub status: HorizonStatus,
    /// Node radius weight (0.6..1.4), larger when more pressing.
    pub weight: f32,
}

/// Lays out radar nodes for the given horizon length.
pub fn radar_layout(horizons: &[Horizon], horizon_days: i64) -> Vec<RadarNode> {
    let span = horizon_days.max(1) as f32;
    horizons
        .iter()
        .filter(|h| h.status != HorizonStatus::Resolved && within_horizon(h, horizon_days))
        .map(|h| {
            let t = (h.days_until_focus.max(0) as f32 / span).clamp(0.0, 1.0);
            // Knuth multiplicative hash → stable pseudo-random lane per item.
            let hashed = (h.item_id as u64).wrapping_mul(2_654_435_761) % 1_000;
            let lane = 0.18 + (hashed as f32 / 1_000.0) * 0.64;
            let weight = match h.status {
                HorizonStatus::Urgent | HorizonStatus::Expired => 1.4,
                HorizonStatus::ActionWindow => 1.2,
                HorizonStatus::Approaching => 0.95,
                _ => 0.7,
            };
            RadarNode {
                item_id: h.item_id,
                t,
                lane,
                status: h.status,
                weight,
            }
        })
        .collect()
}

/// Numeric status code shared with shaders and the FFI packed buffers.
pub fn status_code(status: HorizonStatus) -> f32 {
    match status {
        HorizonStatus::Calm => 0.0,
        HorizonStatus::Approaching => 1.0,
        HorizonStatus::ActionWindow => 2.0,
        HorizonStatus::Urgent => 3.0,
        HorizonStatus::Expired => 4.0,
        HorizonStatus::Resolved => 5.0,
    }
}

/// Packs radar nodes as `[t, lane, status, weight] × n` for zero-copy GPU upload.
pub fn pack_radar_nodes(nodes: &[RadarNode]) -> Vec<f32> {
    let mut packed = Vec::with_capacity(nodes.len() * 4);
    for node in nodes {
        packed.extend_from_slice(&[node.t, node.lane, status_code(node.status), node.weight]);
    }
    packed
}

/// Next due date after renewing an item (skips cycles already in the past).
pub fn next_due_after_renewal(item: &Item, today: NaiveDate) -> Option<NaiveDate> {
    if item.recurrence_type == RecurrenceType::None {
        return None;
    }
    let mut steps = 1;
    loop {
        let candidate = step_recurrence(
            item.due_date,
            item.recurrence_type,
            item.recurrence_interval_days,
            steps,
        )?;
        if candidate > today || steps >= 10_000 {
            return Some(candidate);
        }
        steps += 1;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::{ItemDraft, PackFlag};

    fn d(y: i32, m: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, day).expect("valid date")
    }

    fn item(category: Category, due: NaiveDate, notice: u32) -> Item {
        let mut draft = ItemDraft::new(1, "Test", category, due);
        draft.notice_period_days = notice;
        Item::from_draft(7, draft, "2026-01-01T00:00:00Z")
    }

    #[test]
    fn statuses_follow_the_window() {
        let today = d(2026, 12, 12);
        let due = d(2027, 1, 11); // 30 days ahead
        let mut it = item(Category::ContractPromo, due, 30);
        assert_eq!(evaluate(&it, today).status, HorizonStatus::ActionWindow);
        it.notice_period_days = 20;
        assert_eq!(evaluate(&it, today).status, HorizonStatus::Approaching);
        it.notice_period_days = 0;
        it.due_date = d(2027, 6, 1);
        assert_eq!(evaluate(&it, today).status, HorizonStatus::Calm);
        it.due_date = d(2026, 12, 10);
        assert_eq!(evaluate(&it, today).status, HorizonStatus::Expired);
        it.due_date = d(2026, 12, 14);
        it.notice_period_days = 30;
        assert_eq!(evaluate(&it, today).status, HorizonStatus::Urgent);
        it.status = ItemStatus::Resolved;
        assert_eq!(evaluate(&it, today).status, HorizonStatus::Resolved);
    }

    #[test]
    fn promo_cliff_risk_and_headline() {
        let today = d(2026, 12, 12);
        let mut it = item(Category::ContractPromo, d(2027, 1, 2), 30);
        it.amount_cents = Some(2_490);
        it.post_promo_amount_cents = Some(3_990);
        it.is_promo_cliff = true;
        it.recurrence_type = RecurrenceType::Monthly;
        let h = evaluate(&it, today);
        assert_eq!(h.annual_promo_jump_risk_cents, Some(18_000));
        assert_eq!(h.annualized_cost_cents, Some(29_880));
        assert_eq!(h.monthly_equivalent_cents, Some(2_490));
        assert_eq!(h.headline, "Agisci entro 21 giorni: poi +€ 15,00/mese");
    }

    #[test]
    fn open_return_window_becomes_the_focus() {
        let today = d(2026, 12, 12);
        let mut it = item(Category::WarrantyReturn, d(2028, 12, 7), 30);
        it.purchase_date = Some(d(2026, 12, 7));
        it.return_window_days = Some(14);
        it.warranty_months = Some(24);
        let h = evaluate(&it, today);
        assert_eq!(h.focus, FocusKind::ReturnWindow);
        assert_eq!(h.focus_date, d(2026, 12, 21));
        assert_eq!(h.status, HorizonStatus::ActionWindow);
        assert_eq!(h.warranty_end, Some(d(2028, 12, 7)));
        assert_eq!(h.headline, "Reso possibile ancora 9 giorni");
        // After the return window closes the warranty end takes over.
        let later = evaluate(&it, d(2027, 1, 10));
        assert_eq!(later.focus, FocusKind::Due);
        assert_eq!(later.status, HorizonStatus::Calm);
    }

    #[test]
    fn snooze_defers_but_never_hides_expiry() {
        let today = d(2026, 12, 12);
        let mut it = item(Category::SubscriptionTrial, d(2026, 12, 13), 2);
        assert_eq!(evaluate(&it, today).status, HorizonStatus::Urgent);
        it.snoozed_until = Some(d(2026, 12, 13));
        let snoozed = evaluate(&it, today);
        assert!(snoozed.is_snoozed);
        assert_eq!(snoozed.status, HorizonStatus::Approaching);
        assert_eq!(evaluate(&it, d(2026, 12, 13)).status, HorizonStatus::Urgent);
        assert_eq!(
            evaluate(&it, d(2026, 12, 15)).status,
            HorizonStatus::Expired
        );
    }

    #[test]
    fn dual_zone_ratios_for_monthly_cycle() {
        let today = d(2027, 1, 16);
        let mut it = item(Category::ContractPromo, d(2027, 2, 1), 10);
        it.recurrence_type = RecurrenceType::Monthly;
        let h = evaluate(&it, today);
        assert_eq!(h.cycle_start, d(2027, 1, 1));
        assert!((h.progress_ratio - 15.0 / 31.0).abs() < 1e-9);
        assert!((h.action_zone_start_ratio - 21.0 / 31.0).abs() < 1e-9);
    }

    #[test]
    fn leap_years_are_handled() {
        let mut it = item(Category::VehicleAsset, d(2028, 2, 29), 30);
        it.recurrence_type = RecurrenceType::Annual;
        assert_eq!(
            next_due_after_renewal(&it, d(2028, 3, 1)),
            Some(d(2029, 2, 28))
        );
        let h = evaluate(&it, d(2028, 2, 1));
        assert_eq!(h.action_window_start, d(2028, 1, 30));
        assert_eq!(h.days_until_due, 28);
    }

    #[test]
    fn timeline_starts_today_when_the_deadline_is_cycles_away() {
        // Monthly fibre plan whose promo ends next November.
        let today = d(2026, 12, 12);
        let mut it = item(Category::ContractPromo, d(2027, 11, 15), 30);
        it.recurrence_type = RecurrenceType::Monthly;
        let h = evaluate(&it, today);
        assert_eq!(h.cycle_start, today);
        assert_eq!(h.progress_ratio, 0.0);
        // 308 of the 338 days left are safe: the zone is the last stretch.
        assert!((h.action_zone_start_ratio - 308.0 / 338.0).abs() < 1e-9);

        // A known purchase date tells the whole story instead.
        it.purchase_date = Some(d(2025, 11, 15));
        let h = evaluate(&it, today);
        assert_eq!(h.cycle_start, d(2025, 11, 15));
        assert!(h.progress_ratio > 0.5 && h.progress_ratio < h.action_zone_start_ratio);

        // Notice longer than the cycle: the open window stays fully visible.
        it.purchase_date = None;
        it.due_date = d(2027, 2, 10);
        it.notice_period_days = 90;
        let h = evaluate(&it, today);
        assert_eq!(h.cycle_start, h.action_window_start);
        assert_eq!(h.action_zone_start_ratio, 0.0);
        assert!(h.progress_ratio > 0.0);
    }

    #[test]
    fn a_trial_starts_when_it_was_activated() {
        // 7-day trial started yesterday, then 24 €/month.
        let today = d(2026, 12, 12);
        let mut it = item(Category::SubscriptionTrial, d(2026, 12, 18), 2);
        it.recurrence_type = RecurrenceType::Monthly;
        it.purchase_date = Some(d(2026, 12, 11));
        let h = evaluate(&it, today);
        assert_eq!(h.cycle_start, d(2026, 12, 11));
        assert!((h.progress_ratio - 1.0 / 7.0).abs() < 1e-9);
        assert!((h.action_zone_start_ratio - 5.0 / 7.0).abs() < 1e-9);
        // Once it is a regular monthly plan the purchase date is history.
        it.due_date = d(2027, 3, 18);
        assert_eq!(evaluate(&it, d(2027, 3, 1)).cycle_start, d(2027, 2, 18));
    }

    #[test]
    fn promo_headline_reads_naturally_on_the_last_day() {
        let mut it = item(Category::ContractPromo, d(2026, 12, 13), 30);
        it.amount_cents = Some(2_490);
        it.post_promo_amount_cents = Some(3_990);
        it.is_promo_cliff = true;
        it.recurrence_type = RecurrenceType::Monthly;
        assert_eq!(
            evaluate(&it, d(2026, 12, 12)).headline,
            "Agisci entro domani: poi +€ 15,00/mese"
        );
        assert_eq!(
            evaluate(&it, d(2026, 12, 13)).headline,
            "Il prezzo sale oggi: +€ 15,00/mese"
        );
    }

    #[test]
    fn renewal_skips_missed_cycles() {
        let mut it = item(Category::SubscriptionTrial, d(2026, 1, 5), 3);
        it.recurrence_type = RecurrenceType::Monthly;
        assert_eq!(
            next_due_after_renewal(&it, d(2026, 4, 20)),
            Some(d(2026, 5, 5))
        );
        it.recurrence_type = RecurrenceType::None;
        assert_eq!(next_due_after_renewal(&it, d(2026, 4, 20)), None);
    }

    #[test]
    fn summary_headlines() {
        let today = d(2026, 12, 12);
        let urgent = evaluate(&item(Category::Custom, d(2026, 12, 13), 7), today);
        let window = evaluate(&item(Category::Custom, d(2027, 1, 1), 30), today);
        let calm = evaluate(&item(Category::Custom, d(2028, 1, 1), 30), today);
        assert_eq!(
            summarize(std::slice::from_ref(&calm)).headline,
            "Orizzonte Sereno"
        );
        assert_eq!(
            summarize(&[window.clone(), window.clone()]).headline,
            "2 Finestre Aperte"
        );
        let all = summarize(&[urgent, window, calm]);
        assert_eq!(all.headline, "1 Azione Urgente");
        assert_eq!(all.tone, HorizonStatus::Urgent);
    }

    #[test]
    fn radar_layout_is_bounded_and_packed() {
        let today = d(2026, 12, 12);
        let mut list = Vec::new();
        for (idx, days) in [1_i64, 20, 45, 400].iter().enumerate() {
            let mut it = item(Category::Custom, add_days(today, *days), 14);
            it.id = idx as i64 + 1;
            it.pack_flags = vec![PackFlag::Travel];
            list.push(evaluate(&it, today));
        }
        let nodes = radar_layout(&list, 90);
        assert_eq!(
            nodes.len(),
            3,
            "the 400-day item is beyond a 90-day horizon"
        );
        for node in &nodes {
            assert!((0.0..=1.0).contains(&node.t));
            assert!((0.0..=1.0).contains(&node.lane));
        }
        assert_eq!(pack_radar_nodes(&nodes).len(), 12);
    }

    #[test]
    fn buckets_group_the_list() {
        let today = d(2026, 12, 12);
        let near = evaluate(&item(Category::Custom, d(2026, 12, 18), 0), today);
        let month = evaluate(&item(Category::Custom, d(2027, 1, 5), 0), today);
        let later = evaluate(&item(Category::Custom, d(2027, 9, 1), 0), today);
        assert_eq!(bucket(&near), HorizonBucket::ThisWeek);
        assert_eq!(bucket(&month), HorizonBucket::ThisMonth);
        assert_eq!(bucket(&later), HorizonBucket::Later);
    }
}
