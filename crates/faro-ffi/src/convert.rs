//! Conversions between faro-core types and FFI DTOs, plus snapshot builders.

use chrono::{Datelike, NaiveDate};
use faro_core::domain::dates::{format_short_it, parse_iso_date, to_iso};
use faro_core::domain::money::format_money_it;
use faro_core::engine::action_kit::{ActionKitDocument, ActionKitKind};
use faro_core::engine::action_window::{
    bucket, evaluate, pack_radar_nodes, radar_layout, sort_by_urgency, summarize, within_horizon,
    FocusKind, Horizon, HorizonBucket,
};
use faro_core::engine::cost_projection::{project_12_months, DEFAULT_PEAK_FACTOR};
use faro_core::engine::insights::{savings_in_year, SavingSuggestion};
use faro_core::engine::nlp_parser::{ParsedCapture, SpanKind};
use faro_core::storage::repository::ItemFilter;
use faro_core::{
    AttachmentType, Category, FaroResult, HorizonStatus, Item, ItemDraft, ItemStatus, PackFlag,
    RecurrenceType, SavingsEntry, SavingsReason, Space,
};

use crate::api::types::*;
use crate::state::Engine;

// -- enums -------------------------------------------------------------------

pub fn category_dto(c: Category) -> CategoryDto {
    match c {
        Category::IdentityDocument => CategoryDto::IdentityDocument,
        Category::WarrantyReturn => CategoryDto::WarrantyReturn,
        Category::SubscriptionTrial => CategoryDto::SubscriptionTrial,
        Category::ContractPromo => CategoryDto::ContractPromo,
        Category::VehicleAsset => CategoryDto::VehicleAsset,
        Category::HomeMaintenance => CategoryDto::HomeMaintenance,
        Category::HealthRecurring => CategoryDto::HealthRecurring,
        Category::Custom => CategoryDto::Custom,
    }
}

pub fn category_core(c: CategoryDto) -> Category {
    match c {
        CategoryDto::IdentityDocument => Category::IdentityDocument,
        CategoryDto::WarrantyReturn => Category::WarrantyReturn,
        CategoryDto::SubscriptionTrial => Category::SubscriptionTrial,
        CategoryDto::ContractPromo => Category::ContractPromo,
        CategoryDto::VehicleAsset => Category::VehicleAsset,
        CategoryDto::HomeMaintenance => Category::HomeMaintenance,
        CategoryDto::HealthRecurring => Category::HealthRecurring,
        CategoryDto::Custom => Category::Custom,
    }
}

pub fn recurrence_dto(r: RecurrenceType) -> RecurrenceDto {
    match r {
        RecurrenceType::None => RecurrenceDto::None,
        RecurrenceType::Monthly => RecurrenceDto::Monthly,
        RecurrenceType::Quarterly => RecurrenceDto::Quarterly,
        RecurrenceType::Semiannual => RecurrenceDto::Semiannual,
        RecurrenceType::Annual => RecurrenceDto::Annual,
        RecurrenceType::Biennial => RecurrenceDto::Biennial,
        RecurrenceType::CustomDays => RecurrenceDto::CustomDays,
    }
}

pub fn recurrence_core(r: RecurrenceDto) -> RecurrenceType {
    match r {
        RecurrenceDto::None => RecurrenceType::None,
        RecurrenceDto::Monthly => RecurrenceType::Monthly,
        RecurrenceDto::Quarterly => RecurrenceType::Quarterly,
        RecurrenceDto::Semiannual => RecurrenceType::Semiannual,
        RecurrenceDto::Annual => RecurrenceType::Annual,
        RecurrenceDto::Biennial => RecurrenceType::Biennial,
        RecurrenceDto::CustomDays => RecurrenceType::CustomDays,
    }
}

pub fn status_dto(s: HorizonStatus) -> HorizonStatusDto {
    match s {
        HorizonStatus::Expired => HorizonStatusDto::Expired,
        HorizonStatus::Urgent => HorizonStatusDto::Urgent,
        HorizonStatus::ActionWindow => HorizonStatusDto::ActionWindow,
        HorizonStatus::Approaching => HorizonStatusDto::Approaching,
        HorizonStatus::Calm => HorizonStatusDto::Calm,
        HorizonStatus::Resolved => HorizonStatusDto::Resolved,
    }
}

