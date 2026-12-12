//! Magic Capture: natural language, blueprints and live previews (all sync, sub-millisecond).

use std::time::Instant;

use faro_core::engine::action_window::evaluate;
use faro_core::engine::nlp_parser;
use faro_core::engine::templates;
use faro_core::Item;

use crate::api::types::{BlueprintDto, ItemCard, ItemInput, ParsedCaptureDto};
use crate::convert::{
    card, category_dto, draft_to_input, input_to_draft, parse_date, parsed_to_dto, recurrence_dto,
};

/// Parses free text into structured chips; safe to call on every keystroke.
#[flutter_rust_bridge::frb(sync)]
pub fn parse_smart_input(text: String, today_iso: String) -> anyhow::Result<ParsedCaptureDto> {
    let today = parse_date(&today_iso)?;
    let started = Instant::now();
    let parsed = nlp_parser::parse_smart_input(&text, today);
    let micros = started.elapsed().as_secs_f64() * 1_000_000.0;
    Ok(parsed_to_dto(&parsed, micros))
}

/// Turns a capture into a ready-to-save item input (`None` without a due date).
#[flutter_rust_bridge::frb(sync)]
pub fn capture_to_input(
    text: String,
    space_id: i64,
    today_iso: String,
) -> anyhow::Result<Option<ItemInput>> {
    let today = parse_date(&today_iso)?;
    let parsed = nlp_parser::parse_smart_input(&text, today);
    Ok(parsed.to_draft(space_id).map(|d| draft_to_input(&d)))
}

/// The 28 real-world blueprints.
#[flutter_rust_bridge::frb(sync)]
pub fn list_blueprints() -> Vec<BlueprintDto> {
    templates::all()
        .iter()
        .map(|b| BlueprintDto {
            id: b.id.to_owned(),
            name: b.name.to_owned(),
            group: b.group.label_it().to_owned(),
            category: category_dto(b.category),
            icon: b.icon.to_owned(),
            rule: b.rule.to_owned(),
            notice_period_days: b.notice_period_days,
            warranty_months: b.warranty_months,
            return_window_days: b.return_window_days,
            recurrence: recurrence_dto(b.recurrence_type),
            is_promo_cliff: b.is_promo_cliff,
            requires_due_date: b.requires_due_date(),
            keywords: b.keywords.iter().map(|k| (*k).to_owned()).collect(),
        })
        .collect()
}

/// Pre-filled input for a blueprint.
#[flutter_rust_bridge::frb(sync)]
pub fn blueprint_input(
    blueprint_id: String,
    space_id: i64,
    today_iso: String,
) -> anyhow::Result<ItemInput> {
    let today = parse_date(&today_iso)?;
    let blueprint = templates::by_id(&blueprint_id)
        .ok_or_else(|| anyhow::anyhow!("template sconosciuto: {blueprint_id}"))?;
    Ok(draft_to_input(&templates::apply(
        blueprint, space_id, today,
    )))
}

/// Evaluates an unsaved input (Dual-Zone bar preview while capturing).
#[flutter_rust_bridge::frb(sync)]
pub fn preview_card(input: ItemInput, today_iso: String) -> anyhow::Result<ItemCard> {
    let today = parse_date(&today_iso)?;
    let draft = input_to_draft(&input)?;
    let item = Item::from_draft(0, draft, "");
    Ok(card(&item, &evaluate(&item, today), &[]))
}
