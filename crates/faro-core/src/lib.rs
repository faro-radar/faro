//! # faro-core
//!
//! The single source of truth of FARO: a pure-Rust, clock-free engine that turns
//! real-life deadlines (documents, warranties, contracts, subscriptions, vehicles,
//! home maintenance, health) into **Action Windows**.
//!
//! Every engine entry point receives `today` explicitly: the core never reads the
//! system clock for its decisions, which keeps it deterministic, property-testable
//! and identical on iOS/Android (via `faro-ffi`) and in the browser (via `faro-wasm`).
//!
//! Optional features:
//! * `storage` — SQLite persistence (`rusqlite`, bundled, WAL, foreign keys).
//! * `crypto` — Argon2id + AES-256-GCM encrypted vault backups.
//! * `imaging` — thermal receipt enhancement.
//! * `documents` — PDF proofs rendered to images.

pub mod crypto;
pub mod domain;
pub mod engine;
pub mod imaging;
pub mod storage;

pub use domain::*;

/// Semantic version of the engine, surfaced in backups and in the landing page.
pub const ENGINE_VERSION: &str = env!("CARGO_PKG_VERSION");
