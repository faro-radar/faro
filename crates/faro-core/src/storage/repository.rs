//! Typed CRUD over the FARO SQLite vault.

use std::collections::BTreeMap;
use std::path::Path;

use chrono::{NaiveDate, SecondsFormat, Utc};
use rusqlite::types::Type;
use rusqlite::{Connection, OptionalExtension, Row, params};
use serde::{Deserialize, Serialize};

use crate::domain::dates::{add_days, parse_iso_date, step_recurrence, to_iso};
use crate::domain::{
    Attachment, AttachmentType, Category, FaroBackupV1, FaroError, FaroResult, Item, ItemDraft,
    ItemStatus, NewAttachment, NewRenewalRecord, NewSaving, NewSpace, PackFlag, Preferences,
    RecurrenceType, RenewalRecord, SavingsEntry, SavingsReason, Space,
};
use crate::engine::action_window::{evaluate, next_due_after_renewal};
use crate::storage::migrations;
use crate::storage::seed::{default_spaces, demo_dataset};

const ITEM_COLUMNS: &str = "id, space_id, title, provider, category, purchase_date, due_date, \
    notice_period_days, return_window_days, warranty_months, recurrence_type, \
    recurrence_interval_days, amount_cents, currency, is_promo_cliff, post_promo_amount_cents, \
    serial_number, customer_code, policy_or_doc_number, provider_phone, provider_email, \
    action_url, notes, tags_json, pack_flags_json, status, snoozed_until, created_at, updated_at";

