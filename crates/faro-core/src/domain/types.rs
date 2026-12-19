//! Strict domain types. Enum codes are the exact strings stored in SQLite and
//! exchanged over FFI/WASM; struct fields serialize in camelCase for JS/Dart.

use std::collections::BTreeMap;
use std::fmt;
use std::str::FromStr;

use chrono::NaiveDate;
use serde::{Deserialize, Serialize};

use super::error::{FaroError, FaroResult};

/// Declares a fieldless enum backed by stable string codes.
macro_rules! code_enum {
    (
        $(#[$meta:meta])*
        pub enum $name:ident { $( $(#[$vmeta:meta])* $variant:ident => $code:literal ),+ $(,)? }
    ) => {
        $(#[$meta])*
        #[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
        pub enum $name {
            $( $(#[$vmeta])* #[serde(rename = $code)] $variant ),+
        }

        impl $name {
            /// Every variant, in declaration order.
            pub const ALL: &'static [$name] = &[$($name::$variant),+];

            /// Stable storage / wire code.
            pub fn as_str(self) -> &'static str {
                match self { $($name::$variant => $code),+ }
            }

            /// Parses a storage / wire code.
            pub fn parse(value: &str) -> FaroResult<Self> {
                match value.trim() {
                    $($code => Ok($name::$variant),)+
                    other => Err(FaroError::InvalidEnum {
                        kind: stringify!($name),
                        value: other.to_owned(),
                    }),
                }
            }
        }

        impl fmt::Display for $name {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str(self.as_str())
            }
        }

        impl FromStr for $name {
            type Err = FaroError;
            fn from_str(value: &str) -> Result<Self, Self::Err> {
                Self::parse(value)
            }
        }
    };
}

code_enum! {
    /// What kind of real-life deadline an item represents.
    pub enum Category {
        IdentityDocument => "identity_document",
        WarrantyReturn => "warranty_return",
        SubscriptionTrial => "subscription_trial",
        ContractPromo => "contract_promo",
        VehicleAsset => "vehicle_asset",
        HomeMaintenance => "home_maintenance",
        HealthRecurring => "health_recurring",
        Custom => "custom",
    }
}

impl Category {
    /// Italian label used in the UI.
    pub fn label_it(self) -> &'static str {
        match self {
            Category::IdentityDocument => "Documenti",
            Category::WarrantyReturn => "Garanzie & Resi",
            Category::SubscriptionTrial => "Abbonamenti & Prove",
            Category::ContractPromo => "Contratti & Promo",
            Category::VehicleAsset => "Auto & Moto",
            Category::HomeMaintenance => "Casa",
            Category::HealthRecurring => "Salute",
            Category::Custom => "Altro",
        }
    }

    /// English label (landing page, EN capture).
    pub fn label_en(self) -> &'static str {
        match self {
            Category::IdentityDocument => "Documents",
            Category::WarrantyReturn => "Warranties & Returns",
            Category::SubscriptionTrial => "Subscriptions & Trials",
            Category::ContractPromo => "Contracts & Promos",
            Category::VehicleAsset => "Vehicles",
            Category::HomeMaintenance => "Home",
            Category::HealthRecurring => "Health",
            Category::Custom => "Other",
        }
    }

    /// Accent color from the Obsidian Studio design system.
    pub fn accent_hex(self) -> &'static str {
        match self {
            Category::IdentityDocument => "#60A5FA",
            Category::WarrantyReturn => "#34D399",
            Category::SubscriptionTrial => "#F59E0B",
            Category::ContractPromo => "#FB7185",
            Category::VehicleAsset => "#38BDF8",
            Category::HomeMaintenance => "#A78BFA",
            Category::HealthRecurring => "#2DD4BF",
            Category::Custom => "#94A0B2",
        }
    }

    /// Lucide icon name (shared by Flutter and the landing page).
    pub fn icon(self) -> &'static str {
        match self {
            Category::IdentityDocument => "id-card",
            Category::WarrantyReturn => "shield-check",
            Category::SubscriptionTrial => "repeat",
            Category::ContractPromo => "file-signature",
            Category::VehicleAsset => "car",
            Category::HomeMaintenance => "house",
            Category::HealthRecurring => "heart-pulse",
            Category::Custom => "sparkles",
        }
    }

    /// Notice period used when the user does not specify one.
    pub fn default_notice_days(self) -> u32 {
        match self {
            Category::IdentityDocument => 90,
            Category::WarrantyReturn => 30,
            Category::SubscriptionTrial => 3,
            Category::ContractPromo => 30,
            Category::VehicleAsset => 30,
            Category::HomeMaintenance => 30,
            Category::HealthRecurring => 14,
            Category::Custom => 7,
        }
    }
}

code_enum! {
    /// How an item repeats once its cycle ends.
    pub enum RecurrenceType {
        None => "none",
        Monthly => "monthly",
        Quarterly => "quarterly",
        Semiannual => "semiannual",
        Annual => "annual",
        Biennial => "biennial",
        CustomDays => "custom_days",
    }
}

impl RecurrenceType {
    /// Length in months for month-based recurrences.
    pub fn months(self) -> Option<i32> {
        match self {
            RecurrenceType::Monthly => Some(1),
            RecurrenceType::Quarterly => Some(3),
            RecurrenceType::Semiannual => Some(6),
            RecurrenceType::Annual => Some(12),
            RecurrenceType::Biennial => Some(24),
            RecurrenceType::None | RecurrenceType::CustomDays => None,
        }
    }

    /// Number of payments per year (exact rational for custom intervals).
    pub fn periods_per_year(self, interval_days: Option<u32>) -> Option<f64> {
        match self {
            RecurrenceType::None => None,
            RecurrenceType::CustomDays => interval_days
                .filter(|d| *d > 0)
                .map(|d| 365.0 / f64::from(d)),
            other => other.months().map(|m| 12.0 / f64::from(m)),
        }
    }

    pub fn is_recurring(self) -> bool {
        !matches!(self, RecurrenceType::None)
    }

    pub fn label_it(self) -> &'static str {
        match self {
            RecurrenceType::None => "Una tantum",
            RecurrenceType::Monthly => "Mensile",
            RecurrenceType::Quarterly => "Trimestrale",
            RecurrenceType::Semiannual => "Semestrale",
            RecurrenceType::Annual => "Annuale",
            RecurrenceType::Biennial => "Biennale",
            RecurrenceType::CustomDays => "Personalizzata",
        }
    }
}

