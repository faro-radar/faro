//! Property-based tests: invariants that must hold for *any* input.

use chrono::{Datelike, NaiveDate};
use faro_core::crypto::vault_backup::{KdfParams, decrypt_bytes, encrypt_bytes_with};
use faro_core::domain::dates::{MONTHS_IT, add_days, add_months, days_between};
use faro_core::domain::money::{format_money_en, format_money_it};
use faro_core::engine::action_window::{evaluate, urgent_threshold};
use faro_core::engine::cost_projection::{DEFAULT_PEAK_FACTOR, project_12_months};
use faro_core::engine::nlp_parser::parse_smart_input;
use faro_core::engine::search::search;
use faro_core::{Category, HorizonStatus, Item, ItemDraft, ItemStatus, RecurrenceType};
use proptest::prelude::*;

fn date_strategy() -> impl Strategy<Value = NaiveDate> {
    // 1990-01-01 ..= 2099-12-31
    (0i64..40_542)
        .prop_map(|offset| add_days(NaiveDate::from_ymd_opt(1990, 1, 1).expect("base"), offset))
}

fn category_strategy() -> impl Strategy<Value = Category> {
    prop::sample::select(Category::ALL.to_vec())
}

fn recurrence_strategy() -> impl Strategy<Value = (RecurrenceType, Option<u32>)> {
    prop_oneof![
        Just((RecurrenceType::None, None)),
        Just((RecurrenceType::Monthly, None)),
        Just((RecurrenceType::Quarterly, None)),
        Just((RecurrenceType::Semiannual, None)),
        Just((RecurrenceType::Annual, None)),
        Just((RecurrenceType::Biennial, None)),
        (1u32..400).prop_map(|d| (RecurrenceType::CustomDays, Some(d))),
    ]
}

prop_compose! {
    fn item_strategy()(
        id in 1i64..10_000,
        category in category_strategy(),
        due in date_strategy(),
        notice in 0u32..400,
        purchase_offset in prop::option::of(0i64..900),
        return_days in prop::option::of(1u32..60),
        warranty in prop::option::of(1u32..60),
        (recurrence, interval) in recurrence_strategy(),
        amount in prop::option::of(0i64..500_000),
        promo in prop::option::of(1i64..500_000),
        snooze in prop::option::of(0i64..30),
        status in prop::sample::select(vec![ItemStatus::Active, ItemStatus::Active, ItemStatus::Resolved]),
    ) -> Item {
        let mut draft = ItemDraft::new(1, "Elemento", category, due);
        draft.notice_period_days = notice;
        draft.purchase_date = purchase_offset.map(|o| add_days(due, -o));
        draft.return_window_days = return_days;
        draft.warranty_months = warranty;
        draft.recurrence_type = recurrence;
        draft.recurrence_interval_days = interval;
        draft.amount_cents = amount;
        draft.is_promo_cliff = promo.is_some();
        draft.post_promo_amount_cents = promo;
        let mut item = Item::from_draft(id, draft, "2026-01-01T00:00:00Z");
        item.snoozed_until = snooze.map(|s| add_days(due, -s));
        item.status = status;
        item
    }
}

