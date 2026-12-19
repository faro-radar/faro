# faro-core

Il motore di [FARO](https://github.com/faro-radar/faro): tutta la logica, nessuna interfaccia.

| Modulo | Cosa fa |
| --- | --- |
| `engine::action_window` | Finestra d'azione, stato, urgenza, costo annuo dell'aumento di prezzo, barra a due zone |
| `engine::nlp_parser` | Frasi in italiano e inglese → scheda strutturata, con le posizioni UTF-16 di ogni frammento |
| `engine::cost_projection` | Pagamenti dei prossimi 12 mesi e mesi pesanti |
| `engine::action_kit` | Disdetta, garanzia legale, recesso, preventivo di rinnovo |
| `engine::templates` | 28 modelli con le regole già impostate |
| `engine::{search, notifications, insights}` | Ricerca, piano degli avvisi con ore di quiete, risparmi suggeriti |
| `storage` | SQLite in WAL: migrazioni, repository, dati demo |
| `crypto::vault_backup` | Argon2id → AES-256-GCM, [formato documentato](../../docs/BACKUP_FORMAT.md) |
| `imaging::receipt_enhancer` | Contrasto e nitidezza per gli scontrini termici |
| `imaging::pdf_preview` | Pagine PDF trasformate in immagini, senza componenti di sistema |

Tre regole valgono ovunque: il motore **non legge l'orologio** (`today` è sempre un parametro), il denaro è in **centesimi interi**, e un errore è un `FaroError`, mai un panic.

Le feature `storage`, `crypto`, `imaging` e `documents` sono attive di default. `faro-wasm` usa solo `crypto`.

```bash
cargo test -p faro-core          # unit, property test e prova end-to-end su SQLite
cargo bench -p faro-core         # micro-benchmark con criterion
```
