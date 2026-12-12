//! Radar, Vault, item lifecycle, Action Kit and attachments.

use std::time::Instant;

use chrono::Datelike;
use faro_core::engine::action_kit;
use faro_core::engine::action_window::{evaluate, return_window, warranty_end};
use faro_core::engine::insights::{asset_timeline_with_current, savings_in_year, suggested_saving};
use faro_core::engine::search::search;
use faro_core::imaging::pdf_preview::render_page;
use faro_core::imaging::receipt_enhancer::{enhance_receipt as enhance, EnhanceOptions};
use faro_core::storage::repository::ItemFilter;
use faro_core::{ItemStatus, NewAttachment, NewSaving, SavingsReason};

use crate::api::types::*;
use crate::convert::{
    self, attachment_dto, attachment_kind_core, card, draft_to_input, input_to_draft, kit_dto,
    kit_kind_core, kit_kind_dto, parse_date, suggestion_dto,
};
use crate::frb_generated::StreamSink;
use crate::state::{mutate, with_engine};
use faro_core::domain::dates::to_iso;

/// One-shot Living Horizon snapshot.
pub async fn horizon_snapshot(horizon_days: u32) -> anyhow::Result<HorizonSnapshot> {
    with_engine(|e| Ok(convert::horizon_snapshot(e, horizon_days)?))
}

/// Reactive Living Horizon: emits now and after every mutation until
/// [`crate::api::engine::unwatch`] is called with the same `subscription_id`.
pub fn watch_horizon(
    subscription_id: u32,
    horizon_days: u32,
    sink: StreamSink<HorizonSnapshot>,
) -> anyhow::Result<()> {
    with_engine(|e| {
        let snapshot = convert::horizon_snapshot(e, horizon_days)?;
        sink.add(snapshot)
            .map_err(|_| anyhow::anyhow!("stream chiuso"))?;
        e.horizon_sinks.push((subscription_id, horizon_days, sink));
        Ok(())
    })
}

pub async fn list_spaces() -> anyhow::Result<Vec<SpaceDto>> {
    with_engine(|e| Ok(convert::horizon_snapshot(e, 365)?.spaces))
}

pub async fn get_item_detail(item_id: i64) -> anyhow::Result<ItemDetail> {
    with_engine(|e| {
        let item = e.repo.get_item(item_id)?;
        let spaces = e.repo.list_spaces()?;
        let horizon = evaluate(&item, e.today);
        let history = e.repo.list_history(item_id)?;
        let timeline = asset_timeline_with_current(&history, &item);
        let timeline_len = timeline.len();
        Ok(ItemDetail {
            card: card(&item, &horizon, &spaces),
            input: draft_to_input(&item.to_draft()),
            attachments: e
                .repo
                .list_attachments(item_id)?
                .iter()
                .map(attachment_dto)
                .collect(),
            timeline: timeline
                .into_iter()
                .enumerate()
                .map(|(index, t)| TimelineEntryDto {
                    label: t.label,
                    cycle_start_date: to_iso(t.cycle_start_date),
                    cycle_end_date: to_iso(t.cycle_end_date),
                    amount_paid_cents: t.amount_paid_cents,
                    delta_cents: t.delta_cents,
                    delta_percent: t.delta_percent,
                    is_current: t.record_id == 0 && index + 1 == timeline_len,
                })
                .collect(),
            action_kits: action_kit::available_kinds(&item, e.today)
                .into_iter()
                .map(kit_kind_dto)
                .collect(),
            saving_suggestion: suggested_saving(&item, e.today)
                .as_ref()
                .map(suggestion_dto),
            warranty_end: warranty_end(&item).map(to_iso),
            return_deadline: return_window(&item, e.today).map(|r| to_iso(r.deadline)),
            cycle_start: to_iso(horizon.cycle_start),
            notes: item.notes.clone(),
        })
    })
}

pub async fn create_item(input: ItemInput) -> anyhow::Result<ItemCard> {
    let draft = input_to_draft(&input)?;
    mutate(|e| {
        let item = e.repo.create_item(&draft)?;
        let spaces = e.repo.list_spaces()?;
        Ok(card(&item, &evaluate(&item, e.today), &spaces))
    })
}

pub async fn update_item(item_id: i64, input: ItemInput) -> anyhow::Result<ItemCard> {
    let draft = input_to_draft(&input)?;
    mutate(|e| {
        let item = e.repo.update_item(item_id, &draft)?;
        let spaces = e.repo.list_spaces()?;
        Ok(card(&item, &evaluate(&item, e.today), &spaces))
    })
}

pub async fn delete_item(item_id: i64) -> anyhow::Result<()> {
    mutate(|e| Ok(e.repo.delete_item(item_id)?))
}

/// Magnetic snooze (+1/+3/+7 days), clamped to the focus deadline.
pub async fn snooze_item(item_id: i64, days: u32) -> anyhow::Result<ItemCard> {
    mutate(|e| {
        let item = e.repo.snooze_item(item_id, days, e.today)?;
        let spaces = e.repo.list_spaces()?;
        Ok(card(&item, &evaluate(&item, e.today), &spaces))
    })
}

pub async fn clear_snooze(item_id: i64) -> anyhow::Result<ItemCard> {
    mutate(|e| {
        let item = e.repo.clear_snooze(item_id)?;
        let spaces = e.repo.list_spaces()?;
        Ok(card(&item, &evaluate(&item, e.today), &spaces))
    })
}

