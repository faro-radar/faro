# FARO

**Illumina ciò che conta, prima che scada.**

[![rust-core](https://github.com/faro-radar/faro/actions/workflows/rust-core.yml/badge.svg)](https://github.com/faro-radar/faro/actions/workflows/rust-core.yml)
[![mobile-flutter](https://github.com/faro-radar/faro/actions/workflows/mobile-flutter.yml/badge.svg)](https://github.com/faro-radar/faro/actions/workflows/mobile-flutter.yml)
[![landing-e2e](https://github.com/faro-radar/faro/actions/workflows/landing-e2e.yml/badge.svg)](https://github.com/faro-radar/faro/actions/workflows/landing-e2e.yml)
[![verify-and-deploy](https://github.com/faro-radar/faro/actions/workflows/verify-and-deploy.yml/badge.svg)](https://github.com/faro-radar/faro/actions/workflows/verify-and-deploy.yml)

FARO è un radar privato per scadenze, garanzie, contratti, abbonamenti e manutenzioni. Non ti avvisa il giorno in cui è tardi: ti mostra la **finestra d'azione**, cioè da quando a quando puoi ancora disdire, rendere, rinnovare o rinegoziare.

Provalo nel browser, con il motore vero: **[faro-radar.github.io/faro](https://faro-radar.github.io/faro/)**

![Radar, Archivio, dettaglio di una scheda e Spese](docs/images/app.webp)

<sub>Schermate prodotte da `flutter test tool/screenshots_test.dart` con il motore Rust, gli shader e i dati demo reali. Non sono foto di un telefono.</sub>

## Cosa fa

- **Finestre d'azione.** Ogni scheda ha una data critica e un preavviso. FARO calcola quando la finestra si apre, quanto ne resta e quanto costa ignorarla, comprese le tariffe promozionali che raddoppiano in silenzio.
- **Aggiungi in un attimo.** Scrivi «Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg» e il parser compila la scheda mentre scrivi. Oppure fotografi lo scontrino, o parti da uno dei 28 modelli.
- **Azioni rapide.** Prove d'acquisto da ingrandire, anche in PDF, codici pronti da copiare e lettere già scritte: disdetta, garanzia legale di 24 mesi, recesso entro 14 giorni, preventivo di rinnovo.
- **Storico e Spese.** Rinnovare archivia il ciclo e mostra quanto è cambiato il prezzo. Spese anticipa i mesi pesanti e tiene il conto di quanto hai risparmiato.
- **Tutto sul telefono.** SQLite locale, blocco biometrico, backup cifrati con Argon2id e AES-256-GCM. Nessun account, nessuna telemetria.

## Com'è fatto

```text
crates/faro-core    Il motore: regole, parser, proiezioni, lettere, SQLite, crittografia, scontrini
crates/faro-ffi     Ponte nativo verso Dart (flutter_rust_bridge v2)
crates/faro-wasm    Lo stesso motore per il browser (wasm-bindgen)
apps/mobile         App Flutter per iOS e Android, quattro shader GLSL per Impeller
apps/landing        Landing in React con il motore WASM e la dashboard dei test
scripts             Verifica completa e controllo degli shader
docs                Guida all'app, formato dei backup, manifesto
```

La logica vive una volta sola, in `faro-core`. L'app la chiama in forma nativa, la landing in WebAssembly. Il motore non legge mai l'orologio: «oggi» è sempre un parametro, quindi ogni risultato si può riprodurre in un test.

## Avviare il progetto

Servono [Rust](https://rustup.rs) (la versione la sceglie `rust-toolchain.toml`), [Flutter](https://docs.flutter.dev/get-started/install) 3.50.3, Node 22.12 o successivo, `wasm-pack` e `cargo-nextest`.

```bash
# Motore
cargo test --workspace

# App, con un dispositivo o un emulatore collegato
cd apps/mobile
flutter pub get
flutter run

# Landing
cd apps/landing
npm ci
npm run wasm
npm run dev
```

La guida completa per iOS, Android, firma e test è in [docs/MOBILE.md](docs/MOBILE.md).

## Test tutti affermati

```bash
node scripts/run-all-verifications.mjs
```

Lo script esegue formattazione, clippy, test e property test in Rust, benchmark, `flutter analyze`, test Flutter, compilazione degli shader, build della landing e test Playwright su desktop e mobile. Poi scrive [`verified-test-report.json`](apps/landing/public/verified-test-report.json), l'unica fonte della [dashboard pubblica](https://faro-radar.github.io/faro/sviluppatori/#test). Nomi, esiti e durate arrivano dagli strumenti: se un test fallisce, il report lo dice e il sito non viene pubblicato.

**Cosa non è verificato.** I 120 fotogrammi al secondo sono un obiettivo di progetto: nessun test li misura su un telefono. Vale lo stesso per vibrazione, biometria e fotocamera, che i test simulano. Il Liquid Glass della landing rifrange la pagina solo con una GPU vera: senza, resta il vetro CSS, ed è questo che verificano i test. Nell'app il vetro è sfocatura, saturazione e bordo speculare; la rifrazione vera richiede un filtro shader di Impeller che si può provare solo su un dispositivo. Anche la compilazione completa per Android e iOS resta fuori dal report: si avvia a mano dal workflow [`mobile-flutter`](https://github.com/faro-radar/faro/actions/workflows/mobile-flutter.yml).

## Documenti

- [Guida all'app mobile](docs/MOBILE.md)
- [Formato dei backup](docs/BACKUP_FORMAT.md)
- [Manifesto Anti-Subscription](docs/MANIFESTO.md)
- [Sicurezza e segnalazione di vulnerabilità](https://github.com/faro-radar/.github/blob/main/SECURITY.md)
- [Come contribuire](https://github.com/faro-radar/.github/blob/main/CONTRIBUTING.md)

## Licenza

[MIT](LICENSE). Font e librerie di terzi mantengono la propria licenza: vedi [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
