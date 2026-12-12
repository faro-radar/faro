use thiserror::Error;

/// Every failure the engine can report. Messages are user-facing (Italian first).
#[derive(Debug, Error)]
pub enum FaroError {
    #[error("data non valida: «{0}» (formato atteso AAAA-MM-GG)")]
    InvalidDate(String),

    #[error("valore non valido per {kind}: «{value}»")]
    InvalidEnum { kind: &'static str, value: String },

    #[error("dati non validi: {0}")]
    Validation(String),

    #[error("{entity} #{id} non trovato")]
    NotFound { entity: &'static str, id: i64 },

    #[error("operazione non consentita: {0}")]
    InvalidState(String),

    #[error("errore di serializzazione: {0}")]
    Serialization(#[from] serde_json::Error),

    #[cfg(feature = "storage")]
    #[error("errore database: {0}")]
    Database(#[from] rusqlite::Error),

    #[error("errore crittografico: {0}")]
    Crypto(String),

    #[error("passphrase errata oppure backup alterato (verifica AEAD fallita)")]
    Decryption,

    #[error("formato backup non supportato: {0}")]
    UnsupportedBackup(String),

    #[error("immagine non elaborabile: {0}")]
    Image(String),
}

/// Convenience alias used across the crate.
pub type FaroResult<T> = Result<T, FaroError>;
