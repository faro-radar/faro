//! Preferences, encrypted backups, demo data and the notification plan.

use chrono::{NaiveDateTime, NaiveTime};
use faro_core::crypto::vault_backup::{
    export_backup_json, import_backup_json, inspect_backup_json,
};
use faro_core::engine::notifications::{plan, NotificationStep};
use faro_core::storage::repository::{DataSummary, ItemFilter};
use faro_core::Preferences;

use crate::api::types::{
    BackupInfoDto, DataSummaryDto, HolderDto, NotificationDto, PreferencesDto,
};
use crate::state::{mutate, with_engine};

fn prefs_dto(p: &Preferences) -> PreferencesDto {
    PreferencesDto {
        theme: p.theme.clone(),
        currency: p.currency.clone(),
        biometric_enabled: p.biometric_enabled,
        quiet_hours_enabled: p.quiet_hours.enabled,
        quiet_start_minute: u32::from(p.quiet_hours.start_minute),
        quiet_end_minute: u32::from(p.quiet_hours.end_minute),
        reduce_motion: p.reduce_motion,
        haptics_enabled: p.haptics_enabled,
        onboarding_completed: p.onboarding_completed,
        notifications_enabled: p.notifications_enabled,
        holder: HolderDto {
            full_name: p.holder.full_name.clone(),
            address: p.holder.address.clone(),
            city: p.holder.city.clone(),
            email: p.holder.email.clone(),
            phone: p.holder.phone.clone(),
        },
    }
}

fn summary_dto(s: DataSummary) -> DataSummaryDto {
    DataSummaryDto {
        spaces: s.spaces as u32,
        items: s.items as u32,
        attachments: s.attachments as u32,
        renewal_history: s.renewal_history as u32,
        savings: s.savings as u32,
    }
}

pub async fn get_preferences() -> anyhow::Result<PreferencesDto> {
    with_engine(|e| Ok(prefs_dto(&e.repo.preferences()?)))
}

/// Stores one preference; `value_json` is the JSON encoding of the value.
pub async fn set_preference(key: String, value_json: String) -> anyhow::Result<PreferencesDto> {
    let value: serde_json::Value = serde_json::from_str(&value_json)?;
    with_engine(|e| Ok(prefs_dto(&e.repo.set_preference(&key, value)?)))
}

/// Exports the whole vault (`FaroBackupV1`), sealed with Argon2id + AES-256-GCM
/// when a passphrase is given.
pub async fn export_backup(passphrase: Option<String>) -> anyhow::Result<String> {
    with_engine(|e| {
        let backup = e.repo.export_backup()?;
        Ok(export_backup_json(&backup, passphrase.as_deref())?)
    })
}

pub async fn inspect_backup(json: String) -> anyhow::Result<BackupInfoDto> {
    let info = inspect_backup_json(&json)?;
    Ok(BackupInfoDto {
        encrypted: info.encrypted,
        format: info.format,
        version: info.version,
        kdf_memory_kib: info.kdf.map(|k| k.memory_kib),
        kdf_iterations: info.kdf.map(|k| k.iterations),
    })
}

/// Verifies (AEAD) and restores a backup, replacing the vault atomically.
pub async fn import_backup(
    json: String,
    passphrase: Option<String>,
) -> anyhow::Result<DataSummaryDto> {
    let backup = import_backup_json(&json, passphrase.as_deref())?;
    mutate(|e| Ok(summary_dto(e.repo.import_backup(&backup)?)))
}

pub async fn reset_demo_data() -> anyhow::Result<DataSummaryDto> {
    mutate(|e| {
        let today = e.today;
        Ok(summary_dto(e.repo.reset_demo(today)?))
    })
}

pub async fn clear_all_data() -> anyhow::Result<DataSummaryDto> {
    mutate(|e| Ok(summary_dto(e.repo.clear_all()?)))
}

pub async fn data_summary() -> anyhow::Result<DataSummaryDto> {
    with_engine(|e| Ok(summary_dto(e.repo.summary()?)))
}

/// Multi-step local notifications (window opens, mid-window, 24 h before),
/// shifted out of the stored quiet hours. `now_iso` is local wall-clock time.
pub async fn notification_plan(
    now_iso: String,
    preferred_minute: u32,
) -> anyhow::Result<Vec<NotificationDto>> {
    let now = NaiveDateTime::parse_from_str(&now_iso, "%Y-%m-%dT%H:%M:%S")?;
    let preferred = NaiveTime::from_hms_opt(
        preferred_minute.min(1_439) / 60,
        preferred_minute.min(1_439) % 60,
        0,
    )
    .ok_or_else(|| anyhow::anyhow!("orario non valido"))?;
    with_engine(|e| {
        let prefs = e.repo.preferences()?;
        if !prefs.notifications_enabled {
            return Ok(Vec::new());
        }
        let items = e.repo.list_items(ItemFilter::default())?;
        Ok(plan(&items, now, preferred, prefs.quiet_hours)
            .into_iter()
            .map(|n| NotificationDto {
                id: n.id,
                item_id: n.item_id,
                step: match n.step {
                    NotificationStep::WindowOpens => "window_opens",
                    NotificationStep::MidWindow => "mid_window",
                    NotificationStep::DayBefore => "day_before",
                }
                .to_owned(),
                fire_at: n.fire_at.format("%Y-%m-%dT%H:%M:%S").to_string(),
                title: n.title,
                body: n.body,
            })
            .collect())
    })
}
