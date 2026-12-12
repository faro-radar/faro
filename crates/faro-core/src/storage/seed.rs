//! Rich Italian demo data, relative to `today` so the app is alive from the
//! first second: a Promo Cliff, a trial ending tomorrow, an open 14-day return,
//! the passport 6-month rule, RCA history with a renegotiated premium and real
//! savings recorded this year.

use chrono::{Datelike, NaiveDate};

use crate::domain::dates::{add_days, add_months, ymd};
use crate::domain::{
    Category, Item, ItemDraft, NewSpace, PackFlag, RecurrenceType, SavingsReason, Space,
};
use crate::engine::nlp_parser::next_day_of_month;

/// Default life areas (also used when starting from scratch).
pub fn default_spaces() -> Vec<NewSpace> {
    [
        ("Personale", "user", "#60A5FA"),
        ("Casa", "house", "#A78BFA"),
        ("Auto & Moto", "car", "#38BDF8"),
        ("Tech & Acquisti", "cpu", "#34D399"),
        ("Abbonamenti", "repeat", "#F59E0B"),
        ("Famiglia", "users", "#2DD4BF"),
    ]
    .into_iter()
    .enumerate()
    .map(|(index, (name, icon, accent))| NewSpace {
        name: name.to_owned(),
        icon: icon.to_owned(),
        accent_hex: accent.to_owned(),
        sort_order: index as i32,
    })
    .collect()
}

pub const SPACE_PERSONALE: usize = 0;
pub const SPACE_CASA: usize = 1;
pub const SPACE_AUTO: usize = 2;
pub const SPACE_TECH: usize = 3;
pub const SPACE_ABBONAMENTI: usize = 4;
pub const SPACE_FAMIGLIA: usize = 5;

/// A demo item, referencing its space by index in [`default_spaces`].
#[derive(Debug, Clone)]
pub struct DemoItem {
    pub space_index: usize,
    pub draft: ItemDraft,
}

/// A completed past cycle for a demo item.
#[derive(Debug, Clone)]
pub struct DemoHistory {
    pub item_index: usize,
    pub cycle_start: NaiveDate,
    pub cycle_end: NaiveDate,
    pub amount_paid_cents: i64,
    pub notes: Option<String>,
}

/// A saving recorded this year.
#[derive(Debug, Clone)]
pub struct DemoSaving {
    pub item_index: Option<usize>,
    pub title: String,
    pub reason: SavingsReason,
    pub saved_amount_cents: i64,
    pub recorded_at: NaiveDate,
}

#[derive(Debug, Clone)]
pub struct DemoDataset {
    pub spaces: Vec<NewSpace>,
    pub items: Vec<DemoItem>,
    pub history: Vec<DemoHistory>,
    pub savings: Vec<DemoSaving>,
}

fn draft(title: &str, category: Category, due: NaiveDate, notice: u32) -> ItemDraft {
    let mut d = ItemDraft::new(0, title, category, due);
    d.notice_period_days = notice;
    d
}

fn s(value: &str) -> Option<String> {
    Some(value.to_owned())
}