code_enum! {
    /// Lifecycle of an item.
    pub enum ItemStatus {
        Active => "active",
        Resolved => "resolved",
        Archived => "archived",
    }
}

code_enum! {
    /// Computed state of an item on the horizon.
    pub enum HorizonStatus {
        Expired => "expired",
        Urgent => "urgent",
        ActionWindow => "action_window",
        Approaching => "approaching",
        Calm => "calm",
        Resolved => "resolved",
    }
}

impl HorizonStatus {
    /// Sorting rank: lower is more pressing.
    pub fn rank(self) -> u8 {
        match self {
            HorizonStatus::Urgent => 0,
            HorizonStatus::Expired => 1,
            HorizonStatus::ActionWindow => 2,
            HorizonStatus::Approaching => 3,
            HorizonStatus::Calm => 4,
            HorizonStatus::Resolved => 5,
        }
    }

    pub fn label_it(self) -> &'static str {
        match self {
            HorizonStatus::Expired => "Scaduto",
            HorizonStatus::Urgent => "Urgente",
            HorizonStatus::ActionWindow => "Finestra aperta",
            HorizonStatus::Approaching => "In arrivo",
            HorizonStatus::Calm => "Sereno",
            HorizonStatus::Resolved => "Risolto",
        }
    }

    /// True when the user should act now.
    pub fn needs_action(self) -> bool {
        matches!(
            self,
            HorizonStatus::Urgent | HorizonStatus::ActionWindow | HorizonStatus::Expired
        )
    }
}

code_enum! {
    pub enum AttachmentType {
        ReceiptScan => "receipt_scan",
        DocumentPdf => "document_pdf",
        Photo => "photo",
    }
}

code_enum! {
    /// Why money was saved thanks to an Action Window.
    pub enum SavingsReason {
        TrialCancelled => "trial_cancelled",
        PromoRenegotiated => "promo_renegotiated",
        ReturnCompleted => "return_completed",
        WarrantyClaimed => "warranty_claimed",
        SubscriptionCut => "subscription_cut",
    }
}

impl SavingsReason {
    pub fn label_it(self) -> &'static str {
        match self {
            SavingsReason::TrialCancelled => "Prova disdetta in tempo",
            SavingsReason::PromoRenegotiated => "Promo rinegoziata",
            SavingsReason::ReturnCompleted => "Reso completato",
            SavingsReason::WarrantyClaimed => "Garanzia ottenuta",
            SavingsReason::SubscriptionCut => "Abbonamento tagliato",
        }
    }
}