/// "Rinnova & Archivia": archives the current cycle in the asset timeline.
pub async fn renew_item(
    item_id: i64,
    new_amount_cents: Option<i64>,
    new_due_date: Option<String>,
) -> anyhow::Result<RenewalResultDto> {
    let due = new_due_date.as_deref().map(parse_date).transpose()?;
    mutate(|e| {
        let today = e.today;
        let outcome = e
            .repo
            .renew_item(item_id, today, new_amount_cents, due, None)?;
        let spaces = e.repo.list_spaces()?;
        Ok(RenewalResultDto {
            card: card(&outcome.item, &evaluate(&outcome.item, today), &spaces),
            archived_label: format!(
                "{} → {}",
                faro_core::domain::dates::format_short_it(outcome.archived.cycle_start_date),
                faro_core::domain::dates::format_short_it(outcome.archived.cycle_end_date)
            ),
            archived_amount_cents: outcome.archived.amount_paid_cents,
            delta_cents: outcome.delta_cents,
        })
    })
}

/// "Disdici / Completa & Registra Risparmio".
pub async fn resolve_item(
    item_id: i64,
    saved_amount_cents: Option<i64>,
) -> anyhow::Result<ResolveResultDto> {
    mutate(|e| {
        let today = e.today;
        let item = e.repo.get_item(item_id)?;
        let saving = saved_amount_cents.filter(|c| *c > 0).map(|amount| {
            let suggestion = suggested_saving(&item, today);
            NewSaving {
                item_id: Some(item_id),
                title: item.title.clone(),
                reason: suggestion
                    .map(|s| s.reason)
                    .unwrap_or(SavingsReason::SubscriptionCut),
                saved_amount_cents: amount,
                currency: item.currency.clone(),
            }
        });
        let outcome = e.repo.resolve_item(item_id, saving, today)?;
        let spaces = e.repo.list_spaces()?;
        let savings = e.repo.list_savings()?;
        Ok(ResolveResultDto {
            card: card(&outcome.item, &evaluate(&outcome.item, today), &spaces),
            saved_amount_cents: outcome.saving.map(|s| s.saved_amount_cents),
            saved_this_year_cents: savings_in_year(&savings, today.year()),
        })
    })
}

pub async fn reactivate_item(item_id: i64) -> anyhow::Result<ItemCard> {
    mutate(|e| {
        let item = e.repo.set_status(item_id, ItemStatus::Active)?;
        let spaces = e.repo.list_spaces()?;
        Ok(card(&item, &evaluate(&item, e.today), &spaces))
    })
}

/// Instant accent-insensitive full-text search, executed in Rust.
pub async fn search_vault(query: String) -> anyhow::Result<Vec<ItemCard>> {
    with_engine(|e| {
        let items = e.repo.list_items(ItemFilter::default())?;
        let hits = search(&items, &query);
        let ordered: Vec<_> = hits
            .iter()
            .filter_map(|h| items.iter().find(|i| i.id == h.item_id).cloned())
            .collect();
        Ok(convert::cards_for(e, &ordered)?)
    })
}

pub async fn vault_overview() -> anyhow::Result<VaultOverview> {
    with_engine(|e| Ok(convert::vault_overview(e)?))
}

/// Generates a ready-to-send formal letter with the holder profile from preferences.
pub async fn generate_action_kit(
    item_id: i64,
    kind: ActionKitKindDto,
) -> anyhow::Result<ActionKitDocDto> {
    with_engine(|e| {
        let item = e.repo.get_item(item_id)?;
        let holder = e.repo.preferences()?.holder;
        let doc = action_kit::generate(kit_kind_core(kind), &item, &holder, e.today);
        Ok(kit_dto(&doc))
    })
}

/// Thermal receipt enhancement (runs off the UI thread).
pub async fn enhance_receipt(
    image_bytes: Vec<u8>,
    max_dimension: u32,
) -> anyhow::Result<EnhancedReceiptDto> {
    let started = Instant::now();
    let options = EnhanceOptions {
        max_dimension: max_dimension.clamp(256, 4_000),
        ..EnhanceOptions::default()
    };
    let result = enhance(&image_bytes, options)?;
    Ok(EnhancedReceiptDto {
        width: result.width,
        height: result.height,
        mime_type: result.mime_type,
        contrast_before: result.contrast_before,
        contrast_after: result.contrast_after,
        elapsed_millis: started.elapsed().as_secs_f64() * 1_000.0,
        bytes: result.bytes,
    })
}

/// Renders page `page` (from 0) of the PDF stored at `path`, longest side
/// `max_dimension` pixels. Reading and rasterizing happen off the UI thread.
pub async fn render_pdf_page(
    path: String,
    page: u32,
    max_dimension: u32,
) -> anyhow::Result<PdfPageDto> {
    let rendered = render_page(std::fs::read(&path)?, page, max_dimension)?;
    Ok(PdfPageDto {
        bytes: rendered.png,
        width: rendered.width,
        height: rendered.height,
        page: rendered.page,
        page_count: rendered.page_count,
    })
}

pub async fn add_attachment(
    item_id: i64,
    kind: AttachmentKindDto,
    local_path: String,
    enhanced_path: Option<String>,
    label: Option<String>,
    file_size_bytes: i64,
) -> anyhow::Result<AttachmentDto> {
    mutate(|e| {
        let attachment = e.repo.add_attachment(&NewAttachment {
            item_id,
            attachment_type: attachment_kind_core(kind),
            local_path,
            enhanced_path,
            label,
            file_size_bytes,
        })?;
        Ok(attachment_dto(&attachment))
    })
}

pub async fn delete_attachment(attachment_id: i64) -> anyhow::Result<()> {
    mutate(|e| Ok(e.repo.delete_attachment(attachment_id)?))
}