/// The 12 demo items, history and savings for `today`.
pub fn demo_dataset(today: NaiveDate) -> DemoDataset {
    let mut items = Vec::with_capacity(12);

    // 1 — Passport: 6-month rule, window opens in ~20 days.
    let mut passport = draft(
        "Passaporto",
        Category::IdentityDocument,
        add_days(today, 200),
        180,
    );
    passport.policy_or_doc_number = s("YB4829173");
    passport.amount_cents = Some(11_600);
    passport.pack_flags = vec![PackFlag::Travel];
    passport.tags = vec!["viaggi".into(), "documenti".into()];
    passport.notes = s(
        "Rinnovo su appuntamento in Questura (Agenda Passaporto). Servono 2 foto e la ricevuta del contrassegno.",
    );
    items.push(DemoItem {
        space_index: SPACE_PERSONALE,
        draft: passport,
    });

    // 2 — Daughter's ID card: window open.
    let mut cie = draft(
        "Carta d'Identità di Giulia",
        Category::IdentityDocument,
        add_days(today, 80),
        90,
    );
    cie.policy_or_doc_number = s("CA00412XK");
    cie.amount_cents = Some(2_221);
    cie.pack_flags = vec![PackFlag::Travel];
    cie.tags = vec!["famiglia".into(), "documenti".into()];
    cie.notes = s("Prenotare l'appuntamento CIE in Comune: posti limitati sotto le feste.");
    items.push(DemoItem {
        space_index: SPACE_FAMIGLIA,
        draft: cie,
    });

    // 3 — Fiber Promo Cliff: 24,90 → 39,90 in 21 days.
    let mut fibra = draft(
        "Fibra Fastweb",
        Category::ContractPromo,
        add_days(today, 21),
        30,
    );
    fibra.provider = s("Fastweb");
    fibra.amount_cents = Some(2_490);
    fibra.post_promo_amount_cents = Some(3_990);
    fibra.is_promo_cliff = true;
    fibra.recurrence_type = RecurrenceType::Monthly;
    fibra.customer_code = s("FW-7781203");
    fibra.provider_phone = s("192 193");
    fibra.action_url = s("https://www.fastweb.it/myfastweb/");
    fibra.tags = vec!["casa".into(), "internet".into()];
    fibra.notes =
        s("Promo 24 mesi in scadenza: chiedere la retention o portare il numero altrove.");
    items.push(DemoItem {
        space_index: SPACE_CASA,
        draft: fibra,
    });

    // 4 — Power & gas price lock ending.
    let mut enel = draft(
        "Luce & Gas Enel",
        Category::ContractPromo,
        add_days(today, 95),
        30,
    );
    enel.provider = s("Enel");
    enel.amount_cents = Some(6_200);
    enel.post_promo_amount_cents = Some(8_900);
    enel.is_promo_cliff = true;
    enel.recurrence_type = RecurrenceType::Monthly;
    enel.customer_code = s("EE-4471-0932");
    enel.tags = vec!["casa".into(), "energia".into()];
    enel.notes = s(
        "Prezzo bloccato 12 mesi. Confrontare le offerte sul Portale Offerte ARERA prima della scadenza.",
    );
    items.push(DemoItem {
        space_index: SPACE_CASA,
        draft: enel,
    });

    // 5 — Boiler maintenance with history.
    let mut caldaia = draft(
        "Manutenzione Caldaia",
        Category::HomeMaintenance,
        add_days(today, 140),
        30,
    );
    caldaia.provider = s("Termotecnica Brambilla");
    caldaia.amount_cents = Some(12_000);
    caldaia.recurrence_type = RecurrenceType::Annual;
    caldaia.tags = vec!["casa".into()];
    caldaia.notes = s(
        "Controllo fumi e pulizia bruciatore. Il libretto d'impianto è nel cassetto dell'ingresso.",
    );
    items.push(DemoItem {
        space_index: SPACE_CASA,
        draft: caldaia,
    });

    // 6 — Car insurance: window open, premium renegotiated last year.
    let mut rca = draft("RCA Auto", Category::VehicleAsset, add_days(today, 26), 30);
    rca.provider = s("Prima Assicurazioni");
    rca.amount_cents = Some(54_800);
    rca.recurrence_type = RecurrenceType::Annual;
    rca.policy_or_doc_number = s("RCA-2026-55821");
    rca.pack_flags = vec![PackFlag::Emergency];
    rca.tags = vec!["auto".into(), "assicurazione".into()];
    rca.notes = s(
        "Targa GH 482 KL. Soccorso stradale ACI 803 116. Nessun tacito rinnovo: confrontare i preventivi.",
    );
    items.push(DemoItem {
        space_index: SPACE_AUTO,
        draft: rca,
    });

    // 7 — Inspection, every two years.
    let mut revisione = draft(
        "Revisione Auto",
        Category::VehicleAsset,
        add_days(today, 58),
        30,
    );
    revisione.amount_cents = Some(7_902);
    revisione.recurrence_type = RecurrenceType::Biennial;
    revisione.tags = vec!["auto".into()];
    revisione.notes =
        s("Centro revisioni convenzionato: prenotazione online, portare il libretto.");
    items.push(DemoItem {
        space_index: SPACE_AUTO,
        draft: revisione,
    });

    // 8 — Headphones bought 5 days ago: 14-day return still open.
    let purchase = add_days(today, -5);
    let mut cuffie = draft(
        "Cuffie Sony WH-1000XM6",
        Category::WarrantyReturn,
        add_months(purchase, 24),
        30,
    );
    cuffie.provider = s("MediaWorld");
    cuffie.purchase_date = Some(purchase);
    cuffie.warranty_months = Some(24);
    cuffie.return_window_days = Some(14);
    cuffie.amount_cents = Some(39_900);
    cuffie.serial_number = s("SN-5501-XM6-2291");
    cuffie.customer_code = s("MW-2026-118842");
    cuffie.tags = vec!["tech".into(), "audio".into()];
    cuffie.notes = s("Ordine online: reso gratuito entro 14 giorni dalla consegna.");
    items.push(DemoItem {
        space_index: SPACE_TECH,
        draft: cuffie,
    });

    // 9 — Laptop under legal warranty.
    let bought = add_days(today, -310);
    let mut macbook = draft(
        "MacBook Air M4",
        Category::WarrantyReturn,
        add_months(bought, 24),
        30,
    );
    macbook.provider = s("Apple Store");
    macbook.purchase_date = Some(bought);
    macbook.warranty_months = Some(24);
    macbook.amount_cents = Some(129_900);
    macbook.serial_number = s("C02ZX4M1Q6L7");
    macbook.tags = vec!["tech".into(), "lavoro".into()];
    items.push(DemoItem {
        space_index: SPACE_TECH,
        draft: macbook,
    });

    // 10 — Free trial ending tomorrow.
    let mut adobe = draft(
        "Prova Adobe Creative Cloud",
        Category::SubscriptionTrial,
        add_days(today, 1),
        2,
    );
    adobe.provider = s("Adobe");
    adobe.purchase_date = Some(add_days(today, -6)); // 7-day trial
    adobe.amount_cents = Some(0);
    adobe.post_promo_amount_cents = Some(2_459);
    adobe.is_promo_cliff = true;
    adobe.recurrence_type = RecurrenceType::Monthly;
    adobe.action_url = s("https://account.adobe.com/plans");
    adobe.tags = vec!["abbonamenti".into(), "prova".into()];
    items.push(DemoItem {
        space_index: SPACE_ABBONAMENTI,
        draft: adobe,
    });

    // 11 — Monthly streaming.
    // At least 5 days away so the demo always has exactly one urgent item.
    let netflix_due =
        next_day_of_month(add_days(today, 5), 5).unwrap_or_else(|| add_days(today, 20));
    let mut netflix = draft(
        "Netflix Standard",
        Category::SubscriptionTrial,
        netflix_due,
        3,
    );
    netflix.provider = s("Netflix");
    netflix.amount_cents = Some(1_399);
    netflix.recurrence_type = RecurrenceType::Monthly;
    netflix.tags = vec!["abbonamenti".into(), "streaming".into()];
    items.push(DemoItem {
        space_index: SPACE_ABBONAMENTI,
        draft: netflix,
    });

    // 12 — Six-monthly dental check-up.
    let mut dentista = draft(
        "Visita dentistica",
        Category::HealthRecurring,
        add_days(today, 12),
        14,
    );
    dentista.provider = s("Studio Dentistico Bianchi");
    dentista.amount_cents = Some(9_000);
    dentista.recurrence_type = RecurrenceType::Semiannual;
    dentista.tags = vec!["salute".into(), "famiglia".into()];
    dentista.notes = s("Igiene e controllo. Portare la tessera sanitaria.");
    items.push(DemoItem {
        space_index: SPACE_FAMIGLIA,
        draft: dentista,
    });

    // Completed cycles (the current one lives on the item itself).
    let rca_due = add_days(today, 26);
    let boiler_due = add_days(today, 140);
    let history = vec![
        DemoHistory {
            item_index: 5,
            cycle_start: add_months(rca_due, -36),
            cycle_end: add_months(rca_due, -24),
            amount_paid_cents: 58_900,
            notes: s("Prima polizza con classe 14"),
        },
        DemoHistory {
            item_index: 5,
            cycle_start: add_months(rca_due, -24),
            cycle_end: add_months(rca_due, -12),
            amount_paid_cents: 61_200,
            notes: s("Rincaro di mercato"),
        },
        DemoHistory {
            item_index: 4,
            cycle_start: add_months(boiler_due, -24),
            cycle_end: add_months(boiler_due, -12),
            amount_paid_cents: 11_000,
            notes: None,
        },
    ];

    // Savings recorded this calendar year.
    let year_start = ymd(today.year(), 1, 1).unwrap_or(today);
    let this_year = |days_ago: i64| add_days(today, -days_ago).max(year_start);
    let savings = vec![
        DemoSaving {
            item_index: Some(5),
            title: "RCA rinegoziata: premio da € 612 a € 548".into(),
            reason: SavingsReason::PromoRenegotiated,
            saved_amount_cents: 6_400,
            recorded_at: this_year(339),
        },
        DemoSaving {
            item_index: None,
            title: "Prova Disney+ disdetta 2 giorni prima".into(),
            reason: SavingsReason::TrialCancelled,
            saved_amount_cents: 10_788,
            recorded_at: this_year(60),
        },
        DemoSaving {
            item_index: None,
            title: "Reso Kindle Paperwhite entro 14 giorni".into(),
            reason: SavingsReason::ReturnCompleted,
            saved_amount_cents: 16_999,
            recorded_at: this_year(120),
        },
        DemoSaving {
            item_index: None,
            title: "Palestra non rinnovata in automatico".into(),
            reason: SavingsReason::SubscriptionCut,
            saved_amount_cents: 36_000,
            recorded_at: this_year(200),
        },
    ];

    DemoDataset {
        spaces: default_spaces(),
        items,
        history,
        savings,
    }
}