code_enum! {
    /// Offline quick-access packs shown at the top of the Vault.
    pub enum PackFlag {
        Travel => "travel",
        Emergency => "emergency",
    }
}

/// A user-editable item, before it gets an id and timestamps.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ItemDraft {
    pub space_id: i64,
    pub title: String,
    pub provider: Option<String>,
    pub category: Category,
    pub purchase_date: Option<NaiveDate>,
    pub due_date: NaiveDate,
    pub notice_period_days: u32,
    pub return_window_days: Option<u32>,
    pub warranty_months: Option<u32>,
    pub recurrence_type: RecurrenceType,
    pub recurrence_interval_days: Option<u32>,
    /// Price per recurrence period, in cents (exact integer money arithmetic).
    pub amount_cents: Option<i64>,
    pub currency: String,
    pub is_promo_cliff: bool,
    pub post_promo_amount_cents: Option<i64>,
    pub serial_number: Option<String>,
    pub customer_code: Option<String>,
    pub policy_or_doc_number: Option<String>,
    pub provider_phone: Option<String>,
    pub provider_email: Option<String>,
    pub action_url: Option<String>,
    pub notes: Option<String>,
    pub tags: Vec<String>,
    pub pack_flags: Vec<PackFlag>,
}

/// Hard limits that keep the engine's arithmetic far from overflow.
pub const MAX_AMOUNT_CENTS: i64 = 100_000_000_000; // 1 billion in currency units
pub const MAX_NOTICE_DAYS: u32 = 3_650;
pub const MAX_WARRANTY_MONTHS: u32 = 240;
pub const MAX_RETURN_DAYS: u32 = 365;
pub const MAX_CUSTOM_INTERVAL_DAYS: u32 = 3_650;

impl ItemDraft {
    /// Minimal draft with sensible defaults for the category.
    pub fn new(
        space_id: i64,
        title: impl Into<String>,
        category: Category,
        due: NaiveDate,
    ) -> Self {
        Self {
            space_id,
            title: title.into(),
            provider: None,
            category,
            purchase_date: None,
            due_date: due,
            notice_period_days: category.default_notice_days(),
            return_window_days: None,
            warranty_months: None,
            recurrence_type: RecurrenceType::None,
            recurrence_interval_days: None,
            amount_cents: None,
            currency: "EUR".to_owned(),
            is_promo_cliff: false,
            post_promo_amount_cents: None,
            serial_number: None,
            customer_code: None,
            policy_or_doc_number: None,
            provider_phone: None,
            provider_email: None,
            action_url: None,
            notes: None,
            tags: Vec::new(),
            pack_flags: Vec::new(),
        }
    }

    /// Validates business invariants before persisting or evaluating.
    pub fn validate(&self) -> FaroResult<()> {
        if self.title.trim().is_empty() {
            return Err(FaroError::Validation("il titolo è obbligatorio".into()));
        }
        if self.title.chars().count() > 120 {
            return Err(FaroError::Validation(
                "il titolo può contenere al massimo 120 caratteri".into(),
            ));
        }
        for (name, value) in [
            ("importo", self.amount_cents),
            ("importo post-promo", self.post_promo_amount_cents),
        ] {
            if let Some(v) = value
                && !(0..=MAX_AMOUNT_CENTS).contains(&v)
            {
                return Err(FaroError::Validation(format!("{name} fuori intervallo")));
            }
        }
        if self.notice_period_days > MAX_NOTICE_DAYS {
            return Err(FaroError::Validation("preavviso oltre 10 anni".into()));
        }
        if self
            .warranty_months
            .is_some_and(|m| m > MAX_WARRANTY_MONTHS)
        {
            return Err(FaroError::Validation("garanzia oltre 20 anni".into()));
        }
        if self.return_window_days.is_some_and(|d| d > MAX_RETURN_DAYS) {
            return Err(FaroError::Validation(
                "finestra di reso oltre 1 anno".into(),
            ));
        }
        if self.recurrence_type == RecurrenceType::CustomDays {
            match self.recurrence_interval_days {
                Some(d) if (1..=MAX_CUSTOM_INTERVAL_DAYS).contains(&d) => {}
                _ => {
                    return Err(FaroError::Validation(
                        "la ricorrenza personalizzata richiede un intervallo tra 1 e 3650 giorni"
                            .into(),
                    ));
                }
            }
        }
        if self.is_promo_cliff && self.post_promo_amount_cents.is_none() {
            return Err(FaroError::Validation(
                "un aumento di prezzo richiede l'importo dopo la promozione".into(),
            ));
        }
        if let Some(purchase) = self.purchase_date
            && purchase > self.due_date
            && self.return_window_days.is_none()
        {
            return Err(FaroError::Validation(
                "la data di acquisto non può seguire la scadenza".into(),
            ));
        }
        if self.currency.len() != 3 || !self.currency.chars().all(|c| c.is_ascii_uppercase()) {
            return Err(FaroError::Validation(
                "valuta non valida (codice ISO 4217, es. EUR)".into(),
            ));
        }
        Ok(())
    }
}

