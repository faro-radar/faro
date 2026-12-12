//! Multi-step local notification plan: Action Window opening, mid-window
//! reminder and a final 24-hour warning, shifted out of quiet hours.

use chrono::{NaiveDate, NaiveDateTime, NaiveTime, Timelike};
use serde::{Deserialize, Serialize};

use crate::domain::dates::add_days;
use crate::domain::{Item, ItemStatus, QuietHours};
use crate::engine::action_window::{FocusKind, evaluate};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum NotificationStep {
    WindowOpens,
    MidWindow,
    DayBefore,
}

impl NotificationStep {
    fn index(self) -> i64 {
        match self {
            NotificationStep::WindowOpens => 1,
            NotificationStep::MidWindow => 2,
            NotificationStep::DayBefore => 3,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlannedNotification {
    /// Stable id (fits a 32-bit platform notification id).
    pub id: i32,
    pub item_id: i64,
    pub step: NotificationStep,
    pub fire_at: NaiveDateTime,
    pub title: String,
    pub body: String,
}

fn in_quiet_hours(time: NaiveTime, quiet: QuietHours) -> bool {
    if !quiet.enabled {
        return false;
    }
    let minute = (time.hour() * 60 + time.minute()) as u16;
    if quiet.start_minute <= quiet.end_minute {
        minute >= quiet.start_minute && minute < quiet.end_minute
    } else {
        minute >= quiet.start_minute || minute < quiet.end_minute
    }
}

/// Moves a timestamp to the end of quiet hours when it falls inside them.
pub fn shift_out_of_quiet_hours(at: NaiveDateTime, quiet: QuietHours) -> NaiveDateTime {
    if !in_quiet_hours(at.time(), quiet) {
        return at;
    }
    let end = NaiveTime::from_hms_opt(
        u32::from(quiet.end_minute / 60),
        u32::from(quiet.end_minute % 60),
        0,
    )
    .unwrap_or(NaiveTime::MIN);
    let date = if at.time() >= end {
        add_days(at.date(), 1)
    } else {
        at.date()
    };
    date.and_time(end)
}

/// Plans the notifications of every active item from `now` on.
pub fn plan(
    items: &[Item],
    now: NaiveDateTime,
    preferred: NaiveTime,
    quiet: QuietHours,
) -> Vec<PlannedNotification> {
    let today: NaiveDate = now.date();
    let mut out = Vec::new();
    for item in items.iter().filter(|i| i.status == ItemStatus::Active) {
        let horizon = evaluate(item, today);
        let focus = horizon.focus_date;
        let window_start = horizon.action_window_start;
        let notice = (focus - window_start).num_days();
        let what = match horizon.focus {
            FocusKind::ReturnWindow => "il reso",
            FocusKind::Due => "la scadenza",
        };
        let mut steps = vec![(NotificationStep::WindowOpens, window_start)];
        if notice >= 4 {
            steps.push((
                NotificationStep::MidWindow,
                add_days(window_start, notice / 2),
            ));
        }
        steps.push((NotificationStep::DayBefore, add_days(focus, -1)));
        let mut seen_days = Vec::new();
        for (step, day) in steps {
            if seen_days.contains(&day) {
                continue;
            }
            let mut at = shift_out_of_quiet_hours(day.and_time(preferred), quiet);
            if let Some(until) = item.snoozed_until
                && at.date() < until
            {
                at = shift_out_of_quiet_hours(until.and_time(preferred), quiet);
            }
            if at <= now || at.date() > focus {
                continue;
            }
            seen_days.push(day);
            let days_left = (focus - at.date()).num_days();
            let (title, body) = match step {
                NotificationStep::WindowOpens => (
                    format!("Finestra aperta · {}", item.title),
                    format!(
                        "Hai {days_left} giorni per {what}: ora è il momento giusto per agire."
                    ),
                ),
                NotificationStep::MidWindow => (
                    format!("A metà finestra · {}", item.title),
                    format!("Mancano {days_left} giorni per {what}."),
                ),
                NotificationStep::DayBefore => (
                    format!("Domani scade · {}", item.title),
                    format!("Ultime 24 ore per {what}. Apri l'Action Kit e chiudi la pratica."),
                ),
            };
            let id = i32::try_from((item.id.rem_euclid(200_000_000)) * 10 + step.index())
                .unwrap_or(i32::MAX);
            out.push(PlannedNotification {
                id,
                item_id: item.id,
                step,
                fire_at: at,
                title,
                body,
            });
        }
    }
    out.sort_by(|a, b| a.fire_at.cmp(&b.fire_at).then(a.id.cmp(&b.id)));
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::{Category, ItemDraft};

    fn at(y: i32, m: u32, d: u32, h: u32, min: u32) -> NaiveDateTime {
        NaiveDate::from_ymd_opt(y, m, d)
            .and_then(|date| date.and_hms_opt(h, min, 0))
            .expect("datetime")
    }

    fn nine() -> NaiveTime {
        NaiveTime::from_hms_opt(9, 0, 0).expect("time")
    }

    #[test]
    fn three_steps_for_a_wide_window() {
        let mut draft = ItemDraft::new(
            1,
            "Fibra",
            Category::ContractPromo,
            NaiveDate::from_ymd_opt(2027, 1, 31).expect("d"),
        );
        draft.notice_period_days = 30;
        let item = Item::from_draft(4, draft, "2026-01-01T00:00:00Z");
        let plan = plan(
            &[item],
            at(2026, 12, 12, 10, 0),
            nine(),
            QuietHours::default(),
        );
        let steps: Vec<_> = plan.iter().map(|p| (p.step, p.fire_at)).collect();
        assert_eq!(
            steps,
            vec![
                (NotificationStep::WindowOpens, at(2027, 1, 1, 9, 0)),
                (NotificationStep::MidWindow, at(2027, 1, 16, 9, 0)),
                (NotificationStep::DayBefore, at(2027, 1, 30, 9, 0)),
            ]
        );
        assert_eq!(plan[0].id, 41);
        assert!(plan[2].title.starts_with("Domani scade"));
    }

    #[test]
    fn quiet_hours_shift_and_past_steps_are_skipped() {
        let quiet = QuietHours {
            enabled: true,
            start_minute: 22 * 60,
            end_minute: 8 * 60,
        };
        assert_eq!(
            shift_out_of_quiet_hours(at(2027, 1, 1, 23, 30), quiet),
            at(2027, 1, 2, 8, 0)
        );
        assert_eq!(
            shift_out_of_quiet_hours(at(2027, 1, 1, 6, 0), quiet),
            at(2027, 1, 1, 8, 0)
        );
        assert_eq!(
            shift_out_of_quiet_hours(at(2027, 1, 1, 12, 0), quiet),
            at(2027, 1, 1, 12, 0)
        );
        let early = NaiveTime::from_hms_opt(7, 0, 0).expect("time");
        let mut draft = ItemDraft::new(
            1,
            "Prova",
            Category::SubscriptionTrial,
            NaiveDate::from_ymd_opt(2026, 12, 14).expect("d"),
        );
        draft.notice_period_days = 2;
        let item = Item::from_draft(9, draft, "2026-01-01T00:00:00Z");
        let plan = plan(&[item], at(2026, 12, 12, 10, 0), early, quiet);
        assert_eq!(plan.len(), 1, "window opening is already in the past");
        assert_eq!(plan[0].step, NotificationStep::DayBefore);
        assert_eq!(plan[0].fire_at, at(2026, 12, 13, 8, 0));
    }
}
