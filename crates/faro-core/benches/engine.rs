//! Real micro-benchmarks of the FARO engine (criterion). Results land in
//! `target/criterion/<group>/<bench>/new/estimates.json` and are read by
//! `scripts/run-all-verifications.mjs` for the verified test report.

use std::hint::black_box;
use std::time::Duration;

use chrono::NaiveDate;
use criterion::{Criterion, criterion_group, criterion_main};
use faro_core::Item;
use faro_core::crypto::vault_backup::{KdfParams, derive_key, open_with_key, seal_with_key};
use faro_core::domain::dates::add_days;
use faro_core::engine::action_window::{evaluate, sort_by_urgency, summarize};
use faro_core::engine::cost_projection::{DEFAULT_PEAK_FACTOR, project_12_months};
use faro_core::engine::nlp_parser::parse_smart_input;
use faro_core::engine::search::search;
use faro_core::imaging::pdf_preview::{render_page, synthetic_invoice_pdf};
use faro_core::imaging::receipt_enhancer::{
    EnhanceOptions, enhance_receipt, synthetic_faded_receipt,
};
use faro_core::storage::seed::demo_items_materialized;

fn today() -> NaiveDate {
    NaiveDate::from_ymd_opt(2026, 12, 12).expect("date")
}

fn vault(size: usize) -> Vec<Item> {
    let (_, demo) = demo_items_materialized(today());
    (0..size)
        .map(|i| {
            let mut item = demo[i % demo.len()].clone();
            item.id = i as i64 + 1;
            item.due_date = add_days(item.due_date, (i / demo.len()) as i64 * 3);
            item
        })
        .collect()
}

fn nlp(c: &mut Criterion) {
    let mut group = c.benchmark_group("nlp_parser");
    let presets = [
        (
            "fibra_promo_cliff",
            "Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg",
        ),
        ("passaporto", "Passaporto scade 18 agosto 2027"),
        (
            "cuffie_garanzia_reso",
            "Cuffie Sony 299€ comprate oggi garanzia 24 mesi reso 14gg",
        ),
        ("prova_gratuita", "Prova gratuita Adobe 7 giorni poi 24€"),
    ];
    for (name, text) in presets {
        group.bench_function(name, |b| {
            b.iter(|| parse_smart_input(black_box(text), black_box(today())))
        });
    }
    group.finish();
}

fn horizon(c: &mut Criterion) {
    let mut group = c.benchmark_group("action_window");
    let items = vault(1_000);
    group.bench_function("evaluate_one", |b| {
        b.iter(|| evaluate(black_box(&items[2]), black_box(today())))
    });
    group.bench_function("evaluate_sort_summarize_1000", |b| {
        b.iter(|| {
            let mut horizons: Vec<_> = items.iter().map(|i| evaluate(i, today())).collect();
            sort_by_urgency(&mut horizons);
            summarize(black_box(&horizons))
        })
    });
    group.finish();
}

fn projection(c: &mut Criterion) {
    let mut group = c.benchmark_group("cost_projection");
    let demo = vault(12);
    let large = vault(500);
    group.bench_function("twelve_months_demo_vault", |b| {
        b.iter(|| project_12_months(black_box(&demo), today(), DEFAULT_PEAK_FACTOR))
    });
    group.bench_function("twelve_months_500_items", |b| {
        b.iter(|| project_12_months(black_box(&large), today(), DEFAULT_PEAK_FACTOR))
    });
    group.finish();
}

fn crypto(c: &mut Criterion) {
    let mut group = c.benchmark_group("crypto");
    let key = [7u8; 32];
    let nonce = [9u8; 12];
    let payload = vec![42u8; 4_096];
    let sealed = seal_with_key(&key, &nonce, &payload, b"faro-aad").expect("seal");
    group.bench_function("aes256gcm_seal_4kib", |b| {
        b.iter(|| seal_with_key(black_box(&key), &nonce, black_box(&payload), b"faro-aad"))
    });
    group.bench_function("aes256gcm_open_4kib", |b| {
        b.iter(|| open_with_key(black_box(&key), &nonce, black_box(&sealed), b"faro-aad"))
    });
    group.sample_size(10);
    group.measurement_time(Duration::from_secs(3));
    group.bench_function("argon2id_derive_owasp", |b| {
        b.iter(|| {
            derive_key(
                black_box("correct horse battery staple"),
                &[1u8; 16],
                KdfParams::RECOMMENDED,
            )
        })
    });
    group.finish();
}

fn vault_search(c: &mut Criterion) {
    let mut group = c.benchmark_group("search");
    let items = vault(500);
    group.bench_function("full_text_500_items", |b| {
        b.iter(|| search(black_box(&items), black_box("rca prima")))
    });
    group.finish();
}

fn imaging(c: &mut Criterion) {
    let mut group = c.benchmark_group("imaging");
    group.sample_size(10);
    group.measurement_time(Duration::from_secs(3));
    let receipt = synthetic_faded_receipt(720, 1_280);
    let invoice = synthetic_invoice_pdf();
    group.bench_function("render_pdf_page_a4_1600", |b| {
        b.iter(|| render_page(black_box(invoice.clone()), 0, 1_600).expect("render"))
    });
    group.bench_function("enhance_receipt_720x1280", |b| {
        b.iter(|| enhance_receipt(black_box(&receipt), EnhanceOptions::default()))
    });
    group.finish();
}

criterion_group! {
    name = benches;
    config = Criterion::default()
        .warm_up_time(Duration::from_millis(500))
        .measurement_time(Duration::from_secs(2))
        .sample_size(40)
        .without_plots();
    targets = nlp, horizon, projection, crypto, vault_search, imaging
}
criterion_main!(benches);
