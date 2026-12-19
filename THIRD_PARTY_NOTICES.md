# Componenti di terzi

Il codice di FARO è distribuito con licenza [MIT](LICENSE). Questi componenti, inclusi nel repository o nella landing pubblicata, hanno una licenza propria.

| Componente | Dove | Licenza |
| --- | --- | --- |
| [Plus Jakarta Sans](https://github.com/tokotype/PlusJakartaSans) | `apps/mobile/assets/fonts`, landing | SIL Open Font License 1.1, testo in [`OFL-PlusJakartaSans.txt`](apps/mobile/assets/fonts/OFL-PlusJakartaSans.txt) |
| [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono) | `apps/mobile/assets/fonts`, landing | SIL Open Font License 1.1, testo in [`OFL-JetBrainsMono.txt`](apps/mobile/assets/fonts/OFL-JetBrainsMono.txt) |
| [cargokit](https://github.com/irondash/cargokit) | `apps/mobile/rust_builder/cargokit` | MIT o Apache 2.0, testo in [`LICENSE`](apps/mobile/rust_builder/cargokit/LICENSE) |
| [Lucide](https://lucide.dev) | icone dell'app e della landing | ISC |
| [Liquid Glass JS](https://github.com/dashersw/liquid-glass-js) di Mehmet Bilir | landing, `src/lib/liquidGlass.ts`: shader di rifrazione adattato | MIT |
| [html2canvas-pro](https://github.com/yorickshan/html2canvas-pro) | landing: foto della pagina per il Liquid Glass | MIT |
| Font Foxit di [PDFium](https://pdfium.googlesource.com/pdfium/) | nell'app, dentro `hayro`: i 14 font standard dei PDF | BSD a 3 clausole, testo in [`rust.json`](apps/mobile/assets/licenses/rust.json) |
| [CMap Resources](https://github.com/adobe-type-tools/cmap-resources) di Adobe | nell'app, dentro `hayro`: tabelle dei caratteri dei PDF | BSD a 3 clausole, testo in [`rust.json`](apps/mobile/assets/licenses/rust.json) |

Le dipendenze scaricate durante la compilazione, con le rispettive versioni, sono elencate in `Cargo.lock`, `apps/mobile/pubspec.lock` e `apps/landing/package-lock.json`. L'app mostra le licenze di Flutter, dei pacchetti Dart, dei font e di ogni libreria Rust in *Impostazioni → Licenze open source*. I testi delle librerie Rust li raccoglie `scripts/rust-licenses.mjs`.
