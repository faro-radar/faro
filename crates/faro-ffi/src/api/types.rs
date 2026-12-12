//! FFI data transfer objects. Flat, Dart-friendly shapes: ISO date strings,
//! integer cents, pre-formatted Italian labels and simple enums.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CategoryDto {
    IdentityDocument,
    WarrantyReturn,
    SubscriptionTrial,
    ContractPromo,
    VehicleAsset,
    HomeMaintenance,
    HealthRecurring,
    Custom,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RecurrenceDto {
    None,
    Monthly,
    Quarterly,
    Semiannual,
    Annual,
    Biennial,
    CustomDays,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HorizonStatusDto {
    Expired,
    Urgent,
    ActionWindow,
    Approaching,
    Calm,
    Resolved,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ItemStatusDto {
    Active,
    Resolved,
    Archived,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FocusKindDto {
    Due,
    ReturnWindow,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BucketDto {
    ActNow,
    ThisWeek,
    ThisMonth,
    NextThreeMonths,
    Later,
    Done,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SpanKindDto {
    Amount,
    PromoAmount,
    DueDate,
    PurchaseDate,
    Notice,
    Warranty,
    ReturnWindow,
    Trial,
    Recurrence,
    Category,
    Provider,
    Pack,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ActionKitKindDto {
    Cancellation,
    LegalWarranty,
    Withdrawal,
    RenewalQuote,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AttachmentKindDto {
    ReceiptScan,
    DocumentPdf,
    Photo,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SavingsReasonDto {
    TrialCancelled,
    PromoRenegotiated,
    ReturnCompleted,
    WarrantyClaimed,
    SubscriptionCut,
}

/// Editable fields of an item (create / update / capture preview).
#[derive(Debug, Clone, PartialEq)]
pub struct ItemInput {
    pub space_id: i64,
    pub title: String,
    pub provider: Option<String>,
    pub category: CategoryDto,
    pub purchase_date: Option<String>,
    pub due_date: String,
    pub notice_period_days: u32,
    pub return_window_days: Option<u32>,
    pub warranty_months: Option<u32>,
    pub recurrence: RecurrenceDto,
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
    pub travel_pack: bool,
    pub emergency_pack: bool,
}

/// An item together with its evaluated horizon, ready to render as a card.
#[derive(Debug, Clone, PartialEq)]
pub struct ItemCard {
    pub id: i64,
    pub space_id: i64,
    pub space_name: String,
    pub space_accent_hex: String,
    pub title: String,
    pub provider: Option<String>,
    pub category: CategoryDto,
    pub category_label: String,
    pub category_accent_hex: String,
    pub category_icon: String,
    pub item_status: ItemStatusDto,
    pub status: HorizonStatusDto,
    pub status_label: String,
    pub headline: String,
    pub bucket: BucketDto,
    pub focus: FocusKindDto,
    pub focus_date: String,
    pub focus_label: String,
    pub due_date: String,
    pub due_label: String,
    pub days_until_focus: i64,
    pub action_window_start: String,
    pub progress_ratio: f64,
    pub action_zone_start_ratio: f64,
    pub amount_cents: Option<i64>,
    pub amount_label: Option<String>,
    pub is_promo_cliff: bool,
    pub post_promo_amount_cents: Option<i64>,
    pub annual_promo_risk_cents: Option<i64>,
    pub monthly_equivalent_cents: Option<i64>,
    pub recurrence: RecurrenceDto,
    pub recurrence_label: String,
    pub is_snoozed: bool,
    pub snoozed_until: Option<String>,
    pub return_days_left: Option<i64>,
    pub travel_pack: bool,
    pub emergency_pack: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct SpaceDto {
    pub id: i64,
    pub name: String,
    pub icon: String,
    pub accent_hex: String,
    pub item_count: u32,
}

/// Living Horizon state for the Radar tab.
#[derive(Debug, Clone, PartialEq)]
pub struct HorizonSnapshot {
    pub today: String,
    pub horizon_days: u32,
    pub headline: String,
    pub tone: HorizonStatusDto,
    pub urgent_count: u32,
    pub action_window_count: u32,
    pub approaching_count: u32,
    pub calm_count: u32,
    pub expired_count: u32,
    pub monthly_equivalent_cents: i64,
    pub saved_this_year_cents: i64,
    pub annual_promo_risk_cents: i64,
    pub act_now: Vec<ItemCard>,
    pub upcoming: Vec<ItemCard>,
    /// Packed `[t, lane, statusCode, weight] × n` for the radar shader.
    pub radar_nodes: Vec<f32>,
    pub radar_item_ids: Vec<i64>,
    pub spaces: Vec<SpaceDto>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct TokenSpanDto {
    pub start: u32,
    pub end: u32,
    pub kind: SpanKindDto,
    pub label: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct InferenceDto {
    pub field: String,
    pub label: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ParsedCaptureDto {
    pub title: Option<String>,
    pub provider: Option<String>,
    pub category: Option<CategoryDto>,
    pub category_label: Option<String>,
    pub amount_cents: Option<i64>,
    pub currency: String,
    pub post_promo_amount_cents: Option<i64>,
    pub is_promo_cliff: bool,
    pub due_date: Option<String>,
    pub purchase_date: Option<String>,
    pub notice_period_days: Option<u32>,
    pub warranty_months: Option<u32>,
    pub return_window_days: Option<u32>,
    pub is_trial: bool,
    pub trial_days: Option<u32>,
    pub recurrence: Option<RecurrenceDto>,
    pub travel_pack: bool,
    pub emergency_pack: bool,
    pub spans: Vec<TokenSpanDto>,
    pub inferences: Vec<InferenceDto>,
    pub confidence: f32,
    /// Engine latency for this parse, measured in Rust (microseconds).
    pub parse_micros: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct BlueprintDto {
    pub id: String,
    pub name: String,
    pub group: String,
    pub category: CategoryDto,
    pub icon: String,
    pub rule: String,
    pub notice_period_days: u32,
    pub warranty_months: Option<u32>,
    pub return_window_days: Option<u32>,
    pub recurrence: RecurrenceDto,
    pub is_promo_cliff: bool,
    pub requires_due_date: bool,
    pub keywords: Vec<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct AttachmentDto {
    pub id: i64,
    pub item_id: i64,
    pub kind: AttachmentKindDto,
    pub local_path: String,
    pub enhanced_path: Option<String>,
    pub label: Option<String>,
    pub file_size_bytes: i64,
    pub created_at: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct TimelineEntryDto {
    pub label: String,
    pub cycle_start_date: String,
    pub cycle_end_date: String,
    pub amount_paid_cents: Option<i64>,
    pub delta_cents: Option<i64>,
    pub delta_percent: Option<f64>,
    pub is_current: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct SavingSuggestionDto {
    pub reason: SavingsReasonDto,
    pub reason_label: String,
    pub amount_cents: i64,
    pub explanation: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ItemDetail {
    pub card: ItemCard,
    pub input: ItemInput,
    pub attachments: Vec<AttachmentDto>,
    pub timeline: Vec<TimelineEntryDto>,
    pub action_kits: Vec<ActionKitKindDto>,
    pub saving_suggestion: Option<SavingSuggestionDto>,
    pub warranty_end: Option<String>,
    pub return_deadline: Option<String>,
    pub cycle_start: String,
    pub notes: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct VaultStack {
    pub key: String,
    pub title: String,
    pub accent_hex: String,
    pub icon: String,
    pub cards: Vec<ItemCard>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct VaultOverview {
    pub travel_pack: Vec<ItemCard>,
    pub emergency_pack: Vec<ItemCard>,
    pub stacks: Vec<VaultStack>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct PulsePayment {
    pub item_id: i64,
    pub title: String,
    pub date: String,
    pub date_label: String,
    pub amount_cents: i64,
    pub category: CategoryDto,
    pub is_post_promo: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct PulseMonth {
    pub label: String,
    pub year: i32,
    pub month: u32,
    pub total_cents: i64,
    pub is_heavy: bool,
    pub payments: Vec<PulsePayment>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct CategorySlice {
    pub category: CategoryDto,
    pub label: String,
    pub accent_hex: String,
    pub total_cents: i64,
    pub ratio: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct SavingDto {
    pub id: i64,
    pub item_id: Option<i64>,
    pub title: String,
    pub reason: SavingsReasonDto,
    pub reason_label: String,
    pub amount_cents: i64,
    pub recorded_at: String,
}

/// Pulse tab: costs, heavy months, categories and savings.
#[derive(Debug, Clone, PartialEq)]
pub struct PulseSnapshot {
    pub monthly_cost_cents: i64,
    pub twelve_month_total_cents: i64,
    pub saved_this_year_cents: i64,
    pub saved_all_time_cents: i64,
    pub peak_threshold_cents: i64,
    pub promo_exposure_cents: i64,
    pub months: Vec<PulseMonth>,
    /// Month totals as a GPU-friendly buffer for the chart painter.
    pub month_totals: Vec<f32>,
    pub categories: Vec<CategorySlice>,
    pub promo_watchlist: Vec<ItemCard>,
    pub savings: Vec<SavingDto>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ActionKitDocDto {
    pub kind: ActionKitKindDto,
    pub title: String,
    pub subject: String,
    pub body: String,
    pub legal_basis: Option<String>,
    pub recipient_hint: Option<String>,
    pub channels: Vec<String>,
    pub missing_fields: Vec<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct EnhancedReceiptDto {
    pub bytes: Vec<u8>,
    pub width: u32,
    pub height: u32,
    pub mime_type: String,
    pub contrast_before: f32,
    pub contrast_after: f32,
    pub elapsed_millis: f64,
}

/// One page of a PDF proof, as an opaque PNG.
#[derive(Debug, Clone, PartialEq)]
pub struct PdfPageDto {
    pub bytes: Vec<u8>,
    pub width: u32,
    pub height: u32,
    pub page: u32,
    pub page_count: u32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct HolderDto {
    pub full_name: Option<String>,
    pub address: Option<String>,
    pub city: Option<String>,
    pub email: Option<String>,
    pub phone: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct PreferencesDto {
    pub theme: String,
    pub currency: String,
    pub biometric_enabled: bool,
    pub quiet_hours_enabled: bool,
    pub quiet_start_minute: u32,
    pub quiet_end_minute: u32,
    pub reduce_motion: bool,
    pub haptics_enabled: bool,
    pub onboarding_completed: bool,
    pub notifications_enabled: bool,
    pub holder: HolderDto,
}

#[derive(Debug, Clone, PartialEq)]
pub struct DataSummaryDto {
    pub spaces: u32,
    pub items: u32,
    pub attachments: u32,
    pub renewal_history: u32,
    pub savings: u32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct BackupInfoDto {
    pub encrypted: bool,
    pub format: String,
    pub version: u32,
    pub kdf_memory_kib: Option<u32>,
    pub kdf_iterations: Option<u32>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct NotificationDto {
    pub id: i32,
    pub item_id: i64,
    pub step: String,
    /// Local wall-clock time, ISO `YYYY-MM-DDTHH:MM:SS`.
    pub fire_at: String,
    pub title: String,
    pub body: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RenewalResultDto {
    pub card: ItemCard,
    pub archived_label: String,
    pub archived_amount_cents: Option<i64>,
    pub delta_cents: Option<i64>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ResolveResultDto {
    pub card: ItemCard,
    pub saved_amount_cents: Option<i64>,
    pub saved_this_year_cents: i64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct EngineInfo {
    pub engine_version: String,
    pub schema_version: i64,
    pub journal_mode: String,
    pub seeded_demo: bool,
    pub item_count: u32,
}
