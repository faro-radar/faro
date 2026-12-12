//! Pulse: 12-month "Mesi Pesanti" projection, categories and savings.

use crate::api::types::PulseSnapshot;
use crate::convert;
use crate::frb_generated::StreamSink;
use crate::state::with_engine;

pub async fn pulse_overview() -> anyhow::Result<PulseSnapshot> {
    with_engine(|e| Ok(convert::pulse_snapshot(e)?))
}

/// Reactive Pulse: emits now and after every mutation until `unwatch`.
pub fn watch_pulse(subscription_id: u32, sink: StreamSink<PulseSnapshot>) -> anyhow::Result<()> {
    with_engine(|e| {
        let snapshot = convert::pulse_snapshot(e)?;
        sink.add(snapshot)
            .map_err(|_| anyhow::anyhow!("stream chiuso"))?;
        e.pulse_sinks.push((subscription_id, sink));
        Ok(())
    })
}
