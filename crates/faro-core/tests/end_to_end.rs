//! End-to-end: natural language → SQLite vault → horizon → projection →
//! encrypted backup → restore on a fresh device.

use chrono::NaiveDate;
use faro_core::crypto::vault_backup::{
    export_backup_json, import_backup_json, inspect_backup_json,
};
use faro_core::engine::action_kit::{ActionKitKind, available_kinds, generate};
use faro_core::engine::action_window::{evaluate, sort_by_urgency, summarize};
use faro_core::engine::cost_projection::{DEFAULT_PEAK_FACTOR, project_12_months};
use faro_core::engine::nlp_parser::parse_smart_input;
use faro_core::storage::repository::{ItemFilter, Repository};
use faro_core::{HolderProfile, HorizonStatus};

const PRESETS: [&str; 4] = [
    "Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg",
    "Passaporto scade 18 agosto 2027",
    "Cuffie Sony 299€ comprate oggi garanzia 24 mesi reso 14gg",
    "Prova gratuita Adobe 7 giorni poi 24€",
];

fn today() -> NaiveDate {
    NaiveDate::from_ymd_opt(2026, 12, 12).expect("date")
}

#[test]
fn natural_language_to_encrypted_backup_and_back() {
    let dir = tempfile::tempdir().expect("tempdir");
    let repo = Repository::open(dir.path().join("vault.db")).expect("open vault");
    let spaces = repo.ensure_default_spaces().expect("spaces");

    for preset in PRESETS {
        let parsed = parse_smart_input(preset, today());
        let draft = parsed
            .to_draft(spaces[0].id)
            .unwrap_or_else(|| panic!("preset without due date: {preset}"));
        repo.create_item(&draft).expect("create item");
    }
    let items = repo.list_items(ItemFilter::default()).expect("items");
    assert_eq!(items.len(), 4);

    let mut horizons: Vec<_> = items.iter().map(|i| evaluate(i, today())).collect();
    sort_by_urgency(&mut horizons);
    let summary = summarize(&horizons);
    // Cuffie: return window open (14 days) → action window; trial: 7 days, notice 2 → approaching.
    assert!(summary.action_window_count + summary.urgent_count >= 1);
    assert_eq!(
        horizons
            .iter()
            .filter(|h| h.status == HorizonStatus::Expired)
            .count(),
        0
    );

    let projection = project_12_months(&items, today(), DEFAULT_PEAK_FACTOR);
    // Fibra: 12 monthly payments; trial: post-trial 24€ from 19 Dec on; passport one-off without amount.
    assert!(projection.total_cents > 12 * 2_490);
    assert!(projection.promo_cliff_exposure_cents > 0);

    let cuffie = items
        .iter()
        .find(|i| i.title == "Cuffie Sony")
        .expect("cuffie");
    assert_eq!(
        available_kinds(cuffie, today()),
        vec![ActionKitKind::Withdrawal, ActionKitKind::LegalWarranty]
    );
    let letter = generate(
        ActionKitKind::LegalWarranty,
        cuffie,
        &HolderProfile::default(),
        today(),
    );
    assert!(letter.body.contains("Codice del Consumo"));

    let backup = repo.export_backup().expect("export");
    let sealed = export_backup_json(&backup, Some("una passphrase lunga")).expect("seal");
    assert!(inspect_backup_json(&sealed).expect("inspect").encrypted);
    assert!(
        !sealed.contains("Fastweb"),
        "no plaintext leaks into the sealed file"
    );

    let restored = import_backup_json(&sealed, Some("una passphrase lunga")).expect("open");
    let mut fresh = Repository::open_in_memory().expect("fresh device");
    let summary = fresh.import_backup(&restored).expect("import");
    assert_eq!(summary.items, 4);
    assert_eq!(
        fresh.list_items(ItemFilter::default()).expect("items"),
        items
    );
}
