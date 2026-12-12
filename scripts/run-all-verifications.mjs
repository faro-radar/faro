#!/usr/bin/env node
/**
 * Runs every verification suite of the monorepo and writes
 * `apps/landing/public/verified-test-report.json`, the only source of the
 * "Test Tutti Affermati" dashboard.
 *
 *   node scripts/run-all-verifications.mjs
 *
 * 1. cargo fmt + clippy -D warnings + cargo test, with per-test durations (nextest)
 * 2. criterion benchmarks (µs) and the size of the .wasm bundle
 * 3. flutter analyze + flutter test --machine, against the real Rust library
 * 4. landing build + Playwright end-to-end (desktop and mobile)
 * 5. final report, landing rebuild, and a last look at the published dashboard
 *
 * Nothing is hard-coded: names, results and timings come from the tools. A
 * failing test is written as failed and the process exits with code 1.
 *
 * Requires: cargo, cargo-nextest, wasm-pack, flutter, node, and the landing
 * dependencies (`npm ci` in apps/landing, `npx playwright install chromium`).
 */
import { spawn, spawnSync } from 'node:child_process';
import { createWriteStream, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import { dirname, join, relative, resolve } from 'node:path';
import { performance } from 'node:perf_hooks';
import { fileURLToPath } from 'node:url';
import { brotliCompressSync, constants as zlib, gzipSync } from 'node:zlib';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const LANDING = join(ROOT, 'apps', 'landing');
const MOBILE = join(ROOT, 'apps', 'mobile');
const REPORT = join(LANDING, 'public', 'verified-test-report.json');
const LOGS = join(ROOT, 'reports');
const WINDOWS = process.platform === 'win32';
const CI = process.env.GITHUB_ACTIONS === 'true';

mkdirSync(LOGS, { recursive: true });

// ---------------------------------------------------------------------------
// Process helpers
// ---------------------------------------------------------------------------

const ANSI = /\u001b\[[0-9;]*m/g;

/** Published files never contain local paths or the user name. */
function scrub(text) {
  const places = [ROOT, process.env.CARGO_TARGET_DIR, os.homedir()].filter(Boolean);
  let clean = text.replace(ANSI, '');
  for (const place of places) {
    for (const variant of new Set([place, place.replaceAll('\\', '/'), place.replaceAll('\\', '\\\\')])) {
      clean = clean.split(variant).join(place === os.homedir() ? '~' : '.');
    }
  }
  return clean;
}

/**
 * Runs a command, mirrors it to `reports/<log>.log` and resolves with exit
 * code, output and duration. Never throws: a failure is a result.
 */
function run(log, command, args, { cwd = ROOT, env = {}, quiet = false } = {}) {
  return new Promise((done) => {
    const started = performance.now();
    const file = createWriteStream(join(LOGS, `${log}.log`));
    const line = `${command} ${args.join(' ')}`;
    console.log(`\n▸ ${line}`);
    file.write(`$ ${line}\n`);
    const child = spawn(command, args, {
      cwd,
      env: { ...process.env, CARGO_TERM_COLOR: 'never', FLUTTER_SUPPRESS_ANALYTICS: 'true', NO_COLOR: '1', FORCE_COLOR: '0', ...env },
      // npm, npx and flutter are .cmd/.bat scripts on Windows.
      shell: WINDOWS,
      windowsHide: true,
    });
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (chunk) => {
      stdout += chunk;
      file.write(chunk);
      if (!quiet) process.stdout.write(chunk);
    });
    child.stderr.on('data', (chunk) => {
      stderr += chunk;
      file.write(chunk);
      if (!quiet) process.stderr.write(chunk);
    });
    const finish = (code) => {
      file.end();
      done({ code, stdout, stderr, output: `${stdout}\n${stderr}`, durationMs: Math.round(performance.now() - started) });
    };
    child.on('error', (error) => {
      stderr += error.message;
      finish(127);
    });
    child.on('close', (code) => finish(code ?? 1));
  });
}

const capture = (command, args, cwd = ROOT) => {
  const result = spawnSync(command, args, { cwd, encoding: 'utf8', shell: WINDOWS, windowsHide: true });
  return result.status === 0 ? result.stdout.trim() : '';
};

const passed = (result) => (result.code === 0 ? 'passed' : 'failed');
const check = (name, command, result, detail) => ({ name, command, status: passed(result), durationMs: result.durationMs, detail });
const lastLines = (text, count = 4) => scrub(text).trim().split(/\r?\n/).filter(Boolean).slice(-count).join('\n');
const round = (value, digits = 3) => Number(value.toFixed(digits));

// ---------------------------------------------------------------------------
// Suite assembly
// ---------------------------------------------------------------------------

function suite({ id, title, workflow, checks, tests, durationMs, ...extra }) {
  const count = (status) => tests.filter((test) => test.status === status).length;
  const totals = { tests: tests.length, passed: count('passed'), failed: count('failed'), skipped: count('skipped') };
  const broken = totals.failed > 0 || checks.some((item) => item.status === 'failed');
  return { id, title, workflow, status: broken ? 'failed' : 'passed', durationMs, totals, checks, tests, ...extra };
}

function report(stage, suites, startedAt) {
  const sum = (pick) => suites.reduce((total, item) => total + pick(item), 0);
  const totals = {
    tests: sum((s) => s.totals.tests),
    passed: sum((s) => s.totals.passed),
    failed: sum((s) => s.totals.failed),
    skipped: sum((s) => s.totals.skipped),
    checks: sum((s) => s.checks.length),
    checksPassed: sum((s) => s.checks.filter((c) => c.status === 'passed').length),
  };
  const healthy = totals.failed === 0 && totals.checks === totals.checksPassed && suites.every((s) => s.status === 'passed');
  return {
    schemaVersion: 1,
    stage,
    status: healthy ? 'passed' : 'failed',
    generatedAt: new Date().toISOString(),
    durationMs: Math.round(performance.now() - startedAt),
    commit: COMMIT,
    environment: ENVIRONMENT,
    totals,
    suites,
  };
}

const writeReport = (value) => {
  mkdirSync(dirname(REPORT), { recursive: true });
  writeFileSync(REPORT, `${JSON.stringify(value, null, 2)}\n`);
};

// ---------------------------------------------------------------------------
// Context
// ---------------------------------------------------------------------------

const sha = process.env.GITHUB_SHA || capture('git', ['rev-parse', 'HEAD']);
const changed = capture('git', ['status', '--porcelain'])
  .split('\n')
  .filter((line) => line && !line.includes('verified-test-report.json'));
const COMMIT = {
  sha,
  shortSha: sha.slice(0, 7),
  branch: process.env.GITHUB_REF_NAME || capture('git', ['rev-parse', '--abbrev-ref', 'HEAD']),
  dirty: changed.length > 0,
};

const flutterVersion = (() => {
  try {
    const info = JSON.parse(capture('flutter', ['--version', '--machine']));
    return `${info.frameworkVersion} (Dart ${info.dartSdkVersion})`;
  } catch {
    return 'non disponibile';
  }
})();

const ENVIRONMENT = {
  runner: CI ? 'github-actions' : 'local',
  runUrl: CI ? `${process.env.GITHUB_SERVER_URL}/${process.env.GITHUB_REPOSITORY}/actions/runs/${process.env.GITHUB_RUN_ID}` : null,
  os: `${os.type()} ${os.release()} (${os.arch()})`,
  cpu: os.cpus()[0]?.model.trim() ?? 'sconosciuta',
  node: process.version,
  rustc: capture('rustc', ['--version']).replace(/^rustc /, ''),
  flutter: flutterVersion,
  playwright: JSON.parse(readFileSync(join(LANDING, 'package.json'), 'utf8')).devDependencies['@playwright/test'],
};

const targetDir = JSON.parse(capture('cargo', ['metadata', '--format-version', '1', '--no-deps'])).target_directory;

// ---------------------------------------------------------------------------
// 1. Rust core
// ---------------------------------------------------------------------------

const XML = { '&lt;': '<', '&gt;': '>', '&quot;': '"', '&apos;': "'", '&amp;': '&' };
const unescapeXml = (text) => text.replace(/&(?:lt|gt|quot|apos|amp);/g, (entity) => XML[entity]).replace(/&#x?([0-9a-f]+);/gi, ' ');

const RUST_CATEGORIES = [
  [/^engine::action_window/, 'Finestre d’azione'],
  [/^engine::nlp_parser/, 'Parser linguaggio naturale'],
  [/^engine::cost_projection/, 'Proiezione 12 mesi'],
  [/^engine::action_kit/, 'Action Kit'],
  [/^engine::templates/, 'Blueprint'],
  [/^engine::/, 'Motore'],
  [/^storage::/, 'Database SQLite'],
  [/^crypto::/, 'Crittografia'],
  [/^imaging::pdf/, 'Documenti PDF'],
  [/^imaging::/, 'Scontrini'],
  [/^domain::/, 'Dominio e date'],
];

function rustCategory(binary, name) {
  if (binary.includes('::properties')) return 'Property test';
  if (binary.includes('::end_to_end')) return 'End-to-end nativo';
  if (binary.startsWith('faro-ffi')) return 'Bridge FFI';
  if (binary.startsWith('faro-wasm')) return 'WebAssembly';
  return RUST_CATEGORIES.find(([pattern]) => pattern.test(name))?.[1] ?? 'Motore';
}

/** nextest JUnit: one `<testsuite>` per binary, one `<testcase>` per test. */
function parseNextest(xml) {
  const tests = [];
  for (const [, attributes, body] of xml.matchAll(/<testsuite ([^>]*)>([\s\S]*?)<\/testsuite>/g)) {
    const binary = unescapeXml(/name="([^"]*)"/.exec(attributes)?.[1] ?? '');
    for (const [, own, , inner = ''] of body.matchAll(/<testcase ([^>]*?)(\/>|>([\s\S]*?)<\/testcase>)/g)) {
      const name = unescapeXml(/(?:^| )name="([^"]*)"/.exec(own)?.[1] ?? '');
      const seconds = Number(/(?:^| )time="([^"]*)"/.exec(own)?.[1] ?? 0);
      const failure = /<(?:failure|error)[^>]*?(?:message="([^"]*)")?[^>]*>/.exec(inner);
      tests.push({
        name,
        group: binary,
        category: rustCategory(binary, name),
        status: failure ? 'failed' : /<skipped/.test(inner) ? 'skipped' : 'passed',
        durationMs: round(seconds * 1000),
        ...(failure ? { error: scrub(unescapeXml(failure[1] ?? 'test fallito')) } : {}),
      });
    }
  }
  return tests;
}

