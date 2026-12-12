//! Encrypted vault backups: `Passphrase → Argon2id → AES-256-GCM`.
//!
//! * A fresh 16-byte salt and 12-byte nonce come from the OS CSPRNG (browser
//!   `crypto.getRandomValues` on WASM) for **every** export.
//! * The envelope header (format, cipher, KDF parameters, salt, nonce) is bound
//!   to the ciphertext as AEAD associated data: tampering with any of it makes
//!   decryption fail instead of silently weakening the parameters.
//! * Derived keys and decrypted plaintext live in `Zeroizing` buffers.

use aes_gcm::aead::{Aead, KeyInit, Payload};
use aes_gcm::{Aes256Gcm, Nonce};
use argon2::{Algorithm, Argon2, Params, Version};
use base64::Engine as _;
use base64::engine::general_purpose::STANDARD as B64;
use serde::{Deserialize, Serialize};
use zeroize::Zeroizing;

use crate::domain::{FaroBackupV1, FaroError, FaroResult};

pub const ENVELOPE_FORMAT: &str = "faro-backup-encrypted";
pub const ENVELOPE_VERSION: u32 = 1;
pub const CIPHER_NAME: &str = "aes-256-gcm";
pub const KDF_NAME: &str = "argon2id";
pub const MIN_PASSPHRASE_CHARS: usize = 8;
pub const SALT_LEN: usize = 16;
pub const NONCE_LEN: usize = 12;
pub const KEY_LEN: usize = 32;
pub const TAG_LEN: usize = 16;

/// Argon2id cost parameters.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KdfParams {
    pub memory_kib: u32,
    pub iterations: u32,
    pub parallelism: u32,
}

impl KdfParams {
    /// OWASP Password Storage Cheat Sheet baseline for Argon2id: m = 19 MiB, t = 2, p = 1.
    pub const RECOMMENDED: KdfParams = KdfParams {
        memory_kib: 19_456,
        iterations: 2,
        parallelism: 1,
    };

    /// Rejects parameters that are too weak to be meaningful or large enough to
    /// be used as a denial-of-service vector by a crafted backup file.
    pub fn validate(&self) -> FaroResult<()> {
        if !(1..=4).contains(&self.parallelism) {
            return Err(FaroError::Crypto(
                "parallelismo Argon2 fuori intervallo".into(),
            ));
        }
        if !(1..=10).contains(&self.iterations) {
            return Err(FaroError::Crypto(
                "iterazioni Argon2 fuori intervallo".into(),
            ));
        }
        if self.memory_kib < 8 * self.parallelism || self.memory_kib > 262_144 {
            return Err(FaroError::Crypto("memoria Argon2 fuori intervallo".into()));
        }
        Ok(())
    }
}

/// KDF section of the envelope header.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KdfHeader {
    pub algorithm: String,
    pub version: u32,
    pub memory_kib: u32,
    pub iterations: u32,
    pub parallelism: u32,
    /// Base64 salt.
    pub salt: String,
}

impl KdfHeader {
    fn params(&self) -> KdfParams {
        KdfParams {
            memory_kib: self.memory_kib,
            iterations: self.iterations,
            parallelism: self.parallelism,
        }
    }
}

/// Self-describing encrypted container.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EncryptedEnvelope {
    pub format: String,
    pub version: u32,
    pub cipher: String,
    pub kdf: KdfHeader,
    /// Base64 96-bit nonce.
    pub nonce: String,
    /// Base64 ciphertext with the 128-bit GCM tag appended.
    pub ciphertext: String,
}

/// Derives a 256-bit key with Argon2id (v1.3).
pub fn derive_key(
    passphrase: &str,
    salt: &[u8],
    params: KdfParams,
) -> FaroResult<Zeroizing<[u8; KEY_LEN]>> {
    params.validate()?;
    let argon_params = Params::new(
        params.memory_kib,
        params.iterations,
        params.parallelism,
        Some(KEY_LEN),
    )
    .map_err(|e| FaroError::Crypto(format!("parametri Argon2: {e}")))?;
    let argon = Argon2::new(Algorithm::Argon2id, Version::V0x13, argon_params);
    let mut key = Zeroizing::new([0u8; KEY_LEN]);
    argon
        .hash_password_into(passphrase.as_bytes(), salt, key.as_mut())
        .map_err(|e| FaroError::Crypto(format!("derivazione chiave: {e}")))?;
    Ok(key)
}

