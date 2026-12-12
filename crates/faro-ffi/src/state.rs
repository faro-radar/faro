//! Process-wide engine state: one SQLite vault, the current day and the
//! reactive stream sinks. All access goes through a mutex; FRB runs async
//! API calls on its worker pool, never on the Dart UI thread.

use std::sync::Mutex;

use anyhow::anyhow;
use chrono::NaiveDate;
use faro_core::storage::repository::Repository;

use crate::api::types::{HorizonSnapshot, PulseSnapshot};
use crate::convert;
use crate::frb_generated::StreamSink;

pub struct Engine {
    pub repo: Repository,
    pub today: NaiveDate,
    pub horizon_sinks: Vec<(u32, StreamSink<HorizonSnapshot>)>,
    pub pulse_sinks: Vec<StreamSink<PulseSnapshot>>,
}

impl Engine {
    /// Pushes fresh snapshots to every live subscriber, dropping closed ones.
    pub fn broadcast(&mut self) {
        let mut horizon_sinks = std::mem::take(&mut self.horizon_sinks);
        horizon_sinks.retain(
            |(days, sink)| match convert::horizon_snapshot(self, *days) {
                Ok(snapshot) => sink.add(snapshot).is_ok(),
                Err(_) => true,
            },
        );
        self.horizon_sinks = horizon_sinks;
        if !self.pulse_sinks.is_empty() {
            if let Ok(snapshot) = convert::pulse_snapshot(self) {
                let mut pulse_sinks = std::mem::take(&mut self.pulse_sinks);
                pulse_sinks.retain(|sink| sink.add(snapshot.clone()).is_ok());
                self.pulse_sinks = pulse_sinks;
            }
        }
    }
}

static ENGINE: Mutex<Option<Engine>> = Mutex::new(None);

pub fn install(engine: Engine) -> anyhow::Result<()> {
    let mut guard = ENGINE
        .lock()
        .map_err(|_| anyhow!("stato del motore non disponibile"))?;
    *guard = Some(engine);
    Ok(())
}

/// Runs `f` with exclusive access to the initialized engine.
pub fn with_engine<T>(f: impl FnOnce(&mut Engine) -> anyhow::Result<T>) -> anyhow::Result<T> {
    let mut guard = ENGINE
        .lock()
        .map_err(|_| anyhow!("stato del motore non disponibile"))?;
    let engine = guard
        .as_mut()
        .ok_or_else(|| anyhow!("motore FARO non inizializzato: chiama initEngine()"))?;
    f(engine)
}

/// Like [`with_engine`] but notifies subscribers after a successful mutation.
pub fn mutate<T>(f: impl FnOnce(&mut Engine) -> anyhow::Result<T>) -> anyhow::Result<T> {
    with_engine(|engine| {
        let result = f(engine)?;
        engine.broadcast();
        Ok(result)
    })
}
