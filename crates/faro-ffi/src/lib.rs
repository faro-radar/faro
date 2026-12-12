//! # faro-ffi
//!
//! Native bridge between the FARO Flutter app and `faro-core`, generated with
//! `flutter_rust_bridge` v2. I/O, SQLite, crypto and image processing run as
//! `async` Rust on FRB's worker pool (never on the Dart UI thread); reactive
//! `Stream`s push fresh Horizon/Pulse snapshots after every mutation; radar
//! nodes and chart series cross the boundary as packed `Float32List`s so the
//! UI animates them at 120 Hz without calling back into Rust per frame.

pub mod api;
mod convert;
#[allow(clippy::all, clippy::pedantic, unused_qualifications)]
mod frb_generated;
mod state;