/// Demo data materialized in memory (ids 1..), for the WASM landing showcase.
pub fn demo_items_materialized(today: NaiveDate) -> (Vec<Space>, Vec<Item>) {
    let dataset = demo_dataset(today);
    let timestamp = format!("{}T09:00:00Z", crate::domain::dates::to_iso(today));
    let spaces = dataset
        .spaces
        .iter()
        .enumerate()
        .map(|(index, s)| Space {
            id: index as i64 + 1,
            name: s.name.clone(),
            icon: s.icon.clone(),
            accent_hex: s.accent_hex.clone(),
            sort_order: s.sort_order,
            created_at: timestamp.clone(),
        })
        .collect();
    let items = dataset
        .items
        .into_iter()
        .enumerate()
        .map(|(index, demo)| {
            let mut draft = demo.draft;
            draft.space_id = demo.space_index as i64 + 1;
            Item::from_draft(index as i64 + 1, draft, &timestamp)
        })
        .collect();
    (spaces, items)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::HorizonStatus;
    use crate::engine::action_window::{evaluate, summarize};

    #[test]
    fn twelve_valid_items_with_a_rich_status_mix() {
        let today = NaiveDate::from_ymd_opt(2026, 12, 12).expect("date");
        let dataset = demo_dataset(today);
        assert_eq!(dataset.items.len(), 12);
        assert_eq!(dataset.spaces.len(), 6);
        for item in &dataset.items {
            assert!(
                item.draft.validate().is_ok(),
                "{} invalid",
                item.draft.title
            );
            assert!(item.space_index < dataset.spaces.len());
        }
        let (_, items) = demo_items_materialized(today);
        let horizons: Vec<_> = items.iter().map(|i| evaluate(i, today)).collect();
        let summary = summarize(&horizons);
        assert_eq!(summary.urgent_count, 1, "Adobe trial ends tomorrow");
        assert!(summary.action_window_count >= 4);
        assert!(summary.approaching_count >= 1);
        assert!(summary.calm_count >= 2);
        assert_eq!(summary.headline, "1 Azione Urgente");
        assert!(
            horizons
                .iter()
                .any(|h| h.return_window.as_ref().is_some_and(|r| r.is_open))
        );
        assert!(horizons.iter().all(|h| h.status != HorizonStatus::Expired));
        let total: i64 = dataset.savings.iter().map(|s| s.saved_amount_cents).sum();
        assert_eq!(total, 70_187);
        assert!(dataset.savings.iter().all(|s| s.recorded_at.year() == 2026));
    }

    #[test]
    fn demo_stays_alive_on_any_day() {
        let mut day = NaiveDate::from_ymd_opt(2027, 1, 1).expect("date");
        for _ in 0..24 {
            let (_, items) = demo_items_materialized(day);
            let horizons: Vec<_> = items.iter().map(|i| evaluate(i, day)).collect();
            assert!(horizons.iter().all(|h| h.status != HorizonStatus::Expired));
            assert_eq!(summarize(&horizons).urgent_count, 1);
            day = add_days(day, 17);
        }
    }
}
