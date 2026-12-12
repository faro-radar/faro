# Landing di FARO

React 19, TypeScript strict, Tailwind CSS 4 e Motion attorno al motore vero: `faro-core` compilato in WebAssembly.

```bash
npm ci
npm run wasm       # compila crates/faro-wasm in src/wasm
npm run dev        # http://localhost:5173/faro/
npm run build
npm run test:e2e   # Playwright, desktop e mobile
```

Alcune cose non sono scritte qui, ma lette dal resto del repository durante la build:

| Cosa vedi | Da dove arriva |
| --- | --- |
| Lo sfondo della hero e del telefono | `apps/mobile/shaders/horizon_radar.frag`, eseguito in WebGL 2 |
| Le molle del laboratorio | `apps/mobile/lib/motion/motion_tokens.dart` |
| Le versioni nel diagramma | `Cargo.lock` e `apps/mobile/pubspec.lock` |
| La dashboard dei test | `public/verified-test-report.json`, scritto da `scripts/run-all-verifications.mjs` |

La pagina non contatta altri siti: lo impone la Content Security Policy in `index.html`, e un test end-to-end fallisce se parte una richiesta verso terzi.
