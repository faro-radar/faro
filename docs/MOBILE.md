# L'app mobile

Flutter per l'interfaccia, Rust per tutto il resto. Il codice Rust si compila da solo durante `flutter run`: se ne occupa il plugin `rust_builder` (cargokit), che costruisce `crates/faro-ffi` per l'architettura giusta.

## Prerequisiti

| Strumento | Versione | Note |
| --- | --- | --- |
| Flutter | 3.50.3 | È la versione usata dalla CI |
| Rust | da `rust-toolchain.toml` | Installato con [rustup](https://rustup.rs); cargokit aggiunge da solo i target mobili |
| Xcode | recente, con iOS 15 o successivo | Solo macOS |
| Android SDK e NDK | quelli richiesti da Flutter 3.50 | Android 7.0 (API 24) o successivo |

Controlla l'ambiente con `flutter doctor`.

## Avviare l'app

```bash
cd apps/mobile
flutter pub get
flutter devices
```

**iOS**, da un Mac:

```bash
open -a Simulator
flutter run
```

Per un iPhone vero apri `ios/Runner.xcworkspace` in Xcode, scegli il tuo team in *Signing & Capabilities* e cambia l'identificativo `io.github.faroradar.faro` con uno tuo. Poi `flutter run --release -d <id del dispositivo>`.

**Android**, con emulatore o telefono in debug USB:

```bash
flutter run
flutter run --release
```

Al primo avvio il vault contiene 12 schede italiane realistiche. Si svuota o si ripristina da *Impostazioni*.

## Controllare la fluidità

Il budget è 8,3 ms per fotogramma, cioè 120 Hz. Nessun test automatico può misurarlo: serve un telefono.

```bash
flutter run --profile
```

Premi `P` nel terminale per il grafico dei tempi, oppure apri DevTools alla pagina *Performance*. Su iPhone il refresh a 120 Hz è attivo grazie a `CADisableMinimumFrameDurationOnPhone`.

## Test

I test dei widget non usano un motore finto: caricano la libreria Rust vera.

```bash
cargo build -p faro-ffi
cd apps/mobile
FARO_FFI_LIB=../../target/debug/libfaro_ffi.so flutter test
```

Il nome della libreria è `libfaro_ffi.dylib` su macOS e `faro_ffi.dll` su Windows. Se usi `CARGO_TARGET_DIR`, indica quel percorso.

| Cartella | Cosa prova |
| --- | --- |
| `test/a11y` | Contrasto WCAG AA, aree di tocco da 44 pt ed etichette su ogni schermata, nei due temi |
| `test/bridge` | Chiamate e stream reali attraverso flutter_rust_bridge |
| `test/core` | Formati italiani di importi e date |
| `test/features` | Radar, Magic Capture, Vault, dettaglio, Pulse, impostazioni, onboarding |
| `test/motion` | Molle, soglie dello swipe, contatore, tenda biometrica |
| `test/shaders` | I quattro shader, caricati e controllati pixel per pixel |
| `test/theme` | I due temi e i loro token |

Altri due comandi utili:

```bash
node scripts/check-shaders.mjs            # compila gli shader per Metal, Vulkan e OpenGL ES
flutter test tool/screenshots_test.dart   # schermate di ogni vista in build/screenshots
```

## Modificare il ponte Dart e Rust

Dopo ogni cambiamento in `crates/faro-ffi/src/api`:

```bash
cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked
cd apps/mobile
flutter_rust_bridge_codegen generate
```

I file generati (`lib/rust_bridge` e `crates/faro-ffi/src/frb_generated.rs`) vanno nel commit: la CI li rigenera e si ferma se non coincidono.

Se cambi una dipendenza Rust, aggiorna anche i testi delle licenze mostrati nell'app:

```bash
node scripts/rust-licenses.mjs
```

## Pubblicare sugli store

**Android.** Crea una chiave di upload e un file `android/key.properties`, già escluso da git:

```properties
storeFile=/percorso/upload-keystore.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

Se il file esiste, `flutter build appbundle` firma con quella chiave. Se manca, la build release usa la chiave di debug e va bene solo per provare l'app.

**iOS.** `flutter build ipa` con il tuo team configurato in Xcode.

## Windows

Gli strumenti di Flutter rispettano il limite di 260 caratteri per percorso. Clona il repository in una cartella corta, per esempio `C:\src\faro`.