/// Raw AES-256-GCM encryption with an explicit key/nonce (benchmarked separately
/// from the deliberately slow KDF).
pub fn seal_with_key(
    key: &[u8; KEY_LEN],
    nonce: &[u8; NONCE_LEN],
    plaintext: &[u8],
    aad: &[u8],
) -> FaroResult<Vec<u8>> {
    let cipher = Aes256Gcm::new_from_slice(key)
        .map_err(|e| FaroError::Crypto(format!("chiave AES: {e}")))?;
    cipher
        .encrypt(
            Nonce::from_slice(nonce),
            Payload {
                msg: plaintext,
                aad,
            },
        )
        .map_err(|_| FaroError::Crypto("cifratura AES-256-GCM fallita".into()))
}

/// Raw AES-256-GCM decryption; any authentication failure maps to [`FaroError::Decryption`].
pub fn open_with_key(
    key: &[u8; KEY_LEN],
    nonce: &[u8; NONCE_LEN],
    ciphertext: &[u8],
    aad: &[u8],
) -> FaroResult<Zeroizing<Vec<u8>>> {
    let cipher = Aes256Gcm::new_from_slice(key)
        .map_err(|e| FaroError::Crypto(format!("chiave AES: {e}")))?;
    cipher
        .decrypt(
            Nonce::from_slice(nonce),
            Payload {
                msg: ciphertext,
                aad,
            },
        )
        .map(Zeroizing::new)
        .map_err(|_| FaroError::Decryption)
}

fn random_bytes<const N: usize>() -> FaroResult<[u8; N]> {
    let mut buf = [0u8; N];
    getrandom::getrandom(&mut buf)
        .map_err(|e| FaroError::Crypto(format!("CSPRNG non disponibile: {e}")))?;
    Ok(buf)
}

fn check_passphrase(passphrase: &str) -> FaroResult<()> {
    if passphrase.chars().count() < MIN_PASSPHRASE_CHARS {
        return Err(FaroError::Validation(format!(
            "la passphrase deve avere almeno {MIN_PASSPHRASE_CHARS} caratteri"
        )));
    }
    Ok(())
}

/// Canonical associated data binding the whole header to the ciphertext.
fn associated_data(
    format: &str,
    version: u32,
    cipher: &str,
    kdf: &KdfHeader,
    nonce_b64: &str,
) -> Vec<u8> {
    format!(
        "{format}|{version}|{cipher}|{}|{}|{}|{}|{}|{}|{nonce_b64}",
        kdf.algorithm, kdf.version, kdf.memory_kib, kdf.iterations, kdf.parallelism, kdf.salt
    )
    .into_bytes()
}

/// Encrypts arbitrary bytes with the recommended Argon2id parameters.
pub fn encrypt_bytes(plaintext: &[u8], passphrase: &str) -> FaroResult<EncryptedEnvelope> {
    encrypt_bytes_with(plaintext, passphrase, KdfParams::RECOMMENDED)
}

/// Encrypts arbitrary bytes with explicit Argon2id parameters.
pub fn encrypt_bytes_with(
    plaintext: &[u8],
    passphrase: &str,
    params: KdfParams,
) -> FaroResult<EncryptedEnvelope> {
    check_passphrase(passphrase)?;
    let salt = random_bytes::<SALT_LEN>()?;
    let nonce = random_bytes::<NONCE_LEN>()?;
    let key = derive_key(passphrase, &salt, params)?;
    let kdf = KdfHeader {
        algorithm: KDF_NAME.to_owned(),
        version: 0x13,
        memory_kib: params.memory_kib,
        iterations: params.iterations,
        parallelism: params.parallelism,
        salt: B64.encode(salt),
    };
    let nonce_b64 = B64.encode(nonce);
    let aad = associated_data(
        ENVELOPE_FORMAT,
        ENVELOPE_VERSION,
        CIPHER_NAME,
        &kdf,
        &nonce_b64,
    );
    let ciphertext = seal_with_key(&key, &nonce, plaintext, &aad)?;
    Ok(EncryptedEnvelope {
        format: ENVELOPE_FORMAT.to_owned(),
        version: ENVELOPE_VERSION,
        cipher: CIPHER_NAME.to_owned(),
        kdf,
        nonce: nonce_b64,
        ciphertext: B64.encode(ciphertext),
    })
}