async function rustCore() {
  const started = performance.now();
  const fmt = await run('cargo-fmt', 'cargo', ['fmt', '--all', '--check']);
  const clippy = await run('cargo-clippy', 'cargo', ['clippy', '--workspace', '--all-targets', '--', '-D', 'warnings'], { quiet: true });
  const test = await run('cargo-test', 'cargo', ['test', '--workspace'], { quiet: true });
  const counted = [...test.output.matchAll(/test result: \w+\. (\d+) passed; (\d+) failed/g)].reduce((n, m) => n + Number(m[1]) + Number(m[2]), 0);

  // Stable cargo does not report per-test durations: nextest runs the same
  // tests one process each and times them.
  // Its store stays in the workspace even when CARGO_TARGET_DIR points elsewhere.
  const junit = join(ROOT, 'target', 'nextest', 'verify', 'junit.xml');
  rmSync(junit, { force: true });
  const nextest = await run('cargo-nextest', 'cargo', ['nextest', 'run', '--workspace', '--profile', 'verify'], { quiet: true });
  const tests = existsSync(junit) ? parseNextest(readFileSync(junit, 'utf8')) : [];
  const complete = tests.length > 0 && tests.length === counted;
  const cases = /cases: (\d+)/.exec(readFileSync(join(ROOT, 'crates/faro-core/tests/properties.rs'), 'utf8'))?.[1];

  return suite({
    id: 'rust-core',
    title: 'Rust Core: unit e property test',
    workflow: 'rust-core.yml',
    durationMs: Math.round(performance.now() - started),
    tests,
    checks: [
      check('Formattazione', 'cargo fmt --all --check', fmt, fmt.code === 0 ? 'Nessuna differenza' : lastLines(fmt.output)),
      check('Lint severo', 'cargo clippy --workspace --all-targets -- -D warnings', clippy, clippy.code === 0 ? 'Zero avvisi' : lastLines(clippy.output)),
      check(
        'Suite completa',
        'cargo test --workspace',
        test,
        test.code === 0 ? `${counted} test${cases ? `, ogni proprietà provata su ${cases} casi generati` : ''}` : lastLines(test.output),
      ),
      {
        ...check('Durate per singolo test', 'cargo nextest run --workspace', nextest, ''),
        status: nextest.code === 0 && complete ? 'passed' : 'failed',
        detail: complete ? `${tests.length} test, lo stesso numero di cargo test` : `Conteggi diversi: cargo test ${counted}, nextest ${tests.length}`,
      },
    ],
  });
}