/// A persisted item.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Item {
    pub id: i64,
    pub space_id: i64,
    pub title: String,
    pub provider: Option<String>,
    pub category: Category,
    pub purchase_date: Option<NaiveDate>,
    pub due_date: NaiveDate,
    pub notice_period_days: u32,
    pub return_window_days: Option<u32>,
    pub warranty_months: Option<u32>,
    pub recurrence_type: RecurrenceType,
    pub recurrence_interval_days: Option<u32>,
    pub amount_cents: Option<i64>,
    pub currency: String,
    pub is_promo_cliff: bool,
    pub post_promo_amount_cents: Option<i64>,
    pub serial_number: Option<String>,
    pub customer_code: Option<String>,
    pub policy_or_doc_number: Option<String>,
    pub provider_phone: Option<String>,
    pub provider_email: Option<String>,
    pub action_url: Option<String>,
    pub notes: Option<String>,
    pub tags: Vec<String>,
    pub pack_flags: Vec<PackFlag>,
    pub status: ItemStatus,
    pub snoozed_until: Option<NaiveDate>,
    pub created_at: String,
    pub updated_at: String,
}

impl Item {
    /// Materializes a draft (used by the WASM playground and by tests).
    pub fn from_draft(id: i64, draft: ItemDraft, timestamp: &str) -> Self {
        Self {
            id,
            space_id: draft.space_id,
            title: draft.title,
            provider: draft.provider,
            category: draft.category,
            purchase_date: draft.purchase_date,
            due_date: draft.due_date,
            notice_period_days: draft.notice_period_days,
            return_window_days: draft.return_window_days,
            warranty_months: draft.warranty_months,
            recurrence_type: draft.recurrence_type,
            recurrence_interval_days: draft.recurrence_interval_days,
            amount_cents: draft.amount_cents,
            currency: draft.currency,
            is_promo_cliff: draft.is_promo_cliff,
            post_promo_amount_cents: draft.post_promo_amount_cents,
            serial_number: draft.serial_number,
            customer_code: draft.customer_code,
            policy_or_doc_number: draft.policy_or_doc_number,
            provider_phone: draft.provider_phone,
            provider_email: draft.provider_email,
            action_url: draft.action_url,
            notes: draft.notes,
            tags: draft.tags,
            pack_flags: draft.pack_flags,
            status: ItemStatus::Active,
            snoozed_until: None,
            created_at: timestamp.to_owned(),
            updated_at: timestamp.to_owned(),
        }
    }

    /// Extracts the editable part.
    pub fn to_draft(&self) -> ItemDraft {
        ItemDraft {
            space_id: self.space_id,
            title: self.title.clone(),
            provider: self.provider.clone(),
            category: self.category,
            purchase_date: self.purchase_date,
            due_date: self.due_date,
            notice_period_days: self.notice_period_days,
            return_window_days: self.return_window_days,
            warranty_months: self.warranty_months,
            recurrence_type: self.recurrence_type,
            recurrence_interval_days: self.recurrence_interval_days,
            amount_cents: self.amount_cents,
            currency: self.currency.clone(),
            is_promo_cliff: self.is_promo_cliff,
            post_promo_amount_cents: self.post_promo_amount_cents,
            serial_number: self.serial_number.clone(),
            customer_code: self.customer_code.clone(),
            policy_or_doc_number: self.policy_or_doc_number.clone(),
            provider_phone: self.provider_phone.clone(),
            provider_email: self.provider_email.clone(),
            action_url: self.action_url.clone(),
            notes: self.notes.clone(),
            tags: self.tags.clone(),
            pack_flags: self.pack_flags.clone(),
        }
    }

    pub fn is_active(&self) -> bool {
        self.status == ItemStatus::Active
    }
}