/// Verifies and decrypts an envelope.
pub fn decrypt_bytes(
    envelope: &EncryptedEnvelope,
    passphrase: &str,
) -> FaroResult<Zeroizing<Vec<u8>>> {
    if envelope.format != ENVELOPE_FORMAT || envelope.version != ENVELOPE_VERSION {
        return Err(FaroError::UnsupportedBackup(format!(
            "{} v{}",
            envelope.format, envelope.version
        )));
    }
    if envelope.cipher != CIPHER_NAME
        || envelope.kdf.algorithm != KDF_NAME
        || envelope.kdf.version != 0x13
    {
        return Err(FaroError::UnsupportedBackup(format!(
            "{} / {} v{}",
            envelope.cipher, envelope.kdf.algorithm, envelope.kdf.version
        )));
    }
    let salt = B64
        .decode(&envelope.kdf.salt)
        .map_err(|_| FaroError::Decryption)?;
    let nonce_vec = B64
        .decode(&envelope.nonce)
        .map_err(|_| FaroError::Decryption)?;
    let nonce: [u8; NONCE_LEN] = nonce_vec.try_into().map_err(|_| FaroError::Decryption)?;
    if salt.len() < 8 {
        return Err(FaroError::Decryption);
    }
    let ciphertext = B64
        .decode(&envelope.ciphertext)
        .map_err(|_| FaroError::Decryption)?;
    if ciphertext.len() < TAG_LEN {
        return Err(FaroError::Decryption);
    }
    let key = derive_key(passphrase, &salt, envelope.kdf.params())?;
    let aad = associated_data(
        &envelope.format,
        envelope.version,
        &envelope.cipher,
        &envelope.kdf,
        &envelope.nonce,
    );
    open_with_key(&key, &nonce, &ciphertext, &aad)
}

/// Serializes a whole-vault backup, encrypting it when a passphrase is given.
pub fn export_backup_json(backup: &FaroBackupV1, passphrase: Option<&str>) -> FaroResult<String> {
    backup.check_header()?;
    match passphrase {
        None => Ok(serde_json::to_string_pretty(backup)?),
        Some(secret) => {
            let plain = Zeroizing::new(serde_json::to_vec(backup)?);
            let envelope = encrypt_bytes(&plain, secret)?;
            Ok(serde_json::to_string_pretty(&envelope)?)
        }
    }
}

/// What a backup file contains, read without decrypting it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupInfo {
    pub encrypted: bool,
    pub format: String,
    pub version: u32,
    pub kdf: Option<KdfParams>,
}

/// Inspects a backup file header.
pub fn inspect_backup_json(json: &str) -> FaroResult<BackupInfo> {
    let value: serde_json::Value = serde_json::from_str(json)?;
    let format = value
        .get("format")
        .and_then(|v| v.as_str())
        .unwrap_or_default()
        .to_owned();
    let version = value
        .get("version")
        .and_then(|v| v.as_u64())
        .and_then(|v| u32::try_from(v).ok())
        .unwrap_or_default();
    match format.as_str() {
        ENVELOPE_FORMAT => {
            let envelope: EncryptedEnvelope = serde_json::from_value(value)?;
            Ok(BackupInfo {
                encrypted: true,
                format,
                version,
                kdf: Some(envelope.kdf.params()),
            })
        }
        FaroBackupV1::FORMAT => Ok(BackupInfo {
            encrypted: false,
            format,
            version,
            kdf: None,
        }),
        other => Err(FaroError::UnsupportedBackup(other.to_owned())),
    }
}

