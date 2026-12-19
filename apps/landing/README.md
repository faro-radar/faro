# Landing di FARO

React 19, TypeScript strict, Tailwind CSS 4 e Motion attorno al motore vero: `faro-core` compilato in WebAssembly.

```bash
npm ci
npm run wasm       # compila crates/faro-wasm in src/wasm
npm run dev        # http://localhost:5173/faro/
npm run build
npm run test:e2e   # Playwright, desktop e mobile
```

Il sito ha due pagine:

- `index.html` (`/faro/`): FARO per chi lo usa. Promessa, problema, come funziona con la demo dal vivo, l'app, privacy e domande frequenti.
- `sviluppatori/index.html` (`/faro/sviluppatori/`): come è fatto. Il motore con la risposta grezza e la latenza misurata, l'architettura, la crittografia, il laboratorio delle molle e la dashboard dei test.

Le schermate in `public/app` sono quelle vere dell'app, prodotte da `flutter test tool/screenshots_test.dart`.

Alcune cose non sono scritte qui, ma lette dal resto del repository durante la build:

| Cosa vedi | Da dove arriva |
| --- | --- |
| Lo sfondo della hero e del telefono | `apps/mobile/shaders/horizon_radar.frag`, eseguito in WebGL 2 |
| Le molle del laboratorio | `apps/mobile/lib/motion/motion_tokens.dart` |
| Le versioni nel diagramma | `Cargo.lock` e `apps/mobile/pubspec.lock` |
| La dashboard dei test (pagina per sviluppatori) | `public/verified-test-report.json`, scritto da `scripts/run-all-verifications.mjs` |

Le pagine non contattano altri siti: lo impone la Content Security Policy nei due file HTML, e un test end-to-end fallisce se parte una richiesta verso terzi.