fn item_status_dto(s: ItemStatus) -> ItemStatusDto {
    match s {
        ItemStatus::Active => ItemStatusDto::Active,
        ItemStatus::Resolved => ItemStatusDto::Resolved,
        ItemStatus::Archived => ItemStatusDto::Archived,
    }
}

fn bucket_dto(b: HorizonBucket) -> BucketDto {
    match b {
        HorizonBucket::ActNow => BucketDto::ActNow,
        HorizonBucket::ThisWeek => BucketDto::ThisWeek,
        HorizonBucket::ThisMonth => BucketDto::ThisMonth,
        HorizonBucket::NextThreeMonths => BucketDto::NextThreeMonths,
        HorizonBucket::Later => BucketDto::Later,
        HorizonBucket::Done => BucketDto::Done,
    }
}

fn span_kind_dto(k: SpanKind) -> SpanKindDto {
    match k {
        SpanKind::Amount => SpanKindDto::Amount,
        SpanKind::PromoAmount => SpanKindDto::PromoAmount,
        SpanKind::DueDate => SpanKindDto::DueDate,
        SpanKind::PurchaseDate => SpanKindDto::PurchaseDate,
        SpanKind::Notice => SpanKindDto::Notice,
        SpanKind::Warranty => SpanKindDto::Warranty,
        SpanKind::ReturnWindow => SpanKindDto::ReturnWindow,
        SpanKind::Trial => SpanKindDto::Trial,
        SpanKind::Recurrence => SpanKindDto::Recurrence,
        SpanKind::Category => SpanKindDto::Category,
        SpanKind::Provider => SpanKindDto::Provider,
        SpanKind::Pack => SpanKindDto::Pack,
    }
}

pub fn kit_kind_dto(k: ActionKitKind) -> ActionKitKindDto {
    match k {
        ActionKitKind::Cancellation => ActionKitKindDto::Cancellation,
        ActionKitKind::LegalWarranty => ActionKitKindDto::LegalWarranty,
        ActionKitKind::Withdrawal => ActionKitKindDto::Withdrawal,
        ActionKitKind::RenewalQuote => ActionKitKindDto::RenewalQuote,
    }
}

pub fn kit_kind_core(k: ActionKitKindDto) -> ActionKitKind {
    match k {
        ActionKitKindDto::Cancellation => ActionKitKind::Cancellation,
        ActionKitKindDto::LegalWarranty => ActionKitKind::LegalWarranty,
        ActionKitKindDto::Withdrawal => ActionKitKind::Withdrawal,
        ActionKitKindDto::RenewalQuote => ActionKitKind::RenewalQuote,
    }
}

pub fn attachment_kind_core(k: AttachmentKindDto) -> AttachmentType {
    match k {
        AttachmentKindDto::ReceiptScan => AttachmentType::ReceiptScan,
        AttachmentKindDto::DocumentPdf => AttachmentType::DocumentPdf,
        AttachmentKindDto::Photo => AttachmentType::Photo,
    }
}

fn attachment_kind_dto(k: AttachmentType) -> AttachmentKindDto {
    match k {
        AttachmentType::ReceiptScan => AttachmentKindDto::ReceiptScan,
        AttachmentType::DocumentPdf => AttachmentKindDto::DocumentPdf,
        AttachmentType::Photo => AttachmentKindDto::Photo,
    }
}

pub fn reason_dto(r: SavingsReason) -> SavingsReasonDto {
    match r {
        SavingsReason::TrialCancelled => SavingsReasonDto::TrialCancelled,
        SavingsReason::PromoRenegotiated => SavingsReasonDto::PromoRenegotiated,
        SavingsReason::ReturnCompleted => SavingsReasonDto::ReturnCompleted,
        SavingsReason::WarrantyClaimed => SavingsReasonDto::WarrantyClaimed,
        SavingsReason::SubscriptionCut => SavingsReasonDto::SubscriptionCut,
    }
}