/// Parses (and decrypts if needed) a backup file, verifying its header.
pub fn import_backup_json(json: &str, passphrase: Option<&str>) -> FaroResult<FaroBackupV1> {
    let info = inspect_backup_json(json)?;
    let backup: FaroBackupV1 = if info.encrypted {
        let secret = passphrase.ok_or_else(|| {
            FaroError::Validation("questo backup è cifrato: inserisci la passphrase".into())
        })?;
        let envelope: EncryptedEnvelope = serde_json::from_str(json)?;
        let plain = decrypt_bytes(&envelope, secret)?;
        serde_json::from_slice(&plain)?
    } else {
        serde_json::from_str(json)?
    };
    backup.check_header()?;
    Ok(backup)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;

    const FAST: KdfParams = KdfParams {
        memory_kib: 64,
        iterations: 1,
        parallelism: 1,
    };

    fn sample_backup() -> FaroBackupV1 {
        FaroBackupV1 {
            format: FaroBackupV1::FORMAT.to_owned(),
            version: FaroBackupV1::VERSION,
            engine_version: crate::ENGINE_VERSION.to_owned(),
            exported_at: "2026-12-12T10:00:00Z".to_owned(),
            spaces: Vec::new(),
            items: Vec::new(),
            attachments: Vec::new(),
            renewal_history: Vec::new(),
            savings_ledger: Vec::new(),
            preferences: BTreeMap::new(),
        }
    }

    #[test]
    fn roundtrip_with_recommended_parameters() {
        let secret = "correct horse battery staple";
        let envelope = encrypt_bytes(b"{\"vault\":true}", secret).expect("encrypt");
        assert_eq!(envelope.kdf.memory_kib, 19_456);
        let plain = decrypt_bytes(&envelope, secret).expect("decrypt");
        assert_eq!(plain.as_slice(), b"{\"vault\":true}");
    }

    #[test]
    fn wrong_passphrase_fails_authentication() {
        let envelope = encrypt_bytes_with(b"secret data", "passphrase-one", FAST).expect("encrypt");
        let err = decrypt_bytes(&envelope, "passphrase-two").expect_err("must fail");
        assert!(matches!(err, FaroError::Decryption));
    }

    #[test]
    fn tampering_any_field_is_detected() {
        let envelope =
            encrypt_bytes_with(b"payload to protect", "passphrase-one", FAST).expect("encrypt");

        let mut flipped = envelope.clone();
        let mut bytes = B64.decode(&flipped.ciphertext).expect("b64");
        bytes[0] ^= 0x01;
        flipped.ciphertext = B64.encode(bytes);
        assert!(matches!(
            decrypt_bytes(&flipped, "passphrase-one"),
            Err(FaroError::Decryption)
        ));

        let mut other_nonce = envelope.clone();
        other_nonce.nonce = B64.encode([7u8; NONCE_LEN]);
        assert!(matches!(
            decrypt_bytes(&other_nonce, "passphrase-one"),
            Err(FaroError::Decryption)
        ));

        let mut other_salt = envelope.clone();
        other_salt.kdf.salt = B64.encode([9u8; SALT_LEN]);
        assert!(matches!(
            decrypt_bytes(&other_salt, "passphrase-one"),
            Err(FaroError::Decryption)
        ));

        let mut downgraded = envelope;
        downgraded.cipher = "aes-128-gcm".into();
        assert!(matches!(
            decrypt_bytes(&downgraded, "passphrase-one"),
            Err(FaroError::UnsupportedBackup(_))
        ));
    }

    #[test]
    fn every_export_uses_fresh_salt_and_nonce() {
        let a = encrypt_bytes_with(b"same", "passphrase-one", FAST).expect("a");
        let b = encrypt_bytes_with(b"same", "passphrase-one", FAST).expect("b");
        assert_ne!(a.kdf.salt, b.kdf.salt);
        assert_ne!(a.nonce, b.nonce);
        assert_ne!(a.ciphertext, b.ciphertext);
    }

    #[test]
    fn rejects_weak_passphrase_and_hostile_parameters() {
        assert!(matches!(
            encrypt_bytes(b"x", "short"),
            Err(FaroError::Validation(_))
        ));
        let hostile = KdfParams {
            memory_kib: 4_000_000,
            iterations: 2,
            parallelism: 1,
        };
        assert!(derive_key("long enough pass", &[0u8; 16], hostile).is_err());
        let zero_iter = KdfParams {
            memory_kib: 1024,
            iterations: 0,
            parallelism: 1,
        };
        assert!(zero_iter.validate().is_err());
    }

    #[test]
    fn backup_export_import_plain_and_encrypted() {
        let backup = sample_backup();
        let plain_json = export_backup_json(&backup, None).expect("plain export");
        assert!(!inspect_backup_json(&plain_json).expect("inspect").encrypted);
        assert_eq!(
            import_backup_json(&plain_json, None).expect("plain import"),
            backup
        );

        let sealed = export_backup_json(&backup, Some("vault passphrase")).expect("sealed");
        let info = inspect_backup_json(&sealed).expect("inspect");
        assert!(info.encrypted);
        assert_eq!(info.kdf, Some(KdfParams::RECOMMENDED));
        assert!(
            !sealed.contains("faro-backup\""),
            "plaintext format must not leak"
        );
        assert!(matches!(
            import_backup_json(&sealed, None),
            Err(FaroError::Validation(_))
        ));
        assert_eq!(
            import_backup_json(&sealed, Some("vault passphrase")).expect("import"),
            backup
        );
    }

    #[test]
    fn unknown_formats_are_rejected() {
        assert!(matches!(
            inspect_backup_json("{\"format\":\"other\",\"version\":1}"),
            Err(FaroError::UnsupportedBackup(_))
        ));
        let mut backup = sample_backup();
        backup.version = 2;
        assert!(export_backup_json(&backup, None).is_err());
    }
}