// ---------------------------------------------------------------------------
// 2. Benchmarks and wasm size
// ---------------------------------------------------------------------------

/** criterion ids → labels. A benchmark without a label fails the suite. */
const BENCHMARKS = {
  'nlp_parser/fibra_promo_cliff': 'Parser: fibra con Promo Cliff',
  'nlp_parser/passaporto': 'Parser: passaporto',
  'nlp_parser/cuffie_garanzia_reso': 'Parser: garanzia e reso',
  'nlp_parser/prova_gratuita': 'Parser: prova gratuita',
  'action_window/evaluate_one': 'Finestra d’azione di una scheda',
  'action_window/evaluate_sort_summarize_1000': 'Valuta, ordina e riassumi 1.000 schede',
  'cost_projection/twelve_months_demo_vault': 'Proiezione 12 mesi, vault demo',
  'cost_projection/twelve_months_500_items': 'Proiezione 12 mesi, 500 schede',
  'crypto/aes256gcm_seal_4kib': 'AES-256-GCM: cifra 4 KiB',
  'crypto/aes256gcm_open_4kib': 'AES-256-GCM: decifra 4 KiB',
  'crypto/argon2id_derive_owasp': 'Argon2id: deriva la chiave',
  'search/full_text_500_items': 'Ricerca in 500 schede',
  'imaging/enhance_receipt_720x1280': 'Scontrino 720 × 1280: contrasto',
  'imaging/render_pdf_page_a4_1600': 'PDF A4 a 1600 pixel: una pagina',
};