/// A life area grouping items ("Casa", "Auto & Moto", ...).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Space {
    pub id: i64,
    pub name: String,
    pub icon: String,
    pub accent_hex: String,
    pub sort_order: i32,
    pub created_at: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NewSpace {
    pub name: String,
    pub icon: String,
    pub accent_hex: String,
    pub sort_order: i32,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Attachment {
    pub id: i64,
    pub item_id: i64,
    pub attachment_type: AttachmentType,
    pub local_path: String,
    pub enhanced_path: Option<String>,
    pub label: Option<String>,
    pub file_size_bytes: i64,
    pub created_at: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NewAttachment {
    pub item_id: i64,
    pub attachment_type: AttachmentType,
    pub local_path: String,
    pub enhanced_path: Option<String>,
    pub label: Option<String>,
    pub file_size_bytes: i64,
}

/// One archived cycle of an asset (insurance year, subscription period...).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RenewalRecord {
    pub id: i64,
    pub item_id: i64,
    pub cycle_start_date: NaiveDate,
    pub cycle_end_date: NaiveDate,
    pub amount_paid_cents: Option<i64>,
    pub currency: String,
    pub notes: Option<String>,
    pub attachment_path: Option<String>,
    pub completed_at: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NewRenewalRecord {
    pub item_id: i64,
    pub cycle_start_date: NaiveDate,
    pub cycle_end_date: NaiveDate,
    pub amount_paid_cents: Option<i64>,
    pub currency: String,
    pub notes: Option<String>,
    pub attachment_path: Option<String>,
}

/// Money kept in the user's pocket thanks to FARO.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SavingsEntry {
    pub id: i64,
    pub item_id: Option<i64>,
    pub title: String,
    pub reason: SavingsReason,
    pub saved_amount_cents: i64,
    pub currency: String,
    pub recorded_at: NaiveDate,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NewSaving {
    pub item_id: Option<i64>,
    pub title: String,
    pub reason: SavingsReason,
    pub saved_amount_cents: i64,
    pub currency: String,
}

/// Quiet hours for local notifications, in minutes from midnight.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QuietHours {
    pub enabled: bool,
    pub start_minute: u16,
    pub end_minute: u16,
}

impl Default for QuietHours {
    fn default() -> Self {
        Self {
            enabled: true,
            start_minute: 22 * 60,
            end_minute: 8 * 60,
        }
    }
}

/// Personal data used only to pre-fill Action Kit letters (never leaves the device).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct HolderProfile {
    pub full_name: Option<String>,
    pub address: Option<String>,
    pub city: Option<String>,
    pub email: Option<String>,
    pub phone: Option<String>,
}

/// Typed view over the `app_preferences` key/value table.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Preferences {
    /// `dark` (Obsidian Studio), `light` (Warm Alabaster) or `system`.
    pub theme: String,
    pub currency: String,
    pub biometric_enabled: bool,
    pub quiet_hours: QuietHours,
    pub reduce_motion: bool,
    pub haptics_enabled: bool,
    pub onboarding_completed: bool,
    pub notifications_enabled: bool,
    pub holder: HolderProfile,
}

impl Default for Preferences {
    fn default() -> Self {
        Self {
            theme: "light".to_owned(),
            currency: "EUR".to_owned(),
            biometric_enabled: false,
            quiet_hours: QuietHours::default(),
            reduce_motion: false,
            haptics_enabled: true,
            onboarding_completed: false,
            notifications_enabled: true,
            holder: HolderProfile::default(),
        }
    }
}

impl Preferences {
    /// Keys accepted by the preferences table (one per field).
    pub const KEYS: &'static [&'static str] = &[
        "theme",
        "currency",
        "biometricEnabled",
        "quietHours",
        "reduceMotion",
        "hapticsEnabled",
        "onboardingCompleted",
        "notificationsEnabled",
        "holder",
    ];

    /// Builds preferences from stored key/value JSON, ignoring unknown keys and
    /// falling back to defaults for anything missing or malformed.
    pub fn from_pairs(pairs: &BTreeMap<String, serde_json::Value>) -> Self {
        let mut base = match serde_json::to_value(Self::default()) {
            Ok(serde_json::Value::Object(map)) => map,
            _ => return Self::default(),
        };
        for (key, value) in pairs {
            if Self::KEYS.contains(&key.as_str()) {
                base.insert(key.clone(), value.clone());
            }
        }
        serde_json::from_value(serde_json::Value::Object(base)).unwrap_or_default()
    }

    /// Validates a single key/value pair before it is stored.
    pub fn validate_pair(key: &str, value: &serde_json::Value) -> FaroResult<()> {
        if !Self::KEYS.contains(&key) {
            return Err(FaroError::Validation(format!(
                "preferenza sconosciuta: {key}"
            )));
        }
        let mut probe = BTreeMap::new();
        probe.insert(key.to_owned(), value.clone());
        let merged = Self::from_pairs(&probe);
        let roundtrip = serde_json::to_value(&merged)?;
        if roundtrip.get(key) != Some(value) {
            return Err(FaroError::Validation(format!(
                "valore non valido per la preferenza {key}"
            )));
        }
        if key == "theme" && !matches!(merged.theme.as_str(), "dark" | "light" | "system") {
            return Err(FaroError::Validation("tema non valido".into()));
        }
        Ok(())
    }
}

