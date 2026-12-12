//! Versioned SQLite schema (`PRAGMA user_version`), applied transactionally.

use rusqlite::Connection;

use crate::domain::FaroResult;

/// Ordered migrations; index + 1 is the schema version they produce.
pub const MIGRATIONS: &[&str] = &[
    // v1 — initial schema
    r#"
    CREATE TABLE spaces (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        name        TEXT    NOT NULL CHECK (length(trim(name)) > 0),
        icon        TEXT    NOT NULL,
        accent_hex  TEXT    NOT NULL,
        sort_order  INTEGER NOT NULL DEFAULT 0,
        created_at  TEXT    NOT NULL
    );

    CREATE TABLE items (
        id                       INTEGER PRIMARY KEY AUTOINCREMENT,
        space_id                 INTEGER NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
        title                    TEXT    NOT NULL CHECK (length(trim(title)) > 0),
        provider                 TEXT,
        category                 TEXT    NOT NULL CHECK (category IN (
                                     'identity_document','warranty_return','subscription_trial',
                                     'contract_promo','vehicle_asset','home_maintenance',
                                     'health_recurring','custom')),
        purchase_date            TEXT,
        due_date                 TEXT    NOT NULL,
        notice_period_days       INTEGER NOT NULL DEFAULT 0 CHECK (notice_period_days >= 0),
        return_window_days       INTEGER CHECK (return_window_days IS NULL OR return_window_days >= 0),
        warranty_months          INTEGER CHECK (warranty_months IS NULL OR warranty_months >= 0),
        recurrence_type          TEXT    NOT NULL DEFAULT 'none' CHECK (recurrence_type IN (
                                     'none','monthly','quarterly','semiannual','annual','biennial','custom_days')),
        recurrence_interval_days INTEGER,
        amount_cents             INTEGER CHECK (amount_cents IS NULL OR amount_cents >= 0),
        currency                 TEXT    NOT NULL DEFAULT 'EUR',
        is_promo_cliff           INTEGER NOT NULL DEFAULT 0 CHECK (is_promo_cliff IN (0, 1)),
        post_promo_amount_cents  INTEGER CHECK (post_promo_amount_cents IS NULL OR post_promo_amount_cents >= 0),
        serial_number            TEXT,
        customer_code            TEXT,
        policy_or_doc_number     TEXT,
        provider_phone           TEXT,
        provider_email           TEXT,
        action_url               TEXT,
        notes                    TEXT,
        tags_json                TEXT    NOT NULL DEFAULT '[]',
        pack_flags_json          TEXT    NOT NULL DEFAULT '[]',
        status                   TEXT    NOT NULL DEFAULT 'active' CHECK (status IN ('active','resolved','archived')),
        snoozed_until            TEXT,
        created_at               TEXT    NOT NULL,
        updated_at               TEXT    NOT NULL
    );
    CREATE INDEX idx_items_status_due ON items(status, due_date);
    CREATE INDEX idx_items_space ON items(space_id);

    CREATE TABLE attachments (
        id               INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id          INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE,
        attachment_type  TEXT    NOT NULL CHECK (attachment_type IN ('receipt_scan','document_pdf','photo')),
        local_path       TEXT    NOT NULL,
        enhanced_path    TEXT,
        label            TEXT,
        file_size_bytes  INTEGER NOT NULL DEFAULT 0 CHECK (file_size_bytes >= 0),
        created_at       TEXT    NOT NULL
    );
    CREATE INDEX idx_attachments_item ON attachments(item_id);

    CREATE TABLE renewal_history (
        id                 INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id            INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE,
        cycle_start_date   TEXT    NOT NULL,
        cycle_end_date     TEXT    NOT NULL,
        amount_paid_cents  INTEGER CHECK (amount_paid_cents IS NULL OR amount_paid_cents >= 0),
        currency           TEXT    NOT NULL DEFAULT 'EUR',
        notes              TEXT,
        attachment_path    TEXT,
        completed_at       TEXT    NOT NULL,
        CHECK (cycle_end_date >= cycle_start_date)
    );
    CREATE INDEX idx_history_item ON renewal_history(item_id, cycle_start_date);

    CREATE TABLE savings_ledger (
        id                  INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id             INTEGER REFERENCES items(id) ON DELETE SET NULL,
        title               TEXT    NOT NULL,
        reason              TEXT    NOT NULL CHECK (reason IN (
                                'trial_cancelled','promo_renegotiated','return_completed',
                                'warranty_claimed','subscription_cut')),
        saved_amount_cents  INTEGER NOT NULL CHECK (saved_amount_cents >= 0),
        currency            TEXT    NOT NULL DEFAULT 'EUR',
        recorded_at         TEXT    NOT NULL
    );
    CREATE INDEX idx_savings_recorded ON savings_ledger(recorded_at);

    CREATE TABLE app_preferences (
        key         TEXT PRIMARY KEY,
        value_json  TEXT NOT NULL CHECK (json_valid(value_json))
    );
    "#,
];

/// Current schema version produced by [`MIGRATIONS`].
pub fn latest_version() -> i64 {
    MIGRATIONS.len() as i64
}

/// Configures the connection (WAL, foreign keys) and applies pending migrations.
pub fn migrate(conn: &mut Connection) -> FaroResult<i64> {
    conn.pragma_update(None, "foreign_keys", "ON")?;
    conn.busy_timeout(std::time::Duration::from_secs(5))?;
    // WAL is not available for in-memory databases (SQLite reports "memory").
    let _mode: String = conn.query_row("PRAGMA journal_mode = WAL", [], |row| row.get(0))?;
    conn.pragma_update(None, "synchronous", "NORMAL")?;
    let current: i64 = conn.query_row("PRAGMA user_version", [], |row| row.get(0))?;
    for (index, sql) in MIGRATIONS.iter().enumerate() {
        let version = index as i64 + 1;
        if version <= current {
            continue;
        }
        let tx = conn.transaction()?;
        tx.execute_batch(sql)?;
        tx.pragma_update(None, "user_version", version)?;
        tx.commit()?;
    }
    Ok(latest_version())
}
