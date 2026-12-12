//! # faro-wasm
//!
//! The very same `faro-core` engine that runs on iOS/Android, compiled to
//! WebAssembly for the landing page: live NLP parsing, Action Window
//! evaluation, Action Kit letters, 12-month projection and the Argon2id +
//! AES-256-GCM vault encryption, all executed locally in the visitor's browser.

use chrono::NaiveDate;
use faro_core::crypto::vault_backup::{EncryptedEnvelope, KdfParams, decrypt_bytes, encrypt_bytes};
use faro_core::domain::dates::parse_iso_date;
use faro_core::engine::action_kit::{self, ActionKitKind};
use faro_core::engine::action_window::{
    Horizon, HorizonSummary, RadarNode, evaluate, radar_layout, sort_by_urgency, summarize,
};
use faro_core::engine::cost_projection::{CostProjection, DEFAULT_PEAK_FACTOR, project_12_months};
use faro_core::engine::nlp_parser::{self, ParsedCapture};
use faro_core::engine::templates::{self, Blueprint};
use faro_core::storage::seed::{demo_dataset, demo_items_materialized};
use faro_core::{HolderProfile, Item, Space};
use serde::Serialize;
use wasm_bindgen::prelude::*;

fn js_error(message: impl std::fmt::Display) -> JsError {
    JsError::new(&message.to_string())
}

fn to_js<T: Serialize>(value: &T) -> Result<JsValue, JsError> {
    value
        .serialize(&serde_wasm_bindgen::Serializer::json_compatible())
        .map_err(js_error)
}

fn day(iso: &str) -> Result<NaiveDate, JsError> {
    parse_iso_date(iso).map_err(js_error)
}

/// Item + evaluated horizon, as rendered by the playground timeline.
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CaptureResult {
    pub parsed: ParsedCapture,
    pub item: Option<Item>,
    pub horizon: Option<Horizon>,
    pub action_kits: Vec<ActionKitKind>,
}

/// The demo vault shown in the interactive phone of the hero section.
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DemoVault {
    pub today: NaiveDate,
    pub spaces: Vec<Space>,
    pub items: Vec<Item>,
    pub horizons: Vec<Horizon>,
    pub summary: HorizonSummary,
    pub radar: Vec<RadarNode>,
    pub projection: CostProjection,
    pub saved_this_year_cents: i64,
}

/// Pure (non-JS) core of [`capture`], unit-testable natively.
pub fn capture_inner(text: &str, today: NaiveDate) -> CaptureResult {
    let parsed = nlp_parser::parse_smart_input(text, today);
    let item = parsed
        .to_draft(1)
        .filter(|draft| draft.validate().is_ok())
        .map(|draft| Item::from_draft(0, draft, "playground"));
    let horizon = item.as_ref().map(|i| evaluate(i, today));
    let action_kits = item
        .as_ref()
        .map(|i| action_kit::available_kinds(i, today))
        .unwrap_or_default();
    CaptureResult {
        parsed,
        item,
        horizon,
        action_kits,
    }
}

/// Pure (non-JS) core of [`demo_vault`].
pub fn demo_vault_inner(today: NaiveDate) -> DemoVault {
    let (spaces, items) = demo_items_materialized(today);
    let mut horizons: Vec<Horizon> = items.iter().map(|i| evaluate(i, today)).collect();
    sort_by_urgency(&mut horizons);
    let summary = summarize(&horizons);
    let radar = radar_layout(&horizons, 90);
    let projection = project_12_months(&items, today, DEFAULT_PEAK_FACTOR);
    let saved_this_year_cents = demo_dataset(today)
        .savings
        .iter()
        .map(|s| s.saved_amount_cents)
        .sum();
    DemoVault {
        today,
        spaces,
        items,
        horizons,
        summary,
        radar,
        projection,
        saved_this_year_cents,
    }
}

/// Semantic version of the Rust engine compiled into this module.
#[wasm_bindgen(js_name = engineVersion)]
pub fn engine_version() -> String {
    faro_core::ENGINE_VERSION.to_owned()
}

/// `faro_core::engine::nlp_parser::parse_smart_input`, unchanged.
#[wasm_bindgen(js_name = parseSmartInput)]
pub fn parse_smart_input(text: &str, today_iso: &str) -> Result<JsValue, JsError> {
    to_js(&nlp_parser::parse_smart_input(text, day(today_iso)?))
}

/// Runs the parser `iterations` times inside WASM (no JS boundary per call) so
/// the page can time a batch with `performance.now()` and report µs per parse.
/// Returns the total number of spans produced (keeps the work observable).
#[wasm_bindgen(js_name = parseBatch)]
pub fn parse_batch(text: &str, today_iso: &str, iterations: u32) -> Result<u32, JsError> {
    let today = day(today_iso)?;
    let mut spans = 0u32;
    for _ in 0..iterations.clamp(1, 100_000) {
        spans = spans.wrapping_add(nlp_parser::parse_smart_input(text, today).spans.len() as u32);
    }
    Ok(spans)
}

/// Parse + materialize + evaluate: everything the playground renders.
#[wasm_bindgen(js_name = captureToHorizon)]
pub fn capture(text: &str, today_iso: &str) -> Result<JsValue, JsError> {
    to_js(&capture_inner(text, day(today_iso)?))
}