/// Versioned, self-describing export of the whole vault (`FaroBackupV1`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FaroBackupV1 {
    pub format: String,
    pub version: u32,
    pub engine_version: String,
    pub exported_at: String,
    pub spaces: Vec<Space>,
    pub items: Vec<Item>,
    pub attachments: Vec<Attachment>,
    pub renewal_history: Vec<RenewalRecord>,
    pub savings_ledger: Vec<SavingsEntry>,
    pub preferences: BTreeMap<String, serde_json::Value>,
}

impl FaroBackupV1 {
    pub const FORMAT: &'static str = "faro-backup";
    pub const VERSION: u32 = 1;

    pub fn check_header(&self) -> FaroResult<()> {
        if self.format != Self::FORMAT {
            return Err(FaroError::UnsupportedBackup(self.format.clone()));
        }
        if self.version != Self::VERSION {
            return Err(FaroError::UnsupportedBackup(format!(
                "versione {}",
                self.version
            )));
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn enum_codes_roundtrip() {
        for c in Category::ALL {
            assert_eq!(Category::parse(c.as_str()).expect("roundtrip"), *c);
            let json = serde_json::to_string(c).expect("json");
            assert_eq!(json, format!("\"{}\"", c.as_str()));
        }
        for r in RecurrenceType::ALL {
            assert_eq!(r.as_str().parse::<RecurrenceType>().expect("parse"), *r);
        }
        assert!(Category::parse("passport").is_err());
    }

    #[test]
    fn periods_per_year_is_exact() {
        assert_eq!(RecurrenceType::Monthly.periods_per_year(None), Some(12.0));
        assert_eq!(RecurrenceType::Biennial.periods_per_year(None), Some(0.5));
        assert_eq!(
            RecurrenceType::CustomDays.periods_per_year(Some(73)),
            Some(5.0)
        );
        assert_eq!(RecurrenceType::None.periods_per_year(None), None);
    }

    #[test]
    fn draft_validation_rejects_inconsistent_data() {
        let due = NaiveDate::from_ymd_opt(2027, 11, 15).expect("date");
        let mut draft = ItemDraft::new(1, "Fibra", Category::ContractPromo, due);
        assert!(draft.validate().is_ok());
        draft.is_promo_cliff = true;
        assert!(draft.validate().is_err());
        draft.post_promo_amount_cents = Some(3_990);
        assert!(draft.validate().is_ok());
        draft.amount_cents = Some(-1);
        assert!(draft.validate().is_err());
        draft.amount_cents = Some(2_490);
        draft.recurrence_type = RecurrenceType::CustomDays;
        assert!(draft.validate().is_err());
        draft.recurrence_interval_days = Some(30);
        assert!(draft.validate().is_ok());
        draft.title = "   ".into();
        assert!(draft.validate().is_err());
    }

    #[test]
    fn preferences_merge_and_validate() {
        let mut pairs = BTreeMap::new();
        pairs.insert("theme".to_owned(), serde_json::json!("light"));
        pairs.insert("unknownKey".to_owned(), serde_json::json!(42));
        pairs.insert("reduceMotion".to_owned(), serde_json::json!(true));
        let prefs = Preferences::from_pairs(&pairs);
        assert_eq!(prefs.theme, "light");
        assert!(prefs.reduce_motion);
        assert!(prefs.haptics_enabled);
        assert!(Preferences::validate_pair("theme", &serde_json::json!("system")).is_ok());
        assert!(Preferences::validate_pair("theme", &serde_json::json!("neon")).is_err());
        assert!(Preferences::validate_pair("reduceMotion", &serde_json::json!("yes")).is_err());
        assert!(Preferences::validate_pair("nope", &serde_json::json!(1)).is_err());
    }
}