function readCriterion(directory) {
  const found = [];
  if (!existsSync(directory)) return found;
  for (const group of readdirSync(directory)) {
    const base = join(directory, group);
    for (const bench of existsSync(base) && group !== 'report' ? readdirSync(base) : []) {
      const file = join(base, bench, 'new', 'estimates.json');
      if (!existsSync(file)) continue;
      const { mean } = JSON.parse(readFileSync(file, 'utf8'));
      const sample = JSON.parse(readFileSync(join(base, bench, 'new', 'sample.json'), 'utf8'));
      const us = (nanoseconds) => round(nanoseconds / 1000, 4);
      found.push({
        id: `${group}/${bench}`,
        label: BENCHMARKS[`${group}/${bench}`] ?? '',
        meanUs: us(mean.point_estimate),
        lowUs: us(mean.confidence_interval.lower_bound),
        highUs: us(mean.confidence_interval.upper_bound),
        samples: Math.round(sample.iters.reduce((total, n) => total + n, 0)),
      });
    }
  }
  const order = Object.keys(BENCHMARKS);
  return found.sort((a, b) => order.indexOf(a.id) - order.indexOf(b.id));
}

async function rustBenchmarks() {
  const started = performance.now();
  const criterion = join(targetDir, 'criterion');
  rmSync(criterion, { recursive: true, force: true }); // only numbers from this run
  const bench = await run('cargo-bench', 'cargo', ['bench', '-p', 'faro-core', '--bench', 'engine'], { quiet: true });
  const benchmarks = readCriterion(criterion);
  const unlabelled = benchmarks.filter((item) => !item.label).map((item) => item.id);

  const build = await run('wasm-pack', 'npm', ['run', 'wasm'], { cwd: LANDING, quiet: true });
  const binary = join(LANDING, 'src', 'wasm', 'faro_wasm_bg.wasm');
  const bytes = build.code === 0 && existsSync(binary) ? readFileSync(binary) : null;
  const wasm = bytes && {
    rawBytes: bytes.length,
    gzipBytes: gzipSync(bytes, { level: 9 }).length,
    brotliBytes: brotliCompressSync(bytes, { params: { [zlib.BROTLI_PARAM_QUALITY]: 11 } }).length,
  };

  return suite({
    id: 'rust-bench',
    title: 'Rust: micro-benchmark e peso WebAssembly',
    workflow: 'rust-core.yml',
    durationMs: Math.round(performance.now() - started),
    tests: [],
    checks: [
      {
        ...check('Benchmark criterion', 'cargo bench -p faro-core --bench engine', bench, ''),
        status: bench.code === 0 && benchmarks.length > 0 && unlabelled.length === 0 ? 'passed' : 'failed',
        detail: unlabelled.length > 0 ? `Benchmark senza etichetta: ${unlabelled.join(', ')}` : `${benchmarks.length} misure in build release`,
      },
      {
        ...check('Compilazione WebAssembly', 'wasm-pack build crates/faro-wasm --target web --release', build, ''),
        status: wasm ? 'passed' : 'failed',
        detail: wasm ? `${(wasm.gzipBytes / 1024).toFixed(1).replace('.', ',')} KB compressi con gzip` : lastLines(build.output),
      },
    ],
    benchmarks,
    ...(wasm ? { wasm } : {}),
  });
}