// -- items -------------------------------------------------------------------

pub fn parse_date(value: &str) -> anyhow::Result<NaiveDate> {
    Ok(parse_iso_date(value)?)
}

fn opt_date(value: &Option<String>) -> anyhow::Result<Option<NaiveDate>> {
    value
        .as_deref()
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .map(parse_date)
        .transpose()
}

fn clean(value: &Option<String>) -> Option<String> {
    value
        .as_deref()
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .map(str::to_owned)
}

pub fn input_to_draft(input: &ItemInput) -> anyhow::Result<ItemDraft> {
    let mut pack_flags = Vec::new();
    if input.travel_pack {
        pack_flags.push(PackFlag::Travel);
    }
    if input.emergency_pack {
        pack_flags.push(PackFlag::Emergency);
    }
    let draft = ItemDraft {
        space_id: input.space_id,
        title: input.title.trim().to_owned(),
        provider: clean(&input.provider),
        category: category_core(input.category),
        purchase_date: opt_date(&input.purchase_date)?,
        due_date: parse_date(&input.due_date)?,
        notice_period_days: input.notice_period_days,
        return_window_days: input.return_window_days,
        warranty_months: input.warranty_months,
        recurrence_type: recurrence_core(input.recurrence),
        recurrence_interval_days: input.recurrence_interval_days,
        amount_cents: input.amount_cents,
        currency: if input.currency.trim().is_empty() {
            "EUR".to_owned()
        } else {
            input.currency.trim().to_uppercase()
        },
        is_promo_cliff: input.is_promo_cliff,
        post_promo_amount_cents: input.post_promo_amount_cents,
        serial_number: clean(&input.serial_number),
        customer_code: clean(&input.customer_code),
        policy_or_doc_number: clean(&input.policy_or_doc_number),
        provider_phone: clean(&input.provider_phone),
        provider_email: clean(&input.provider_email),
        action_url: clean(&input.action_url),
        notes: clean(&input.notes),
        tags: input
            .tags
            .iter()
            .map(|t| t.trim().to_owned())
            .filter(|t| !t.is_empty())
            .collect(),
        pack_flags,
    };
    draft.validate()?;
    Ok(draft)
}

pub fn draft_to_input(d: &ItemDraft) -> ItemInput {
    ItemInput {
        space_id: d.space_id,
        title: d.title.clone(),
        provider: d.provider.clone(),
        category: category_dto(d.category),
        purchase_date: d.purchase_date.map(to_iso),
        due_date: to_iso(d.due_date),
        notice_period_days: d.notice_period_days,
        return_window_days: d.return_window_days,
        warranty_months: d.warranty_months,
        recurrence: recurrence_dto(d.recurrence_type),
        recurrence_interval_days: d.recurrence_interval_days,
        amount_cents: d.amount_cents,
        currency: d.currency.clone(),
        is_promo_cliff: d.is_promo_cliff,
        post_promo_amount_cents: d.post_promo_amount_cents,
        serial_number: d.serial_number.clone(),
        customer_code: d.customer_code.clone(),
        policy_or_doc_number: d.policy_or_doc_number.clone(),
        provider_phone: d.provider_phone.clone(),
        provider_email: d.provider_email.clone(),
        action_url: d.action_url.clone(),
        notes: d.notes.clone(),
        tags: d.tags.clone(),
        travel_pack: d.pack_flags.contains(&PackFlag::Travel),
        emergency_pack: d.pack_flags.contains(&PackFlag::Emergency),
    }
}