proptest! {
    #![proptest_config(ProptestConfig { cases: 256, ..ProptestConfig::default() })]

    #[test]
    fn parser_never_panics_and_spans_are_well_formed(text in "\\PC{0,160}", today in date_strategy()) {
        let parsed = parse_smart_input(&text, today);
        let utf16_len = parsed.input.encode_utf16().count();
        let mut last_end = 0;
        for span in &parsed.spans {
            prop_assert!(span.start < span.end, "empty span {span:?}");
            prop_assert!(span.end <= utf16_len);
            prop_assert!(span.start >= last_end, "overlap at {span:?}");
            last_end = span.end;
        }
        prop_assert!((0.0..=1.0).contains(&parsed.confidence));
    }

    #[test]
    fn parser_handles_realistic_noise(
        words in prop::collection::vec(prop::sample::select(vec![
            "Fibra", "scade", "il", "15", "novembre", "24,90€", "poi", "39,90€", "preavviso", "30gg",
            "garanzia", "24", "mesi", "reso", "14", "giorni", "tra", "domani", "€", "/", "ogni", "mese",
            "prova", "gratuita", "Netflix", "2027", "12/03/2028", "passaporto", "-", "di",
        ]), 0..14),
        today in date_strategy(),
    ) {
        let text = words.join(" ");
        let parsed = parse_smart_input(&text, today);
        if let Some(draft) = parsed.to_draft(1) {
            prop_assert!(draft.notice_period_days <= 3_650);
            prop_assert!(draft.amount_cents.is_none_or(|a| a >= 0));
        }
    }

    #[test]
    fn italian_and_english_amounts_roundtrip(cents in 1i64..10_000_000_000) {
        let today = NaiveDate::from_ymd_opt(2026, 12, 12).expect("date");
        let it = parse_smart_input(&format!("Abbonamento {}", format_money_it(cents, "EUR")), today);
        prop_assert_eq!(it.amount_cents, Some(cents));
        let en = parse_smart_input(&format!("Subscription {}", format_money_en(cents, "EUR")), today);
        prop_assert_eq!(en.amount_cents, Some(cents));
    }

    #[test]
    fn numeric_and_named_dates_roundtrip(date in date_strategy()) {
        let today = NaiveDate::from_ymd_opt(1980, 1, 1).expect("date");
        let numeric = parse_smart_input(&format!("Scade il {}/{}/{}", date.day(), date.month(), date.year()), today);
        prop_assert_eq!(numeric.due_date, Some(date));
        let named = parse_smart_input(
            &format!("Rinnovo {} {} {}", date.day(), MONTHS_IT[date.month0() as usize], date.year()),
            today,
        );
        prop_assert_eq!(named.due_date, Some(date));
    }

    #[test]
    fn explicit_notice_roundtrips(days in 1u32..=365) {
        let today = NaiveDate::from_ymd_opt(2026, 12, 12).expect("date");
        let parsed = parse_smart_input(&format!("Contratto preavviso {days} giorni scade il 1/1/2030"), today);
        prop_assert_eq!(parsed.notice_period_days, Some(days));
        prop_assert_eq!(parsed.due_date, NaiveDate::from_ymd_opt(2030, 1, 1));
    }

    #[test]
    fn horizon_invariants(item in item_strategy(), today in date_strategy()) {
        let h = evaluate(&item, today);
        prop_assert!((0.0..=1.0).contains(&h.progress_ratio));
        prop_assert!((0.0..=1.0).contains(&h.action_zone_start_ratio));
        prop_assert_eq!(h.days_until_due, days_between(today, item.due_date));
        prop_assert!(h.cycle_start < h.focus_date);
        match h.status {
            HorizonStatus::Resolved => prop_assert!(item.status != ItemStatus::Active),
            HorizonStatus::Expired => prop_assert!(h.days_until_focus < 0),
            HorizonStatus::Urgent => {
                prop_assert!(today >= h.action_window_start);
                prop_assert!(h.days_until_focus <= urgent_threshold(item.notice_period_days.max(item.return_window_days.unwrap_or(0))));
                prop_assert!(!h.is_snoozed);
            }
            HorizonStatus::ActionWindow => {
                prop_assert!(today >= h.action_window_start);
                prop_assert!(!h.is_snoozed);
            }
            HorizonStatus::Approaching | HorizonStatus::Calm => prop_assert!(h.days_until_focus >= 0),
        }
        if let Some(risk) = h.annual_promo_jump_risk_cents {
            prop_assert!(risk > 0);
        }
    }

    #[test]
    fn month_arithmetic_is_consistent(date in date_strategy(), months in -1_200i32..1_200) {
        let shifted = add_months(date, months);
        let total = |d: NaiveDate| d.year() * 12 + d.month0() as i32;
        prop_assert_eq!(total(shifted) - total(date), months);
        prop_assert!(shifted.day() <= date.day());
    }

    #[test]
    fn projection_totals_add_up(items in prop::collection::vec(item_strategy(), 0..25), today in date_strategy()) {
        let p = project_12_months(&items, today, DEFAULT_PEAK_FACTOR);
        prop_assert_eq!(p.months.len(), 12);
        let sum: i64 = p.months.iter().map(|m| m.total_cents).sum();
        prop_assert_eq!(sum, p.total_cents);
        for (index, month) in p.months.iter().enumerate() {
            let payments: i64 = month.payments.iter().map(|x| x.amount_cents).sum();
            prop_assert_eq!(payments, month.total_cents);
            for pay in &month.payments {
                prop_assert!(pay.date >= p.start && pay.date < p.end_exclusive);
                prop_assert_eq!(pay.date.month(), month.month);
            }
            prop_assert_eq!(month.is_heavy, p.heavy_month_indices.contains(&index));
            if month.is_heavy {
                prop_assert!(month.total_cents > p.peak_threshold_cents);
            }
        }
        let category_sum: i64 = p.by_category.iter().map(|c| c.total_cents).sum();
        prop_assert_eq!(category_sum, p.total_cents);
    }

    #[test]
    fn encryption_roundtrips_any_payload(payload in prop::collection::vec(any::<u8>(), 0..512), pass in "[a-zA-Z0-9 ]{8,24}") {
        let fast = KdfParams { memory_kib: 64, iterations: 1, parallelism: 1 };
        let envelope = encrypt_bytes_with(&payload, &pass, fast).expect("encrypt");
        let plain = decrypt_bytes(&envelope, &pass).expect("decrypt");
        prop_assert_eq!(plain.as_slice(), payload.as_slice());
        let wrong = format!("{pass}!");
        prop_assert!(decrypt_bytes(&envelope, &wrong).is_err());
    }

    #[test]
    fn every_item_is_found_by_its_title(titles in prop::collection::vec("[a-zA-Zàèéìòù]{3,12}( [a-zA-Z]{3,10})?", 1..12)) {
        let due = NaiveDate::from_ymd_opt(2027, 1, 1).expect("date");
        let items: Vec<Item> = titles
            .iter()
            .enumerate()
            .map(|(i, t)| Item::from_draft(i as i64 + 1, ItemDraft::new(1, t.clone(), Category::Custom, due), "t"))
            .collect();
        for item in &items {
            let hits = search(&items, &item.title);
            prop_assert!(hits.iter().any(|h| h.item_id == item.id), "{} not found", item.title);
        }
    }
}
