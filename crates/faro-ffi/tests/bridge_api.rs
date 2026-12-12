//! Exercises the exact functions exported to Dart, end to end, on an
//! in-memory vault (one test: the engine is process-global by design).

use std::future::Future;
use std::pin::pin;
use std::task::{Context, Poll, Waker};

use faro_ffi::api::capture::{
    blueprint_input, capture_to_input, list_blueprints, parse_smart_input, preview_card,
};
use faro_ffi::api::engine::{engine_version, init_engine, set_today};
use faro_ffi::api::pulse::pulse_overview;
use faro_ffi::api::settings::{
    clear_all_data, export_backup, get_preferences, import_backup, inspect_backup,
    notification_plan, reset_demo_data, set_preference,
};
use faro_ffi::api::types::{ActionKitKindDto, BucketDto, HorizonStatusDto, SpanKindDto};
use faro_ffi::api::vault::{
    create_item, enhance_receipt, generate_action_kit, get_item_detail, horizon_snapshot,
    render_pdf_page, renew_item, resolve_item, search_vault, snooze_item, vault_overview,
};

/// FRB async functions do no real awaiting internally: one poll completes them.
fn block_on<F: Future>(future: F) -> F::Output {
    let mut future = pin!(future);
    let mut cx = Context::from_waker(Waker::noop());
    loop {
        if let Poll::Ready(value) = future.as_mut().poll(&mut cx) {
            return value;
        }
    }
}