/// Action Window evaluation of an item (`Item` JSON shape).
#[wasm_bindgen(js_name = evaluateHorizon)]
pub fn evaluate_horizon(item: JsValue, today_iso: &str) -> Result<JsValue, JsError> {
    let item: Item = serde_wasm_bindgen::from_value(item).map_err(js_error)?;
    to_js(&evaluate(&item, day(today_iso)?))
}

/// Formal Italian letter for `item` (`cancellation`, `legal_warranty`,
/// `withdrawal`, `renewal_quote`). `holder` may be `null`.
#[wasm_bindgen(js_name = generateActionKit)]
pub fn generate_action_kit(
    item: JsValue,
    kind: &str,
    holder: JsValue,
    today_iso: &str,
) -> Result<JsValue, JsError> {
    let item: Item = serde_wasm_bindgen::from_value(item).map_err(js_error)?;
    let holder: HolderProfile = if holder.is_null() || holder.is_undefined() {
        HolderProfile::default()
    } else {
        serde_wasm_bindgen::from_value(holder).map_err(js_error)?
    };
    let kind = ActionKitKind::parse(kind).map_err(js_error)?;
    to_js(&action_kit::generate(kind, &item, &holder, day(today_iso)?))
}

/// 12-month rolling projection ("Mesi Pesanti") for a list of items.
#[wasm_bindgen(js_name = projectHeavyMonths)]
pub fn project_heavy_months(items: JsValue, today_iso: &str) -> Result<JsValue, JsError> {
    let items: Vec<Item> = serde_wasm_bindgen::from_value(items).map_err(js_error)?;
    to_js(&project_12_months(
        &items,
        day(today_iso)?,
        DEFAULT_PEAK_FACTOR,
    ))
}

/// The 12 Italian demo items evaluated for `today` (hero phone showcase).
#[wasm_bindgen(js_name = demoVault)]
pub fn demo_vault(today_iso: &str) -> Result<JsValue, JsError> {
    to_js(&demo_vault_inner(day(today_iso)?))
}

/// The 28 blueprints.
#[wasm_bindgen(js_name = listBlueprints)]
pub fn list_blueprints() -> Result<JsValue, JsError> {
    let all: Vec<&Blueprint> = templates::all().iter().collect();
    to_js(&all)
}

/// Encrypts `plaintext` exactly like an app backup: Argon2id (m = 19 MiB,
/// t = 2, p = 1) → AES-256-GCM, fresh salt and nonce from `crypto.getRandomValues`.
#[wasm_bindgen(js_name = encryptDemo)]
pub fn encrypt_demo(plaintext: &str, passphrase: &str) -> Result<JsValue, JsError> {
    to_js(&encrypt_bytes(plaintext.as_bytes(), passphrase).map_err(js_error)?)
}

/// Verifies the AEAD tag and decrypts an envelope produced by [`encrypt_demo`].
#[wasm_bindgen(js_name = decryptDemo)]
pub fn decrypt_demo(envelope: JsValue, passphrase: &str) -> Result<String, JsError> {
    let envelope: EncryptedEnvelope = serde_wasm_bindgen::from_value(envelope).map_err(js_error)?;
    let plain = decrypt_bytes(&envelope, passphrase).map_err(js_error)?;
    String::from_utf8(plain.to_vec()).map_err(js_error)
}

/// The Argon2id parameters used by the app (shown in the crypto visualizer).
#[wasm_bindgen(js_name = kdfParameters)]
pub fn kdf_parameters() -> Result<JsValue, JsError> {
    to_js(&KdfParams::RECOMMENDED)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn today() -> NaiveDate {
        NaiveDate::from_ymd_opt(2026, 12, 12).expect("date")
    }

    #[test]
    fn playground_presets_produce_timelines() {
        for preset in [
            "Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg",
            "Passaporto scade 18 agosto 2027",
            "Cuffie Sony 299€ comprate oggi garanzia 24 mesi reso 14gg",
            "Prova gratuita Adobe 7 giorni poi 24€",
        ] {
            let result = capture_inner(preset, today());
            assert!(result.item.is_some(), "{preset}");
            let horizon = result.horizon.expect("horizon");
            assert!((0.0..=1.0).contains(&horizon.progress_ratio));
        }
        let cuffie = capture_inner(
            "Cuffie Sony 299€ comprate oggi garanzia 24 mesi reso 14gg",
            today(),
        );
        assert_eq!(
            cuffie.action_kits,
            vec![ActionKitKind::Withdrawal, ActionKitKind::LegalWarranty]
        );
    }

    #[test]
    fn demo_vault_is_complete() {
        let vault = demo_vault_inner(today());
        assert_eq!(vault.items.len(), 12);
        assert_eq!(vault.horizons.len(), 12);
        assert_eq!(vault.summary.headline, "1 Azione Urgente");
        assert_eq!(vault.projection.months.len(), 12);
        assert_eq!(vault.saved_this_year_cents, 70_187);
        let json = serde_json::to_value(&vault).expect("json");
        assert!(json["items"][0]["dueDate"].is_string());
        assert!(json["horizons"][0]["progressRatio"].is_number());
    }
}
