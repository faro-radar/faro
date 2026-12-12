# App FARO per iOS e Android

Flutter con Impeller, quattro shader GLSL e il motore Rust `faro-core` chiamato in forma nativa.

```bash
flutter pub get
flutter run
```

Prerequisiti, test, firma e pubblicazione sono in [docs/MOBILE.md](../../docs/MOBILE.md).

| Cartella | Contenuto |
| --- | --- |
| `lib/design_system` | Token dei due temi, tipografia, componenti |
| `lib/motion` | Molle, shader, swipe, mazzi, contatore, grafici, tenda biometrica |
| `lib/features` | Una cartella per schermata |
| `lib/core` | Accesso al motore, servizi di piattaforma, provider |
| `lib/rust_bridge` | Binding generati da flutter_rust_bridge: non modificarli a mano |
| `rust_builder` | Plugin che compila `crates/faro-ffi` durante la build |
| `shaders` | I quattro `.frag`; `horizon_radar.frag` è anche lo sfondo della landing |
| `tool` | Generatore delle icone e delle schermate |