#[test]
fn bridge_api_end_to_end() {
    assert!(!engine_version().is_empty());
    assert!(
        block_on(horizon_snapshot(90)).is_err(),
        "engine must be initialized first"
    );

    let info = block_on(init_engine(":memory:".into(), "2026-12-12".into(), true)).expect("init");
    assert!(info.seeded_demo);
    assert_eq!(info.item_count, 12);
    assert_eq!(info.schema_version, 1);

    // Living Horizon
    let snapshot = block_on(horizon_snapshot(90)).expect("snapshot");
    assert_eq!(snapshot.headline, "1 Azione Urgente");
    assert_eq!(snapshot.tone, HorizonStatusDto::Urgent);
    assert_eq!(snapshot.act_now.len(), 6);
    assert!(snapshot
        .act_now
        .iter()
        .all(|c| c.bucket == BucketDto::ActNow));
    assert_eq!(
        snapshot.radar_nodes.len(),
        snapshot.radar_item_ids.len() * 4
    );
    assert_eq!(snapshot.saved_this_year_cents, 70_187);
    assert_eq!(snapshot.spaces.len(), 6);

    // Magic Capture
    let parsed = parse_smart_input(
        "Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg".into(),
        "2026-12-12".into(),
    )
    .expect("parse");
    assert_eq!(parsed.due_date.as_deref(), Some("2027-11-15"));
    assert!(parsed
        .spans
        .iter()
        .any(|s| s.kind == SpanKindDto::PromoAmount));
    assert!(parsed.parse_micros.is_finite() && parsed.parse_micros >= 0.0);
    let input = capture_to_input(
        "Prova gratuita Canva 14 giorni poi 11,99€".into(),
        snapshot.spaces[4].id,
        "2026-12-12".into(),
    )
    .expect("capture")
    .expect("has due date");
    let preview = preview_card(input.clone(), "2026-12-12".into()).expect("preview");
    assert_eq!(preview.due_date, "2026-12-26");
    let created = block_on(create_item(input)).expect("create");
    assert_eq!(created.space_name, "Abbonamenti");
    assert_eq!(list_blueprints().len(), 28);
    let bp = blueprint_input("car_insurance".into(), 1, "2026-12-12".into()).expect("blueprint");
    assert!(bp.emergency_pack);

    // Item detail, Action Kit, renewal with history
    let rca = snapshot
        .act_now
        .iter()
        .find(|c| c.title == "RCA Auto")
        .expect("rca in act-now");
    let detail = block_on(get_item_detail(rca.id)).expect("detail");
    assert_eq!(detail.timeline.len(), 3);
    assert!(detail.timeline[2].is_current);
    assert_eq!(detail.timeline[2].delta_cents, Some(-6_400));
    assert_eq!(detail.action_kits[0], ActionKitKindDto::RenewalQuote);
    let kit = block_on(generate_action_kit(rca.id, ActionKitKindDto::RenewalQuote)).expect("kit");
    assert!(kit.body.contains("170-bis"));
    let renewed = block_on(renew_item(rca.id, Some(52_000), None)).expect("renew");
    assert_eq!(renewed.archived_amount_cents, Some(54_800));
    assert_eq!(renewed.delta_cents, Some(-2_800));
    assert_eq!(renewed.card.due_date, "2028-01-07");

    // Resolve the trial ending tomorrow and record the saving
    let trial = snapshot
        .act_now
        .iter()
        .find(|c| c.status == HorizonStatusDto::Urgent)
        .expect("urgent trial");
    let resolved = block_on(resolve_item(trial.id, Some(29_508))).expect("resolve");
    assert_eq!(resolved.saved_this_year_cents, 70_187 + 29_508);
    let after = block_on(horizon_snapshot(90)).expect("after");
    assert_eq!(after.urgent_count, 0);

    // Snooze, search, vault packs, pulse
    let dentist = after
        .act_now
        .iter()
        .find(|c| c.title == "Visita dentistica")
        .expect("dentist");
    let snoozed = block_on(snooze_item(dentist.id, 3)).expect("snooze");
    assert!(snoozed.is_snoozed);
    assert_eq!(snoozed.status, HorizonStatusDto::Approaching);
    let hits = block_on(search_vault("sony".into())).expect("search");
    assert_eq!(hits[0].title, "Cuffie Sony WH-1000XM6");
    let vault = block_on(vault_overview()).expect("vault");
    assert_eq!(vault.travel_pack.len(), 2);
    assert!(!vault.emergency_pack.is_empty());
    let pulse = block_on(pulse_overview()).expect("pulse");
    assert_eq!(pulse.months.len(), 12);
    assert_eq!(pulse.month_totals.len(), 12);
    assert!(pulse.months.iter().any(|m| m.is_heavy));
    assert!(!pulse.promo_watchlist.is_empty());

    // Receipt enhancement through the bridge
    let receipt = faro_core::imaging::receipt_enhancer::synthetic_faded_receipt(300, 400);
    let enhanced = block_on(enhance_receipt(receipt, 1_000)).expect("enhance");
    assert!(enhanced.contrast_after > enhanced.contrast_before);
    assert_eq!(enhanced.mime_type, "image/png");

    // Preferences + notifications
    let prefs = block_on(set_preference("theme".into(), "\"light\"".into())).expect("pref");
    assert_eq!(prefs.theme, "light");
    assert!(
        block_on(get_preferences())
            .expect("prefs")
            .quiet_hours_enabled
    );
    let plan = block_on(notification_plan("2026-12-12T10:00:00".into(), 9 * 60)).expect("plan");
    assert!(!plan.is_empty());
    assert!(plan.windows(2).all(|w| w[0].fire_at <= w[1].fire_at));

    // Encrypted backup → wipe → restore
    let sealed = block_on(export_backup(Some("passphrase del vault".into()))).expect("export");
    assert!(
        block_on(inspect_backup(sealed.clone()))
            .expect("inspect")
            .encrypted
    );
    let cleared = block_on(clear_all_data()).expect("clear");
    assert_eq!(cleared.items, 0);
    assert!(block_on(import_backup(sealed.clone(), Some("sbagliata!!".into()))).is_err());
    let restored =
        block_on(import_backup(sealed, Some("passphrase del vault".into()))).expect("import");
    assert_eq!(restored.items, 13);
    let reset = block_on(reset_demo_data()).expect("reset");
    assert_eq!(reset.items, 12);

    // Day change moves the horizon
    block_on(set_today("2027-06-01".into())).expect("today");
    assert_eq!(
        block_on(horizon_snapshot(30)).expect("later").today,
        "2027-06-01"
    );
}

#[test]
fn pdf_pages_are_rendered_from_disk() {
    let file = std::env::temp_dir().join(format!("faro-bridge-{}.pdf", std::process::id()));
    std::fs::write(
        &file,
        faro_core::imaging::pdf_preview::synthetic_invoice_pdf(),
    )
    .expect("write");
    let path = file.to_string_lossy().into_owned();
    let page = block_on(render_pdf_page(path.clone(), 1, 842)).expect("page");
    assert_eq!((page.width, page.height), (595, 842));
    assert_eq!((page.page, page.page_count), (1, 2));
    assert!(page.bytes.starts_with(b"\x89PNG"));
    assert!(block_on(render_pdf_page(path, 2, 842)).is_err());
    std::fs::remove_file(&file).expect("clean up");
    assert!(block_on(render_pdf_page("manca.pdf".into(), 0, 842)).is_err());
}
