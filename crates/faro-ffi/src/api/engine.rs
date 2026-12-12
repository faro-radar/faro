//! Engine lifecycle.

use faro_core::engine::nlp_parser::parse_smart_input;
use faro_core::storage::repository::Repository;

use crate::api::types::EngineInfo;
use crate::convert::parse_date;
use crate::state::{self, Engine};

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Semantic version of the Rust engine.
#[flutter_rust_bridge::frb(sync)]
pub fn engine_version() -> String {
    faro_core::ENGINE_VERSION.to_owned()
}

/// Opens (or creates) the SQLite vault (WAL, foreign keys) at `db_path`
/// (`:memory:` for an ephemeral vault) and seeds the 12 demo items on first run.
pub async fn init_engine(
    db_path: String,
    today_iso: String,
    seed_demo_if_empty: bool,
) -> anyhow::Result<EngineInfo> {
    let today = parse_date(&today_iso)?;
    let mut repo = if db_path == ":memory:" {
        Repository::open_in_memory()?
    } else {
        Repository::open(&db_path)?
    };
    let seeded_demo = if seed_demo_if_empty {
        repo.seed_demo_if_empty(today)?
    } else {
        repo.ensure_default_spaces()?;
        false
    };
    // Builds the parser's rule index now: the first keystroke of Magic Capture
    // is then as fast as the following ones.
    parse_smart_input("fibra", today);
    let info = EngineInfo {
        engine_version: faro_core::ENGINE_VERSION.to_owned(),
        schema_version: repo.schema_version()?,
        journal_mode: repo.journal_mode()?,
        seeded_demo,
        item_count: repo.summary()?.items as u32,
    };
    state::install(Engine {
        repo,
        today,
        horizon_sinks: Vec::new(),
        pulse_sinks: Vec::new(),
    })?;
    Ok(info)
}

/// Moves the engine's notion of "today" (call on app resume / day change).
pub async fn set_today(today_iso: String) -> anyhow::Result<()> {
    let today = parse_date(&today_iso)?;
    state::mutate(|engine| {
        engine.today = today;
        Ok(())
    })
}

/// Closes the reactive streams opened with `subscription_id`.
pub async fn unwatch(subscription_id: u32) -> anyhow::Result<()> {
    state::with_engine(|engine| {
        engine.unwatch(subscription_id);
        Ok(())
    })
}