pub fn card(item: &Item, h: &Horizon, spaces: &[Space]) -> ItemCard {
    let space = spaces.iter().find(|s| s.id == item.space_id);
    ItemCard {
        id: item.id,
        space_id: item.space_id,
        space_name: space.map(|s| s.name.clone()).unwrap_or_default(),
        space_accent_hex: space
            .map(|s| s.accent_hex.clone())
            .unwrap_or_else(|| "#94A0B2".to_owned()),
        title: item.title.clone(),
        provider: item.provider.clone(),
        category: category_dto(item.category),
        category_label: item.category.label_it().to_owned(),
        category_accent_hex: item.category.accent_hex().to_owned(),
        category_icon: item.category.icon().to_owned(),
        item_status: item_status_dto(item.status),
        status: status_dto(h.status),
        status_label: h.status.label_it().to_owned(),
        headline: h.headline.clone(),
        bucket: bucket_dto(bucket(h)),
        focus: match h.focus {
            FocusKind::Due => FocusKindDto::Due,
            FocusKind::ReturnWindow => FocusKindDto::ReturnWindow,
        },
        focus_date: to_iso(h.focus_date),
        focus_label: format_short_it(h.focus_date),
        due_date: to_iso(item.due_date),
        due_label: format_short_it(item.due_date),
        days_until_focus: h.days_until_focus,
        action_window_start: to_iso(h.action_window_start),
        progress_ratio: h.progress_ratio,
        action_zone_start_ratio: h.action_zone_start_ratio,
        amount_cents: item.amount_cents,
        amount_label: item
            .amount_cents
            .map(|c| format_money_it(c, &item.currency)),
        is_promo_cliff: item.is_promo_cliff,
        post_promo_amount_cents: item.post_promo_amount_cents,
        annual_promo_risk_cents: h.annual_promo_jump_risk_cents,
        monthly_equivalent_cents: h.monthly_equivalent_cents,
        recurrence: recurrence_dto(item.recurrence_type),
        recurrence_label: item.recurrence_type.label_it().to_owned(),
        is_snoozed: h.is_snoozed,
        snoozed_until: item.snoozed_until.map(to_iso),
        return_days_left: h
            .return_window
            .as_ref()
            .filter(|r| r.is_open)
            .map(|r| r.days_left),
        travel_pack: item.pack_flags.contains(&PackFlag::Travel),
        emergency_pack: item.pack_flags.contains(&PackFlag::Emergency),
    }
}

pub fn parsed_to_dto(p: &ParsedCapture, parse_micros: f64) -> ParsedCaptureDto {
    ParsedCaptureDto {
        title: p.title.clone(),
        provider: p.provider.clone(),
        category: p.category.map(category_dto),
        category_label: p.category.map(|c| c.label_it().to_owned()),
        amount_cents: p.amount_cents,
        currency: p.currency.clone(),
        post_promo_amount_cents: p.post_promo_amount_cents,
        is_promo_cliff: p.is_promo_cliff,
        due_date: p.due_date.map(to_iso),
        purchase_date: p.purchase_date.map(to_iso),
        notice_period_days: p.notice_period_days,
        warranty_months: p.warranty_months,
        return_window_days: p.return_window_days,
        is_trial: p.is_trial,
        trial_days: p.trial_days,
        recurrence: p.recurrence_type.map(recurrence_dto),
        travel_pack: p.pack_flags.contains(&PackFlag::Travel),
        emergency_pack: p.pack_flags.contains(&PackFlag::Emergency),
        spans: p
            .spans
            .iter()
            .map(|s| TokenSpanDto {
                start: u32::try_from(s.start).unwrap_or(u32::MAX),
                end: u32::try_from(s.end).unwrap_or(u32::MAX),
                kind: span_kind_dto(s.kind),
                label: s.label.clone(),
            })
            .collect(),
        inferences: p
            .inferences
            .iter()
            .map(|i| InferenceDto {
                field: i.field.clone(),
                label: i.label.clone(),
            })
            .collect(),
        confidence: p.confidence,
        parse_micros,
    }
}

pub fn saving_dto(s: &SavingsEntry) -> SavingDto {
    SavingDto {
        id: s.id,
        item_id: s.item_id,
        title: s.title.clone(),
        reason: reason_dto(s.reason),
        reason_label: s.reason.label_it().to_owned(),
        amount_cents: s.saved_amount_cents,
        recorded_at: to_iso(s.recorded_at),
    }
}