// ---------------------------------------------------------------------------
// 3. Flutter
// ---------------------------------------------------------------------------

const FLUTTER_CATEGORIES = {
  a11y: 'Accessibilità',
  bridge: 'Bridge Rust',
  core: 'Formati italiani',
  features: 'Schermate',
  motion: 'Fisica e animazioni',
  shaders: 'Shader GLSL',
  theme: 'Design system',
};

/** `flutter test --machine`: one JSON event per line. */
function parseFlutter(output) {
  const suites = new Map();
  const open = new Map();
  const errors = new Map();
  const tests = [];
  for (const line of output.split(/\r?\n/)) {
    if (!line.startsWith('{')) continue;
    let event;
    try {
      event = JSON.parse(line);
    } catch {
      continue;
    }
    if (event.type === 'suite') suites.set(event.suite.id, event.suite.path);
    if (event.type === 'testStart') open.set(event.test.id, { ...event.test, startedAt: event.time });
    if (event.type === 'error') errors.set(event.testID, event.error);
    if (event.type === 'testDone' && !event.hidden) {
      const test = open.get(event.testID);
      if (!test) continue;
      const path = relative(MOBILE, suites.get(test.suiteID) ?? '').replaceAll('\\', '/');
      const failed = event.result !== 'success';
      tests.push({
        name: test.name,
        group: path,
        category: FLUTTER_CATEGORIES[path.split('/')[1]] ?? 'App',
        status: event.skipped ? 'skipped' : failed ? 'failed' : 'passed',
        durationMs: event.time - test.startedAt,
        ...(failed ? { error: scrub(String(errors.get(event.testID) ?? event.result)).split('\n').slice(0, 6).join('\n') } : {}),
      });
    }
  }
  return tests;
}