/// Which items to list.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ItemFilter {
    pub include_resolved: bool,
    pub include_archived: bool,
    pub space_id: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RenewalOutcome {
    pub item: Item,
    pub archived: RenewalRecord,
    /// New price minus the archived cycle's price.
    pub delta_cents: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolveOutcome {
    pub item: Item,
    pub saving: Option<SavingsEntry>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DataSummary {
    pub spaces: usize,
    pub items: usize,
    pub attachments: usize,
    pub renewal_history: usize,
    pub savings: usize,
}

fn now_timestamp() -> String {
    Utc::now().to_rfc3339_opts(SecondsFormat::Secs, true)
}

fn conversion<E: std::error::Error + Send + Sync + 'static>(
    index: usize,
    err: E,
) -> rusqlite::Error {
    rusqlite::Error::FromSqlConversionFailure(index, Type::Text, Box::new(err))
}

fn date_col(row: &Row<'_>, index: usize) -> rusqlite::Result<NaiveDate> {
    let raw: String = row.get(index)?;
    parse_iso_date(&raw).map_err(|e| conversion(index, e))
}

fn opt_date_col(row: &Row<'_>, index: usize) -> rusqlite::Result<Option<NaiveDate>> {
    let raw: Option<String> = row.get(index)?;
    raw.map(|r| parse_iso_date(&r).map_err(|e| conversion(index, e)))
        .transpose()
}

fn json_col<T: serde::de::DeserializeOwned>(row: &Row<'_>, index: usize) -> rusqlite::Result<T> {
    let raw: String = row.get(index)?;
    serde_json::from_str(&raw).map_err(|e| conversion(index, e))
}

fn item_from_row(row: &Row<'_>) -> rusqlite::Result<Item> {
    let category: String = row.get(4)?;
    let recurrence: String = row.get(10)?;
    let status: String = row.get(25)?;
    Ok(Item {
        id: row.get(0)?,
        space_id: row.get(1)?,
        title: row.get(2)?,
        provider: row.get(3)?,
        category: Category::parse(&category).map_err(|e| conversion(4, e))?,
        purchase_date: opt_date_col(row, 5)?,
        due_date: date_col(row, 6)?,
        notice_period_days: row.get(7)?,
        return_window_days: row.get(8)?,
        warranty_months: row.get(9)?,
        recurrence_type: RecurrenceType::parse(&recurrence).map_err(|e| conversion(10, e))?,
        recurrence_interval_days: row.get(11)?,
        amount_cents: row.get(12)?,
        currency: row.get(13)?,
        is_promo_cliff: row.get(14)?,
        post_promo_amount_cents: row.get(15)?,
        serial_number: row.get(16)?,
        customer_code: row.get(17)?,
        policy_or_doc_number: row.get(18)?,
        provider_phone: row.get(19)?,
        provider_email: row.get(20)?,
        action_url: row.get(21)?,
        notes: row.get(22)?,
        tags: json_col::<Vec<String>>(row, 23)?,
        pack_flags: json_col::<Vec<PackFlag>>(row, 24)?,
        status: ItemStatus::parse(&status).map_err(|e| conversion(25, e))?,
        snoozed_until: opt_date_col(row, 26)?,
        created_at: row.get(27)?,
        updated_at: row.get(28)?,
    })
}

fn space_from_row(row: &Row<'_>) -> rusqlite::Result<Space> {
    Ok(Space {
        id: row.get(0)?,
        name: row.get(1)?,
        icon: row.get(2)?,
        accent_hex: row.get(3)?,
        sort_order: row.get(4)?,
        created_at: row.get(5)?,
    })
}

fn attachment_from_row(row: &Row<'_>) -> rusqlite::Result<Attachment> {
    let kind: String = row.get(2)?;
    Ok(Attachment {
        id: row.get(0)?,
        item_id: row.get(1)?,
        attachment_type: AttachmentType::parse(&kind).map_err(|e| conversion(2, e))?,
        local_path: row.get(3)?,
        enhanced_path: row.get(4)?,
        label: row.get(5)?,
        file_size_bytes: row.get(6)?,
        created_at: row.get(7)?,
    })
}

fn history_from_row(row: &Row<'_>) -> rusqlite::Result<RenewalRecord> {
    Ok(RenewalRecord {
        id: row.get(0)?,
        item_id: row.get(1)?,
        cycle_start_date: date_col(row, 2)?,
        cycle_end_date: date_col(row, 3)?,
        amount_paid_cents: row.get(4)?,
        currency: row.get(5)?,
        notes: row.get(6)?,
        attachment_path: row.get(7)?,
        completed_at: row.get(8)?,
    })
}

fn saving_from_row(row: &Row<'_>) -> rusqlite::Result<SavingsEntry> {
    let reason: String = row.get(3)?;
    Ok(SavingsEntry {
        id: row.get(0)?,
        item_id: row.get(1)?,
        title: row.get(2)?,
        reason: SavingsReason::parse(&reason).map_err(|e| conversion(3, e))?,
        saved_amount_cents: row.get(4)?,
        currency: row.get(5)?,
        recorded_at: date_col(row, 6)?,
    })
}

/// The vault: one SQLite connection with migrations applied.
#[derive(Debug)]
pub struct Repository {
    conn: Connection,
}

impl Repository {
    /// Opens (or creates) the database file and migrates it.
    pub fn open(path: impl AsRef<Path>) -> FaroResult<Self> {
        let mut conn = Connection::open(path)?;
        migrations::migrate(&mut conn)?;
        Ok(Self { conn })
    }

    /// Private in-memory vault (tests, benchmarks, demos).
    pub fn open_in_memory() -> FaroResult<Self> {
        let mut conn = Connection::open_in_memory()?;
        migrations::migrate(&mut conn)?;
        Ok(Self { conn })
    }

    pub fn schema_version(&self) -> FaroResult<i64> {
        Ok(self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?)
    }

    pub fn journal_mode(&self) -> FaroResult<String> {
        Ok(self
            .conn
            .query_row("PRAGMA journal_mode", [], |row| row.get(0))?)
    }

    // -- spaces ---------------------------------------------------------------

    pub fn list_spaces(&self) -> FaroResult<Vec<Space>> {
        let mut stmt = self.conn.prepare_cached(
            "SELECT id, name, icon, accent_hex, sort_order, created_at FROM spaces ORDER BY sort_order, id",
        )?;
        let rows = stmt.query_map([], space_from_row)?;
        Ok(rows.collect::<Result<_, _>>()?)
    }

    pub fn create_space(&self, space: &NewSpace) -> FaroResult<Space> {
        if space.name.trim().is_empty() {
            return Err(FaroError::Validation(
                "il nome dello spazio è obbligatorio".into(),
            ));
        }
        let now = now_timestamp();
        self.conn.execute(
            "INSERT INTO spaces (name, icon, accent_hex, sort_order, created_at) VALUES (?1, ?2, ?3, ?4, ?5)",
            params![space.name.trim(), space.icon, space.accent_hex, space.sort_order, now],
        )?;
        let id = self.conn.last_insert_rowid();
        Ok(self.conn.query_row(
            "SELECT id, name, icon, accent_hex, sort_order, created_at FROM spaces WHERE id = ?1",
            [id],
            space_from_row,
        )?)
    }

    /// Creates the default spaces when none exist; returns all spaces.
    pub fn ensure_default_spaces(&self) -> FaroResult<Vec<Space>> {
        let count: i64 = self
            .conn
            .query_row("SELECT COUNT(*) FROM spaces", [], |r| r.get(0))?;
        if count == 0 {
            for space in default_spaces() {
                self.create_space(&space)?;
            }
        }
        self.list_spaces()
    }

    // -- items ----------------------------------------------------------------

    pub fn create_item(&self, draft: &ItemDraft) -> FaroResult<Item> {
        draft.validate()?;
        let now = now_timestamp();
        self.conn.execute(
            "INSERT INTO items (space_id, title, provider, category, purchase_date, due_date, \
             notice_period_days, return_window_days, warranty_months, recurrence_type, \
             recurrence_interval_days, amount_cents, currency, is_promo_cliff, post_promo_amount_cents, \
             serial_number, customer_code, policy_or_doc_number, provider_phone, provider_email, \
             action_url, notes, tags_json, pack_flags_json, status, snoozed_until, created_at, updated_at) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, \
             ?19, ?20, ?21, ?22, ?23, ?24, 'active', NULL, ?25, ?25)",
            params![
                draft.space_id,
                draft.title.trim(),
                draft.provider,
                draft.category.as_str(),
                draft.purchase_date.map(to_iso),
                to_iso(draft.due_date),
                draft.notice_period_days,
                draft.return_window_days,
                draft.warranty_months,
                draft.recurrence_type.as_str(),
                draft.recurrence_interval_days,
                draft.amount_cents,
                draft.currency,
                draft.is_promo_cliff,
                draft.post_promo_amount_cents,
                draft.serial_number,
                draft.customer_code,
                draft.policy_or_doc_number,
                draft.provider_phone,
                draft.provider_email,
                draft.action_url,
                draft.notes,
                serde_json::to_string(&draft.tags)?,
                serde_json::to_string(&draft.pack_flags)?,
                now,
            ],
        )?;
        self.get_item(self.conn.last_insert_rowid())
    }

    pub fn get_item(&self, id: i64) -> FaroResult<Item> {
        let sql = format!("SELECT {ITEM_COLUMNS} FROM items WHERE id = ?1");
        self.conn
            .query_row(&sql, [id], item_from_row)
            .optional()?
            .ok_or(FaroError::NotFound {
                entity: "Elemento",
                id,
            })
    }

    pub fn list_items(&self, filter: ItemFilter) -> FaroResult<Vec<Item>> {
        let sql = format!(
            "SELECT {ITEM_COLUMNS} FROM items \
             WHERE (status = 'active' OR (?1 AND status = 'resolved') OR (?2 AND status = 'archived')) \
             AND (?3 IS NULL OR space_id = ?3) ORDER BY due_date, id"
        );
        let mut stmt = self.conn.prepare_cached(&sql)?;
        let rows = stmt.query_map(
            params![
                filter.include_resolved,
                filter.include_archived,
                filter.space_id
            ],
            item_from_row,
        )?;
        Ok(rows.collect::<Result<_, _>>()?)
    }

    pub fn update_item(&self, id: i64, draft: &ItemDraft) -> FaroResult<Item> {
        draft.validate()?;
        let changed = self.conn.execute(
            "UPDATE items SET space_id = ?2, title = ?3, provider = ?4, category = ?5, purchase_date = ?6, \
             due_date = ?7, notice_period_days = ?8, return_window_days = ?9, warranty_months = ?10, \
             recurrence_type = ?11, recurrence_interval_days = ?12, amount_cents = ?13, currency = ?14, \
             is_promo_cliff = ?15, post_promo_amount_cents = ?16, serial_number = ?17, customer_code = ?18, \
             policy_or_doc_number = ?19, provider_phone = ?20, provider_email = ?21, action_url = ?22, \
             notes = ?23, tags_json = ?24, pack_flags_json = ?25, updated_at = ?26 WHERE id = ?1",
            params![
                id,
                draft.space_id,
                draft.title.trim(),
                draft.provider,
                draft.category.as_str(),
                draft.purchase_date.map(to_iso),
                to_iso(draft.due_date),
                draft.notice_period_days,
                draft.return_window_days,
                draft.warranty_months,
                draft.recurrence_type.as_str(),
                draft.recurrence_interval_days,
                draft.amount_cents,
                draft.currency,
                draft.is_promo_cliff,
                draft.post_promo_amount_cents,
                draft.serial_number,
                draft.customer_code,
                draft.policy_or_doc_number,
                draft.provider_phone,
                draft.provider_email,
                draft.action_url,
                draft.notes,
                serde_json::to_string(&draft.tags)?,
                serde_json::to_string(&draft.pack_flags)?,
                now_timestamp(),
            ],
        )?;
        if changed == 0 {
            return Err(FaroError::NotFound {
                entity: "Elemento",
                id,
            });
        }
        self.get_item(id)
    }

    pub fn delete_item(&self, id: i64) -> FaroResult<()> {
        let changed = self.conn.execute("DELETE FROM items WHERE id = ?1", [id])?;
        if changed == 0 {
            return Err(FaroError::NotFound {
                entity: "Elemento",
                id,
            });
        }
        Ok(())
    }

    pub fn set_status(&self, id: i64, status: ItemStatus) -> FaroResult<Item> {
        let changed = self.conn.execute(
            "UPDATE items SET status = ?2, snoozed_until = NULL, updated_at = ?3 WHERE id = ?1",
            params![id, status.as_str(), now_timestamp()],
        )?;
        if changed == 0 {
            return Err(FaroError::NotFound {
                entity: "Elemento",
                id,
            });
        }
        self.get_item(id)
    }

    /// Snoozes the item by `days`, never beyond its focus deadline.
    pub fn snooze_item(&self, id: i64, days: u32, today: NaiveDate) -> FaroResult<Item> {
        if !(1..=90).contains(&days) {
            return Err(FaroError::Validation("posticipo tra 1 e 90 giorni".into()));
        }
        let item = self.get_item(id)?;
        if !item.is_active() {
            return Err(FaroError::InvalidState(
                "solo gli elementi attivi si possono posticipare".into(),
            ));
        }
        let focus = evaluate(&item, today).focus_date;
        let until = add_days(today, i64::from(days)).min(focus.max(today));
        self.conn.execute(
            "UPDATE items SET snoozed_until = ?2, updated_at = ?3 WHERE id = ?1",
            params![id, to_iso(until), now_timestamp()],
        )?;
        self.get_item(id)
    }

    pub fn clear_snooze(&self, id: i64) -> FaroResult<Item> {
        self.conn.execute(
            "UPDATE items SET snoozed_until = NULL, updated_at = ?2 WHERE id = ?1",
            params![id, now_timestamp()],
        )?;
        self.get_item(id)
    }

    /// Archives the current cycle in the asset timeline and starts the next one.
    pub fn renew_item(
        &mut self,
        id: i64,
        today: NaiveDate,
        new_amount_cents: Option<i64>,
        new_due_date: Option<NaiveDate>,
        notes: Option<String>,
    ) -> FaroResult<RenewalOutcome> {
        let item = self.get_item(id)?;
        if !item.is_active() {
            return Err(FaroError::InvalidState("l'elemento non è attivo".into()));
        }
        let next_due = match new_due_date {
            Some(due) if due <= item.due_date => {
                return Err(FaroError::Validation(
                    "la nuova scadenza deve seguire quella attuale".into(),
                ));
            }
            Some(due) => due,
            None => next_due_after_renewal(&item, today).ok_or_else(|| {
                FaroError::Validation("elemento non ricorrente: indica la nuova scadenza".into())
            })?,
        };
        if new_amount_cents.is_some_and(|a| a < 0) {
            return Err(FaroError::Validation("importo non valido".into()));
        }
        let cycle_start = step_recurrence(
            item.due_date,
            item.recurrence_type,
            item.recurrence_interval_days,
            -1,
        )
        .or(item.purchase_date)
        .or_else(|| {
            item.created_at
                .get(..10)
                .and_then(|d| parse_iso_date(d).ok())
        })
        .unwrap_or(item.due_date)
        .min(item.due_date);
        let next_amount = new_amount_cents.or(if item.is_promo_cliff {
            item.post_promo_amount_cents
        } else {
            item.amount_cents
        });
        let now = now_timestamp();
        let tx = self.conn.transaction()?;
        tx.execute(
            "INSERT INTO renewal_history (item_id, cycle_start_date, cycle_end_date, amount_paid_cents, currency, notes, attachment_path, completed_at) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, NULL, ?7)",
            params![id, to_iso(cycle_start), to_iso(item.due_date), item.amount_cents, item.currency, notes, now],
        )?;
        let record_id = tx.last_insert_rowid();
        tx.execute(
            "UPDATE items SET due_date = ?2, amount_cents = ?3, is_promo_cliff = 0, post_promo_amount_cents = NULL, \
             snoozed_until = NULL, updated_at = ?4 WHERE id = ?1",
            params![id, to_iso(next_due), next_amount, now],
        )?;
        tx.commit()?;
        let archived = self.conn.query_row(
            "SELECT id, item_id, cycle_start_date, cycle_end_date, amount_paid_cents, currency, notes, attachment_path, completed_at \
             FROM renewal_history WHERE id = ?1",
            [record_id],
            history_from_row,
        )?;
        let delta = next_amount
            .zip(archived.amount_paid_cents)
            .map(|(n, a)| n - a);
        Ok(RenewalOutcome {
            item: self.get_item(id)?,
            archived,
            delta_cents: delta,
        })
    }

    /// Marks the item as resolved, optionally recording the money it saved.
    pub fn resolve_item(
        &mut self,
        id: i64,
        saving: Option<NewSaving>,
        today: NaiveDate,
    ) -> FaroResult<ResolveOutcome> {
        let item = self.get_item(id)?;
        if !item.is_active() {
            return Err(FaroError::InvalidState("l'elemento è già chiuso".into()));
        }
        let tx = self.conn.transaction()?;
        tx.execute(
            "UPDATE items SET status = 'resolved', snoozed_until = NULL, updated_at = ?2 WHERE id = ?1",
            params![id, now_timestamp()],
        )?;
        let mut saving_id = None;
        if let Some(new) = saving.as_ref() {
            if new.saved_amount_cents < 0 {
                return Err(FaroError::Validation(
                    "il risparmio non può essere negativo".into(),
                ));
            }
            tx.execute(
                "INSERT INTO savings_ledger (item_id, title, reason, saved_amount_cents, currency, recorded_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![Some(id), new.title, new.reason.as_str(), new.saved_amount_cents, new.currency, to_iso(today)],
            )?;
            saving_id = Some(tx.last_insert_rowid());
        }
        tx.commit()?;
        let saving = match saving_id {
            Some(sid) => Some(self.get_saving(sid)?),
            None => None,
        };
        Ok(ResolveOutcome {
            item: self.get_item(id)?,
            saving,
        })
    }

    // -- attachments ----------------------------------------------------------

    pub fn add_attachment(&self, new: &NewAttachment) -> FaroResult<Attachment> {
        if new.local_path.trim().is_empty() {
            return Err(FaroError::Validation("percorso allegato mancante".into()));
        }
        self.get_item(new.item_id)?;
        self.conn.execute(
            "INSERT INTO attachments (item_id, attachment_type, local_path, enhanced_path, label, file_size_bytes, created_at) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![
                new.item_id,
                new.attachment_type.as_str(),
                new.local_path,
                new.enhanced_path,
                new.label,
                new.file_size_bytes.max(0),
                now_timestamp()
            ],
        )?;
        let id = self.conn.last_insert_rowid();
        Ok(self.conn.query_row(
            "SELECT id, item_id, attachment_type, local_path, enhanced_path, label, file_size_bytes, created_at FROM attachments WHERE id = ?1",
            [id],
            attachment_from_row,
        )?)
    }

    pub fn list_attachments(&self, item_id: i64) -> FaroResult<Vec<Attachment>> {
        let mut stmt = self.conn.prepare_cached(
            "SELECT id, item_id, attachment_type, local_path, enhanced_path, label, file_size_bytes, created_at \
             FROM attachments WHERE item_id = ?1 ORDER BY created_at, id",
        )?;
        let rows = stmt.query_map([item_id], attachment_from_row)?;
        Ok(rows.collect::<Result<_, _>>()?)
    }

    pub fn delete_attachment(&self, id: i64) -> FaroResult<()> {
        let changed = self
            .conn
            .execute("DELETE FROM attachments WHERE id = ?1", [id])?;
        if changed == 0 {
            return Err(FaroError::NotFound {
                entity: "Allegato",
                id,
            });
        }
        Ok(())
    }

    // -- history ----------------------------------------------------------------

    pub fn add_history(&self, record: &NewRenewalRecord) -> FaroResult<RenewalRecord> {
        if record.cycle_end_date < record.cycle_start_date {
            return Err(FaroError::Validation("ciclo con date invertite".into()));
        }
        self.conn.execute(
            "INSERT INTO renewal_history (item_id, cycle_start_date, cycle_end_date, amount_paid_cents, currency, notes, attachment_path, completed_at) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            params![
                record.item_id,
                to_iso(record.cycle_start_date),
                to_iso(record.cycle_end_date),
                record.amount_paid_cents,
                record.currency,
                record.notes,
                record.attachment_path,
                now_timestamp()
            ],
        )?;
        let id = self.conn.last_insert_rowid();
        Ok(self.conn.query_row(
            "SELECT id, item_id, cycle_start_date, cycle_end_date, amount_paid_cents, currency, notes, attachment_path, completed_at \
             FROM renewal_history WHERE id = ?1",
            [id],
            history_from_row,
        )?)
    }

    pub fn list_history(&self, item_id: i64) -> FaroResult<Vec<RenewalRecord>> {
        let mut stmt = self.conn.prepare_cached(
            "SELECT id, item_id, cycle_start_date, cycle_end_date, amount_paid_cents, currency, notes, attachment_path, completed_at \
             FROM renewal_history WHERE item_id = ?1 ORDER BY cycle_start_date, id",
        )?;
        let rows = stmt.query_map([item_id], history_from_row)?;
        Ok(rows.collect::<Result<_, _>>()?)
    }

    // -- savings ----------------------------------------------------------------

    fn get_saving(&self, id: i64) -> FaroResult<SavingsEntry> {
        Ok(self.conn.query_row(
            "SELECT id, item_id, title, reason, saved_amount_cents, currency, recorded_at FROM savings_ledger WHERE id = ?1",
            [id],
            saving_from_row,
        )?)
    }

    pub fn record_saving(&self, new: &NewSaving, today: NaiveDate) -> FaroResult<SavingsEntry> {
        if new.saved_amount_cents < 0 {
            return Err(FaroError::Validation(
                "il risparmio non può essere negativo".into(),
            ));
        }
        self.conn.execute(
            "INSERT INTO savings_ledger (item_id, title, reason, saved_amount_cents, currency, recorded_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            params![new.item_id, new.title, new.reason.as_str(), new.saved_amount_cents, new.currency, to_iso(today)],
        )?;
        self.get_saving(self.conn.last_insert_rowid())
    }

    pub fn list_savings(&self) -> FaroResult<Vec<SavingsEntry>> {
        let mut stmt = self.conn.prepare_cached(
            "SELECT id, item_id, title, reason, saved_amount_cents, currency, recorded_at FROM savings_ledger ORDER BY recorded_at DESC, id DESC",
        )?;
        let rows = stmt.query_map([], saving_from_row)?;
        Ok(rows.collect::<Result<_, _>>()?)
    }

    // -- preferences ------------------------------------------------------------

    fn preference_pairs(&self) -> FaroResult<BTreeMap<String, serde_json::Value>> {
        let mut stmt = self
            .conn
            .prepare_cached("SELECT key, value_json FROM app_preferences ORDER BY key")?;
        let rows = stmt.query_map([], |row| {
            Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
        })?;
        let mut map = BTreeMap::new();
        for row in rows {
            let (key, raw) = row?;
            if let Ok(value) = serde_json::from_str(&raw) {
                map.insert(key, value);
            }
        }
        Ok(map)
    }

    pub fn preferences(&self) -> FaroResult<Preferences> {
        Ok(Preferences::from_pairs(&self.preference_pairs()?))
    }

    pub fn set_preference(&self, key: &str, value: serde_json::Value) -> FaroResult<Preferences> {
        Preferences::validate_pair(key, &value)?;
        self.conn.execute(
            "INSERT INTO app_preferences (key, value_json) VALUES (?1, ?2) \
             ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json",
            params![key, serde_json::to_string(&value)?],
        )?;
        self.preferences()
    }

    // -- backup -------------------------------------------------------------------

    pub fn summary(&self) -> FaroResult<DataSummary> {
        let count = |table: &str| -> FaroResult<usize> {
            let n: i64 =
                self.conn
                    .query_row(&format!("SELECT COUNT(*) FROM {table}"), [], |r| r.get(0))?;
            Ok(n as usize)
        };
        Ok(DataSummary {
            spaces: count("spaces")?,
            items: count("items")?,
            attachments: count("attachments")?,
            renewal_history: count("renewal_history")?,
            savings: count("savings_ledger")?,
        })
    }

    /// Serializes the whole vault into a versioned backup.
    pub fn export_backup(&self) -> FaroResult<FaroBackupV1> {
        let filter = ItemFilter {
            include_resolved: true,
            include_archived: true,
            space_id: None,
        };
        let items = self.list_items(filter)?;
        let mut attachments = Vec::new();
        let mut history = Vec::new();
        for item in &items {
            attachments.extend(self.list_attachments(item.id)?);
            history.extend(self.list_history(item.id)?);
        }
        Ok(FaroBackupV1 {
            format: FaroBackupV1::FORMAT.to_owned(),
            version: FaroBackupV1::VERSION,
            engine_version: crate::ENGINE_VERSION.to_owned(),
            exported_at: now_timestamp(),
            spaces: self.list_spaces()?,
            items,
            attachments,
            renewal_history: history,
            savings_ledger: self.list_savings()?,
            preferences: self.preference_pairs()?,
        })
    }

    /// Replaces the whole vault with `backup`, atomically.
    pub fn import_backup(&mut self, backup: &FaroBackupV1) -> FaroResult<DataSummary> {
        backup.check_header()?;
        for item in &backup.items {
            item.to_draft().validate()?;
        }
        let tx = self.conn.transaction()?;
        tx.execute_batch(
            "DELETE FROM attachments; DELETE FROM renewal_history; DELETE FROM savings_ledger; \
             DELETE FROM items; DELETE FROM spaces; DELETE FROM app_preferences;",
        )?;
        for s in &backup.spaces {
            tx.execute(
                "INSERT INTO spaces (id, name, icon, accent_hex, sort_order, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![s.id, s.name, s.icon, s.accent_hex, s.sort_order, s.created_at],
            )?;
        }
        for i in &backup.items {
            tx.execute(
                &format!(
                    "INSERT INTO items ({ITEM_COLUMNS}) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, \
                     ?16, ?17, ?18, ?19, ?20, ?21, ?22, ?23, ?24, ?25, ?26, ?27, ?28, ?29)"
                ),
                params![
                    i.id,
                    i.space_id,
                    i.title,
                    i.provider,
                    i.category.as_str(),
                    i.purchase_date.map(to_iso),
                    to_iso(i.due_date),
                    i.notice_period_days,
                    i.return_window_days,
                    i.warranty_months,
                    i.recurrence_type.as_str(),
                    i.recurrence_interval_days,
                    i.amount_cents,
                    i.currency,
                    i.is_promo_cliff,
                    i.post_promo_amount_cents,
                    i.serial_number,
                    i.customer_code,
                    i.policy_or_doc_number,
                    i.provider_phone,
                    i.provider_email,
                    i.action_url,
                    i.notes,
                    serde_json::to_string(&i.tags)?,
                    serde_json::to_string(&i.pack_flags)?,
                    i.status.as_str(),
                    i.snoozed_until.map(to_iso),
                    i.created_at,
                    i.updated_at,
                ],
            )?;
        }
        for a in &backup.attachments {
            tx.execute(
                "INSERT INTO attachments (id, item_id, attachment_type, local_path, enhanced_path, label, file_size_bytes, created_at) \
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                params![a.id, a.item_id, a.attachment_type.as_str(), a.local_path, a.enhanced_path, a.label, a.file_size_bytes, a.created_at],
            )?;
        }
        for h in &backup.renewal_history {
            tx.execute(
                "INSERT INTO renewal_history (id, item_id, cycle_start_date, cycle_end_date, amount_paid_cents, currency, notes, attachment_path, completed_at) \
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                params![h.id, h.item_id, to_iso(h.cycle_start_date), to_iso(h.cycle_end_date), h.amount_paid_cents, h.currency, h.notes, h.attachment_path, h.completed_at],
            )?;
        }
        for s in &backup.savings_ledger {
            tx.execute(
                "INSERT INTO savings_ledger (id, item_id, title, reason, saved_amount_cents, currency, recorded_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
                params![s.id, s.item_id, s.title, s.reason.as_str(), s.saved_amount_cents, s.currency, to_iso(s.recorded_at)],
            )?;
        }
        for (key, value) in &backup.preferences {
            if Preferences::validate_pair(key, value).is_ok() {
                tx.execute(
                    "INSERT INTO app_preferences (key, value_json) VALUES (?1, ?2)",
                    params![key, serde_json::to_string(value)?],
                )?;
            }
        }
        tx.commit()?;
        self.summary()
    }

    // -- demo -----------------------------------------------------------------

    /// Deletes every item, history entry, attachment record and saving; keeps
    /// preferences and recreates the default (empty) spaces.
    pub fn clear_all(&mut self) -> FaroResult<DataSummary> {
        let tx = self.conn.transaction()?;
        tx.execute_batch(
            "DELETE FROM attachments; DELETE FROM renewal_history; DELETE FROM savings_ledger; \
             DELETE FROM items; DELETE FROM spaces;",
        )?;
        tx.commit()?;
        self.ensure_default_spaces()?;
        self.summary()
    }

    /// Replaces all data with the 12-item Italian demo dataset.
    pub fn reset_demo(&mut self, today: NaiveDate) -> FaroResult<DataSummary> {
        let dataset = demo_dataset(today);
        let now = now_timestamp();
        let tx = self.conn.transaction()?;
        tx.execute_batch(
            "DELETE FROM attachments; DELETE FROM renewal_history; DELETE FROM savings_ledger; \
             DELETE FROM items; DELETE FROM spaces;",
        )?;
        let mut space_ids = Vec::with_capacity(dataset.spaces.len());
        for space in &dataset.spaces {
            tx.execute(
                "INSERT INTO spaces (name, icon, accent_hex, sort_order, created_at) VALUES (?1, ?2, ?3, ?4, ?5)",
                params![space.name, space.icon, space.accent_hex, space.sort_order, now],
            )?;
            space_ids.push(tx.last_insert_rowid());
        }
        let mut item_ids = Vec::with_capacity(dataset.items.len());
        for demo in &dataset.items {
            let d = &demo.draft;
            d.validate()?;
            tx.execute(
                "INSERT INTO items (space_id, title, provider, category, purchase_date, due_date, notice_period_days, \
                 return_window_days, warranty_months, recurrence_type, recurrence_interval_days, amount_cents, currency, \
                 is_promo_cliff, post_promo_amount_cents, serial_number, customer_code, policy_or_doc_number, provider_phone, \
                 provider_email, action_url, notes, tags_json, pack_flags_json, status, snoozed_until, created_at, updated_at) \
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19, ?20, ?21, ?22, \
                 ?23, ?24, 'active', NULL, ?25, ?25)",
                params![
                    space_ids[demo.space_index],
                    d.title,
                    d.provider,
                    d.category.as_str(),
                    d.purchase_date.map(to_iso),
                    to_iso(d.due_date),
                    d.notice_period_days,
                    d.return_window_days,
                    d.warranty_months,
                    d.recurrence_type.as_str(),
                    d.recurrence_interval_days,
                    d.amount_cents,
                    d.currency,
                    d.is_promo_cliff,
                    d.post_promo_amount_cents,
                    d.serial_number,
                    d.customer_code,
                    d.policy_or_doc_number,
                    d.provider_phone,
                    d.provider_email,
                    d.action_url,
                    d.notes,
                    serde_json::to_string(&d.tags)?,
                    serde_json::to_string(&d.pack_flags)?,
                    now,
                ],
            )?;
            item_ids.push(tx.last_insert_rowid());
        }
        for h in &dataset.history {
            tx.execute(
                "INSERT INTO renewal_history (item_id, cycle_start_date, cycle_end_date, amount_paid_cents, currency, notes, attachment_path, completed_at) \
                 VALUES (?1, ?2, ?3, ?4, 'EUR', ?5, NULL, ?6)",
                params![item_ids[h.item_index], to_iso(h.cycle_start), to_iso(h.cycle_end), h.amount_paid_cents, h.notes, format!("{}T09:00:00Z", to_iso(h.cycle_end))],
            )?;
        }
        for s in &dataset.savings {
            tx.execute(
                "INSERT INTO savings_ledger (item_id, title, reason, saved_amount_cents, currency, recorded_at) VALUES (?1, ?2, ?3, ?4, 'EUR', ?5)",
                params![s.item_index.map(|i| item_ids[i]), s.title, s.reason.as_str(), s.saved_amount_cents, to_iso(s.recorded_at)],
            )?;
        }
        tx.commit()?;
        self.summary()
    }

    /// Seeds the demo only on a brand-new vault. Returns true when seeded.
    pub fn seed_demo_if_empty(&mut self, today: NaiveDate) -> FaroResult<bool> {
        let summary = self.summary()?;
        if summary.items == 0 && summary.spaces == 0 {
            self.reset_demo(today)?;
            return Ok(true);
        }
        Ok(false)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn d(y: i32, m: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, day).expect("date")
    }

    #[test]
    fn schema_and_pragmas() {
        let dir = tempfile::tempdir().expect("tempdir");
        let repo = Repository::open(dir.path().join("faro.db")).expect("open");
        assert_eq!(
            repo.schema_version().expect("version"),
            migrations::latest_version()
        );
        assert_eq!(repo.journal_mode().expect("mode"), "wal");
        // Re-opening applies no migration twice.
        drop(repo);
        let again = Repository::open(dir.path().join("faro.db")).expect("reopen");
        assert_eq!(again.schema_version().expect("version"), 1);
    }

    #[test]
    fn item_crud_roundtrip() {
        let repo = Repository::open_in_memory().expect("repo");
        let spaces = repo.ensure_default_spaces().expect("spaces");
        let mut draft = ItemDraft::new(
            spaces[1].id,
            "Fibra Fastweb",
            Category::ContractPromo,
            d(2027, 1, 2),
        );
        draft.amount_cents = Some(2_490);
        draft.post_promo_amount_cents = Some(3_990);
        draft.is_promo_cliff = true;
        draft.recurrence_type = RecurrenceType::Monthly;
        draft.tags = vec!["casa".into()];
        draft.pack_flags = vec![PackFlag::Emergency];
        let created = repo.create_item(&draft).expect("create");
        assert_eq!(created.to_draft(), draft);
        let fetched = repo.get_item(created.id).expect("get");
        assert_eq!(fetched, created);
        draft.title = "Fibra Fastweb Casa".into();
        let updated = repo.update_item(created.id, &draft).expect("update");
        assert_eq!(updated.title, "Fibra Fastweb Casa");
        assert_eq!(
            repo.list_items(ItemFilter::default()).expect("list").len(),
            1
        );
        repo.delete_item(created.id).expect("delete");
        assert!(matches!(
            repo.get_item(created.id),
            Err(FaroError::NotFound { .. })
        ));
        assert!(repo.delete_item(created.id).is_err());
    }

    #[test]
    fn constraints_and_foreign_keys_are_enforced() {
        let repo = Repository::open_in_memory().expect("repo");
        let draft = ItemDraft::new(999, "Orfano", Category::Custom, d(2027, 1, 1));
        assert!(matches!(
            repo.create_item(&draft),
            Err(FaroError::Database(_))
        ));
        let mut invalid = ItemDraft::new(1, " ", Category::Custom, d(2027, 1, 1));
        invalid.title = " ".into();
        assert!(matches!(
            repo.create_item(&invalid),
            Err(FaroError::Validation(_))
        ));
    }

    #[test]
    fn renewal_archives_cycle_and_advances_due() {
        let mut repo = Repository::open_in_memory().expect("repo");
        let spaces = repo.ensure_default_spaces().expect("spaces");
        let mut draft = ItemDraft::new(
            spaces[2].id,
            "RCA Auto",
            Category::VehicleAsset,
            d(2027, 1, 7),
        );
        draft.amount_cents = Some(54_800);
        draft.recurrence_type = RecurrenceType::Annual;
        let item = repo.create_item(&draft).expect("create");
        let outcome = repo
            .renew_item(
                item.id,
                d(2027, 1, 5),
                Some(51_000),
                None,
                Some("Rinnovo online".into()),
            )
            .expect("renew");
        assert_eq!(outcome.item.due_date, d(2028, 1, 7));
        assert_eq!(outcome.item.amount_cents, Some(51_000));
        assert_eq!(outcome.archived.cycle_start_date, d(2026, 1, 7));
        assert_eq!(outcome.archived.cycle_end_date, d(2027, 1, 7));
        assert_eq!(outcome.archived.amount_paid_cents, Some(54_800));
        assert_eq!(outcome.delta_cents, Some(-3_800));
        assert_eq!(repo.list_history(item.id).expect("history").len(), 1);

        let mut doc = ItemDraft::new(
            spaces[0].id,
            "Passaporto",
            Category::IdentityDocument,
            d(2027, 8, 18),
        );
        doc.notice_period_days = 180;
        let passport = repo.create_item(&doc).expect("passport");
        assert!(matches!(
            repo.renew_item(passport.id, d(2027, 3, 1), None, None, None),
            Err(FaroError::Validation(_))
        ));
        let renewed = repo
            .renew_item(passport.id, d(2027, 3, 1), None, Some(d(2037, 3, 1)), None)
            .expect("renew with explicit due");
        assert_eq!(renewed.item.due_date, d(2037, 3, 1));
    }

    #[test]
    fn promo_renewal_switches_to_post_promo_price() {
        let mut repo = Repository::open_in_memory().expect("repo");
        let spaces = repo.ensure_default_spaces().expect("spaces");
        let mut draft = ItemDraft::new(
            spaces[1].id,
            "Fibra",
            Category::ContractPromo,
            d(2027, 1, 2),
        );
        draft.amount_cents = Some(2_490);
        draft.post_promo_amount_cents = Some(3_990);
        draft.is_promo_cliff = true;
        draft.recurrence_type = RecurrenceType::Monthly;
        let item = repo.create_item(&draft).expect("create");
        let outcome = repo
            .renew_item(item.id, d(2026, 12, 30), None, None, None)
            .expect("renew");
        assert_eq!(outcome.item.amount_cents, Some(3_990));
        assert!(!outcome.item.is_promo_cliff);
        assert_eq!(outcome.item.due_date, d(2027, 2, 2));
    }

    #[test]
    fn resolve_records_saving_and_snooze_is_clamped() {
        let mut repo = Repository::open_in_memory().expect("repo");
        let spaces = repo.ensure_default_spaces().expect("spaces");
        let draft = ItemDraft::new(
            spaces[4].id,
            "Prova",
            Category::SubscriptionTrial,
            d(2026, 12, 14),
        );
        let item = repo.create_item(&draft).expect("create");
        let snoozed = repo
            .snooze_item(item.id, 7, d(2026, 12, 12))
            .expect("snooze");
        assert_eq!(snoozed.snoozed_until, Some(d(2026, 12, 14)));
        assert!(repo.snooze_item(item.id, 0, d(2026, 12, 12)).is_err());
        let saving = NewSaving {
            item_id: Some(item.id),
            title: "Prova disdetta".into(),
            reason: SavingsReason::TrialCancelled,
            saved_amount_cents: 29_508,
            currency: "EUR".into(),
        };
        let outcome = repo
            .resolve_item(item.id, Some(saving), d(2026, 12, 12))
            .expect("resolve");
        assert_eq!(outcome.item.status, ItemStatus::Resolved);
        assert_eq!(outcome.item.snoozed_until, None);
        assert_eq!(outcome.saving.expect("saving").saved_amount_cents, 29_508);
        assert!(repo.resolve_item(item.id, None, d(2026, 12, 12)).is_err());
        assert!(
            repo.list_items(ItemFilter::default())
                .expect("list")
                .is_empty()
        );
        let all = repo
            .list_items(ItemFilter {
                include_resolved: true,
                ..ItemFilter::default()
            })
            .expect("list");
        assert_eq!(all.len(), 1);
    }

    #[test]
    fn attachments_cascade_with_items() {
        let repo = Repository::open_in_memory().expect("repo");
        let spaces = repo.ensure_default_spaces().expect("spaces");
        let item = repo
            .create_item(&ItemDraft::new(
                spaces[3].id,
                "Cuffie",
                Category::WarrantyReturn,
                d(2028, 12, 7),
            ))
            .expect("create");
        let att = repo
            .add_attachment(&NewAttachment {
                item_id: item.id,
                attachment_type: AttachmentType::ReceiptScan,
                local_path: "/data/receipts/1.jpg".into(),
                enhanced_path: Some("/data/receipts/1-enhanced.png".into()),
                label: Some("Scontrino".into()),
                file_size_bytes: 120_000,
            })
            .expect("attach");
        assert_eq!(repo.list_attachments(item.id).expect("list"), vec![att]);
        repo.delete_item(item.id).expect("delete");
        assert_eq!(repo.summary().expect("summary").attachments, 0);
    }

    #[test]
    fn preferences_are_typed_and_validated() {
        let repo = Repository::open_in_memory().expect("repo");
        assert_eq!(repo.preferences().expect("prefs"), Preferences::default());
        let prefs = repo
            .set_preference("theme", serde_json::json!("light"))
            .expect("set");
        assert_eq!(prefs.theme, "light");
        let prefs = repo
            .set_preference("reduceMotion", serde_json::json!(true))
            .expect("set");
        assert!(prefs.reduce_motion);
        assert!(repo.set_preference("theme", serde_json::json!(42)).is_err());
        assert!(repo.set_preference("evil", serde_json::json!(1)).is_err());
    }

    #[test]
    fn demo_seed_backup_and_restore() {
        let mut repo = Repository::open_in_memory().expect("repo");
        assert!(repo.seed_demo_if_empty(d(2026, 12, 12)).expect("seed"));
        assert!(
            !repo
                .seed_demo_if_empty(d(2026, 12, 12))
                .expect("seed again")
        );
        let summary = repo.summary().expect("summary");
        assert_eq!(summary.items, 12);
        assert_eq!(summary.spaces, 6);
        assert_eq!(summary.renewal_history, 3);
        assert_eq!(summary.savings, 4);
        repo.set_preference("theme", serde_json::json!("system"))
            .expect("pref");

        let backup = repo.export_backup().expect("export");
        let mut other = Repository::open_in_memory().expect("other");
        let restored = other.import_backup(&backup).expect("import");
        assert_eq!(restored, summary);
        let again = other.export_backup().expect("re-export");
        assert_eq!(again.items, backup.items);
        assert_eq!(again.renewal_history, backup.renewal_history);
        assert_eq!(again.savings_ledger, backup.savings_ledger);
        assert_eq!(other.preferences().expect("prefs").theme, "system");

        let cleared = repo.clear_all().expect("clear");
        assert_eq!(cleared.items, 0);
        assert_eq!(cleared.spaces, 6);
        assert_eq!(repo.preferences().expect("prefs").theme, "system");
    }

    #[test]
    fn failed_import_rolls_back() {
        let mut repo = Repository::open_in_memory().expect("repo");
        repo.reset_demo(d(2026, 12, 12)).expect("seed");
        let mut backup = repo.export_backup().expect("export");
        backup.spaces.clear(); // items now reference missing spaces → FK violation
        assert!(repo.import_backup(&backup).is_err());
        assert_eq!(
            repo.summary().expect("summary").items,
            12,
            "transaction rolled back"
        );
    }
}