pub fn suggestion_dto(s: &SavingSuggestion) -> SavingSuggestionDto {
    SavingSuggestionDto {
        reason: reason_dto(s.reason),
        reason_label: s.reason.label_it().to_owned(),
        amount_cents: s.amount_cents,
        explanation: s.explanation.clone(),
    }
}

pub fn kit_dto(doc: &ActionKitDocument) -> ActionKitDocDto {
    ActionKitDocDto {
        kind: kit_kind_dto(doc.kind),
        title: doc.title.clone(),
        subject: doc.subject.clone(),
        body: doc.body.clone(),
        legal_basis: doc.legal_basis.clone(),
        recipient_hint: doc.recipient_hint.clone(),
        channels: doc.channels.clone(),
        missing_fields: doc.missing_fields.clone(),
    }
}

pub fn attachment_dto(a: &faro_core::Attachment) -> AttachmentDto {
    AttachmentDto {
        id: a.id,
        item_id: a.item_id,
        kind: attachment_kind_dto(a.attachment_type),
        local_path: a.local_path.clone(),
        enhanced_path: a.enhanced_path.clone(),
        label: a.label.clone(),
        file_size_bytes: a.file_size_bytes,
        created_at: a.created_at.clone(),
    }
}

// -- snapshots -----------------------------------------------------------------

fn space_dtos(spaces: &[Space], items: &[Item]) -> Vec<SpaceDto> {
    spaces
        .iter()
        .map(|s| SpaceDto {
            id: s.id,
            name: s.name.clone(),
            icon: s.icon.clone(),
            accent_hex: s.accent_hex.clone(),
            item_count: items.iter().filter(|i| i.space_id == s.id).count() as u32,
        })
        .collect()
}

pub fn horizon_snapshot(engine: &Engine, horizon_days: u32) -> FaroResult<HorizonSnapshot> {
    let today = engine.today;
    let items = engine.repo.list_items(ItemFilter::default())?;
    let spaces = engine.repo.list_spaces()?;
    let savings = engine.repo.list_savings()?;
    let mut horizons: Vec<Horizon> = items.iter().map(|i| evaluate(i, today)).collect();
    sort_by_urgency(&mut horizons);
    let summary = summarize(&horizons);
    let by_id = |id: i64| items.iter().find(|i| i.id == id);
    let mut act_now = Vec::new();
    let mut upcoming = Vec::new();
    for h in &horizons {
        let Some(item) = by_id(h.item_id) else {
            continue;
        };
        if h.status.needs_action() {
            act_now.push(card(item, h, &spaces));
        } else if within_horizon(h, i64::from(horizon_days)) {
            upcoming.push(card(item, h, &spaces));
        }
    }
    let nodes = radar_layout(&horizons, i64::from(horizon_days));
    Ok(HorizonSnapshot {
        today: to_iso(today),
        horizon_days,
        headline: summary.headline,
        tone: status_dto(summary.tone),
        urgent_count: summary.urgent_count,
        action_window_count: summary.action_window_count,
        approaching_count: summary.approaching_count,
        calm_count: summary.calm_count,
        expired_count: summary.expired_count,
        monthly_equivalent_cents: summary.monthly_equivalent_cents,
        saved_this_year_cents: savings_in_year(&savings, today.year()),
        annual_promo_risk_cents: summary.annual_promo_risk_cents,
        act_now,
        upcoming,
        radar_item_ids: nodes.iter().map(|n| n.item_id).collect(),
        radar_nodes: pack_radar_nodes(&nodes),
        spaces: space_dtos(&spaces, &items),
    })
}

pub fn cards_for(engine: &Engine, items: &[Item]) -> FaroResult<Vec<ItemCard>> {
    let spaces = engine.repo.list_spaces()?;
    Ok(items
        .iter()
        .map(|i| card(i, &evaluate(i, engine.today), &spaces))
        .collect())
}