async function flutter() {
  const started = performance.now();
  const library = { win32: 'faro_ffi.dll', darwin: 'libfaro_ffi.dylib' }[process.platform] ?? 'libfaro_ffi.so';
  const native = await run('cargo-build-ffi', 'cargo', ['build', '-p', 'faro-ffi'], { quiet: true });
  const get = await run('flutter-pub-get', 'flutter', ['pub', 'get', '--enforce-lockfile'], { cwd: MOBILE, quiet: true });
  const analyze = await run('flutter-analyze', 'flutter', ['analyze', '--no-pub'], { cwd: MOBILE });
  const shaders = await run('check-shaders', 'node', ['scripts/check-shaders.mjs']);
  const test = await run('flutter-test', 'flutter', ['test', '--no-pub', '--machine'], {
    cwd: MOBILE,
    quiet: true,
    env: { FARO_FFI_LIB: join(targetDir, 'debug', library) },
  });
  const tests = parseFlutter(test.stdout);
  const failures = tests.filter((item) => item.status === 'failed').length;
  return suite({
    id: 'flutter',
    title: 'Flutter: widget, fisica e accessibilità',
    workflow: 'mobile-flutter.yml',
    durationMs: Math.round(performance.now() - started),
    tests,
    checks: [
      check('Libreria nativa per i test', 'cargo build -p faro-ffi', native, native.code === 0 ? 'I test Flutter chiamano il vero motore Rust' : lastLines(native.output)),
      check('Dipendenze bloccate', 'flutter pub get --enforce-lockfile', get, get.code === 0 ? 'pubspec.lock rispettato' : lastLines(get.output)),
      check('Analisi statica', 'flutter analyze', analyze, analyze.code === 0 ? 'Nessun problema' : lastLines(analyze.output)),
      check('Shader GLSL compilati da Impeller', 'node scripts/check-shaders.mjs', shaders, lastLines(shaders.output, 1)),
      {
        ...check('Suite completa', 'flutter test --machine', test, ''),
        status: test.code === 0 && tests.length > 0 ? 'passed' : 'failed',
        detail: tests.length > 0 ? `${tests.length} test, ${failures} falliti` : lastLines(test.output),
      },
    ],
  });
}

// ---------------------------------------------------------------------------
// 4. Landing
// ---------------------------------------------------------------------------

function parsePlaywright(json) {
  const tests = [];
  const visit = (node, file, titles) => {
    for (const child of node.suites ?? []) visit(child, child.file ?? file, child.title === child.file ? titles : [...titles, child.title]);
    for (const spec of node.specs ?? []) {
      for (const test of spec.tests) {
        const last = test.results.at(-1);
        const status = test.status === 'skipped' ? 'skipped' : spec.ok && test.status !== 'unexpected' ? 'passed' : 'failed';
        tests.push({
          name: [...titles, spec.title].filter(Boolean).join(' › '),
          group: `tests/e2e/${file}`,
          category: test.projectName,
          status,
          durationMs: Math.round(test.results.reduce((total, result) => total + result.duration, 0)),
          ...(status === 'failed' ? { error: scrub(last?.error?.message ?? 'test fallito').split('\n').slice(0, 6).join('\n') } : {}),
        });
      }
    }
  };
  visit(json, '', []);
  return tests;
}

const buildLanding = (log) => run(log, 'npm', ['run', 'build'], { cwd: LANDING, quiet: true });

