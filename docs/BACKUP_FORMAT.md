# Formato dei backup

I backup di FARO sono file JSON. Questa pagina basta per leggerli, o per scriverne un lettore, senza usare FARO. L'implementazione è in [`vault_backup.rs`](../crates/faro-core/src/crypto/vault_backup.rs).

## Backup cifrato

```json
{
  "format": "faro-backup-encrypted",
  "version": 1,
  "cipher": "aes-256-gcm",
  "kdf": {
    "algorithm": "argon2id",
    "version": 19,
    "memoryKib": 19456,
    "iterations": 2,
    "parallelism": 1,
    "salt": "<16 byte in Base64>"
  },
  "nonce": "<12 byte in Base64>",
  "ciphertext": "<testo cifrato + tag di 16 byte, in Base64>"
}
```

Per aprirlo:

1. **Chiave.** Argon2id versione 1.3 (`19` in decimale), con i parametri e il sale scritti nel file. La passphrase entra così com'è, in UTF-8. Risultato: 32 byte.
2. **Dati associati.** Questa stringa UTF-8, con i valori del file separati da `|`:

   ```text
   {format}|{version}|{cipher}|{kdf.algorithm}|{kdf.version}|{kdf.memoryKib}|{kdf.iterations}|{kdf.parallelism}|{kdf.salt}|{nonce}
   ```

   `salt` e `nonce` restano in Base64.
3. **Decifratura.** AES-256-GCM con chiave, nonce e dati associati. Se cambia anche un solo carattere dell'intestazione o un bit del testo, il tag non corrisponde e il file non si apre.

Il risultato è il JSON del backup in chiaro.

Sale e nonce sono nuovi a ogni esportazione. FARO rifiuta in lettura i file con parametri Argon2 fuori scala, che servirebbero solo a bloccare il telefono. Sono i parametri consigliati da OWASP come base per Argon2id: 19 MiB, 2 passate, 1 corsia.

## Backup in chiaro

```json
{
  "format": "faro-backup",
  "version": 1,
  "engineVersion": "1.0.0",
  "exportedAt": "2026-12-12T09:00:00Z",
  "spaces": [],
  "items": [],
  "attachments": [],
  "renewalHistory": [],
  "savingsLedger": [],
  "preferences": {}
}
```

Le convenzioni valgono per ogni elenco:

- i nomi dei campi sono in `camelCase`, i codici in `snake_case` (per esempio `contract_promo`);
- le date sono `AAAA-MM-GG`;
- gli importi sono interi in centesimi: `2490` vale 24,90 €.

I campi di ogni scheda corrispondono alla struttura `Item` in [`types.rs`](../crates/faro-core/src/domain/types.rs).

## Cosa resta fuori

Il backup contiene il database, non i file allegati: `attachments` riporta nome del file, tipo ed etichetta di foto e PDF, ma non il loro contenuto. Se cambi telefono, copia a parte gli scontrini a cui tieni.

La passphrase non è scritta da nessuna parte. Se la perdi, il backup cifrato non si recupera.