pub fn pulse_snapshot(engine: &Engine) -> FaroResult<PulseSnapshot> {
    let today = engine.today;
    let items = engine.repo.list_items(ItemFilter::default())?;
    let spaces = engine.repo.list_spaces()?;
    let savings = engine.repo.list_savings()?;
    let projection = project_12_months(&items, today, DEFAULT_PEAK_FACTOR);
    let horizons: Vec<Horizon> = items.iter().map(|i| evaluate(i, today)).collect();
    let summary = summarize(&horizons);
    let mut watchlist: Vec<(i64, ItemCard)> = items
        .iter()
        .zip(&horizons)
        .filter(|(i, _)| i.is_promo_cliff)
        .map(|(i, h)| (h.days_until_focus, card(i, h, &spaces)))
        .collect();
    watchlist.sort_by_key(|(days, c)| (*days, c.id));
    Ok(PulseSnapshot {
        monthly_cost_cents: summary.monthly_equivalent_cents,
        twelve_month_total_cents: projection.total_cents,
        saved_this_year_cents: savings_in_year(&savings, today.year()),
        saved_all_time_cents: savings.iter().map(|s| s.saved_amount_cents).sum(),
        peak_threshold_cents: projection.peak_threshold_cents,
        promo_exposure_cents: projection.promo_cliff_exposure_cents,
        month_totals: projection
            .months
            .iter()
            .map(|m| m.total_cents as f32 / 100.0)
            .collect(),
        months: projection
            .months
            .iter()
            .map(|m| PulseMonth {
                label: m.label.clone(),
                year: m.year,
                month: m.month,
                total_cents: m.total_cents,
                is_heavy: m.is_heavy,
                payments: m
                    .payments
                    .iter()
                    .map(|p| PulsePayment {
                        item_id: p.item_id,
                        title: p.title.clone(),
                        date: to_iso(p.date),
                        date_label: format_short_it(p.date),
                        amount_cents: p.amount_cents,
                        category: category_dto(p.category),
                        is_post_promo: p.is_post_promo,
                    })
                    .collect(),
            })
            .collect(),
        categories: projection
            .by_category
            .iter()
            .map(|c| CategorySlice {
                category: category_dto(c.category),
                label: c.category.label_it().to_owned(),
                accent_hex: c.category.accent_hex().to_owned(),
                total_cents: c.total_cents,
                ratio: c.ratio,
            })
            .collect(),
        promo_watchlist: watchlist.into_iter().map(|(_, c)| c).collect(),
        savings: savings.iter().map(saving_dto).collect(),
    })
}

pub fn vault_overview(engine: &Engine) -> FaroResult<VaultOverview> {
    let today = engine.today;
    let items = engine.repo.list_items(ItemFilter::default())?;
    let spaces = engine.repo.list_spaces()?;
    let mut evaluated: Vec<(Item, Horizon)> = items
        .into_iter()
        .map(|i| {
            let h = evaluate(&i, today);
            (i, h)
        })
        .collect();
    evaluated.sort_by(|a, b| {
        a.1.days_until_focus
            .cmp(&b.1.days_until_focus)
            .then(a.0.id.cmp(&b.0.id))
    });
    let travel = evaluated
        .iter()
        .filter(|(i, _)| i.pack_flags.contains(&PackFlag::Travel))
        .map(|(i, h)| card(i, h, &spaces))
        .collect();
    let emergency = evaluated
        .iter()
        .filter(|(i, _)| i.pack_flags.contains(&PackFlag::Emergency))
        .map(|(i, h)| card(i, h, &spaces))
        .collect();
    let stacks = Category::ALL
        .iter()
        .filter_map(|category| {
            let cards: Vec<ItemCard> = evaluated
                .iter()
                .filter(|(i, _)| i.category == *category)
                .map(|(i, h)| card(i, h, &spaces))
                .collect();
            (!cards.is_empty()).then(|| VaultStack {
                key: category.as_str().to_owned(),
                title: category.label_it().to_owned(),
                accent_hex: category.accent_hex().to_owned(),
                icon: category.icon().to_owned(),
                cards,
            })
        })
        .collect();
    Ok(VaultOverview {
        travel_pack: travel,
        emergency_pack: emergency,
        stacks,
    })
}