async function landing() {
  const started = performance.now();
  const build = await buildLanding('landing-build');
  const json = join(LOGS, 'playwright.json');
  rmSync(json, { force: true });
  const e2e = await run('playwright', 'npx', ['playwright', 'test', '--reporter=json'], {
    cwd: LANDING,
    quiet: true,
    env: { PLAYWRIGHT_JSON_OUTPUT_NAME: json },
  });
  const tests = existsSync(json) ? parsePlaywright(JSON.parse(readFileSync(json, 'utf8'))) : [];
  const failures = tests.filter((item) => item.status === 'failed').length;
  return suite({
    id: 'landing-e2e',
    title: 'Landing: Playwright end-to-end',
    workflow: 'landing-e2e.yml',
    durationMs: Math.round(performance.now() - started),
    tests,
    checks: [
      check('TypeScript strict e build', 'npm run build', build, build.code === 0 ? 'Zero errori di tipo' : lastLines(build.output)),
      {
        ...check('Chromium desktop e mobile', 'npx playwright test', e2e, ''),
        status: e2e.code === 0 && tests.length > 0 ? 'passed' : 'failed',
        detail: tests.length > 0 ? `${tests.length} test, ${failures} falliti` : lastLines(e2e.output),
      },
    ],
  });
}

// ---------------------------------------------------------------------------
// Pipeline
// ---------------------------------------------------------------------------

const startedAt = performance.now();
console.log(`FARO · verifica di ${COMMIT.shortSha} (${COMMIT.branch}${COMMIT.dirty ? ', con modifiche non salvate' : ''})`);

const suites = [await rustCore(), await rustBenchmarks(), await flutter()];

// The end-to-end tests open the real page, dashboard included: they need a
// report. This interim one holds the real results obtained so far and says so.
const waiting = { ...suite({ id: 'landing-e2e', title: 'Landing: Playwright end-to-end', workflow: 'landing-e2e.yml', durationMs: 0, tests: [], checks: [] }), status: 'skipped' };
writeReport(report('interim', [...suites, waiting], startedAt));

suites.push(await landing());
const final = report('final', suites, startedAt);
writeReport(final);

// Publish the report inside the site and look at the finished dashboard once.
const rebuild = await buildLanding('landing-rebuild');
const published = join(LANDING, 'dist', 'verified-test-report.json');
const identical = rebuild.code === 0 && existsSync(published) && readFileSync(published, 'utf8') === readFileSync(REPORT, 'utf8');
const dashboard = await run('dashboard-final', 'npx', ['playwright', 'test', '--grep', '@final', '--reporter=line'], {
  cwd: LANDING,
  quiet: true,
  env: { FARO_FINAL_REPORT: '1' },
});

console.log('\n────────────────────────────────────────────────────────');
for (const item of final.suites) {
  const { tests, passed: ok, failed } = item.totals;
  const mark = item.status === 'passed' ? 'OK    ' : 'FALLITA';
  console.log(`${mark} ${item.title}: ${tests > 0 ? `${ok}/${tests} test` : `${item.benchmarks?.length ?? 0} misure`}, ${item.checks.filter((c) => c.status === 'passed').length}/${item.checks.length} controlli`);
  for (const broken of item.checks.filter((c) => c.status === 'failed')) console.log(`        ✗ ${broken.name}: ${broken.detail}`);
  if (failed > 0) for (const test of item.tests.filter((t) => t.status === 'failed')) console.log(`        ✗ ${test.name}\n          ${test.error?.split('\n')[0] ?? ''}`);
}
console.log(`Totale: ${final.totals.passed}/${final.totals.tests} test, ${final.totals.checksPassed}/${final.totals.checks} controlli in ${Math.round(final.durationMs / 1000)} s`);
console.log(`Report: ${relative(ROOT, REPORT).replaceAll('\\', '/')}`);
if (!identical) console.log('✗ Il report pubblicato in dist non coincide con quello generato');
if (dashboard.code !== 0) console.log(`✗ La dashboard finale non mostra il report:\n${lastLines(dashboard.output, 12)}`);

process.exit(final.status === 'passed' && identical && dashboard.code === 0 ? 0 : 1);
