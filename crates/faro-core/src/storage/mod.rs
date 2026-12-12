//! Persistence: versioned SQLite schema, typed repository and demo seed.

pub mod seed;

#[cfg(feature = "storage")]
pub mod migrations;
#[cfg(feature = "storage")]
pub mod repository;
