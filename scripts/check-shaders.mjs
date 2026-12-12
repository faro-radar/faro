#!/usr/bin/env node
/**
 * Compiles the app's GLSL shaders with Impeller's own compiler for every
 * runtime stage used on devices, and checks two rules of the motion bible:
 * the four shaders are registered in pubspec.yaml, and none of them branches
 * with if / else (mix, smoothstep and clamp only).
 *
 *   node scripts/check-shaders.mjs
 *
 * Needs the Flutter SDK: FLUTTER_ROOT, or `flutter` on the PATH.
 */
import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const WINDOWS = process.platform === 'win32';
const MOBILE = resolve(dirname(fileURLToPath(import.meta.url)), '..', 'apps', 'mobile');
const STAGES = {
  '--runtime-stage-metal': 'Metal (iOS)',
  '--runtime-stage-vulkan': 'Vulkan (Android)',
  '--runtime-stage-gles': 'OpenGL ES 2',
  '--runtime-stage-gles3': 'OpenGL ES 3',
  '--sksl': 'SkSL',
};
const EXPECTED = ['foil_sheen.frag', 'horizon_radar.frag', 'savings_ripple.frag', 'scanner_reticle.frag'];

function flutterRoot() {
  if (process.env.FLUTTER_ROOT) return process.env.FLUTTER_ROOT;
  const result = spawnSync('flutter', ['--version', '--machine'], { encoding: 'utf8', shell: WINDOWS });
  if (result.status !== 0) throw new Error('Flutter non trovato: imposta FLUTTER_ROOT o aggiungi flutter al PATH');
  return JSON.parse(result.stdout).flutterRoot;
}

const engine = join(flutterRoot(), 'bin', 'cache', 'artifacts', 'engine');
const host = readdirSync(engine).find((name) => existsSync(join(engine, name, WINDOWS ? 'impellerc.exe' : 'impellerc')));
if (!host) throw new Error(`impellerc non trovato in ${engine}: esegui prima "flutter precache"`);
const impellerc = join(engine, host, WINDOWS ? 'impellerc.exe' : 'impellerc');
const library = join(engine, host, 'shader_lib');

const shaders = readdirSync(join(MOBILE, 'shaders')).filter((name) => name.endsWith('.frag')).sort();
const pubspec = readFileSync(join(MOBILE, 'pubspec.yaml'), 'utf8');
const out = mkdtempSync(join(tmpdir(), 'faro-shaders-'));
const problems = [];
let compiled = 0;

if (shaders.join() !== EXPECTED.join()) problems.push(`Attesi ${EXPECTED.join(', ')}; trovati ${shaders.join(', ')}`);

for (const name of shaders) {
  const source = join(MOBILE, 'shaders', name);
  if (!pubspec.includes(`- shaders/${name}`)) problems.push(`${name}: non registrato in pubspec.yaml`);
  const code = readFileSync(source, 'utf8').replace(/\/\/.*$/gm, '');
  if (/\b(if|else)\b/.test(code)) problems.push(`${name}: contiene un ramo if/else`);
  for (const [stage, label] of Object.entries(STAGES)) {
    const result = spawnSync(
      impellerc,
      [
        stage,
        '--iplr',
        `--input=${source}`,
        '--input-type=frag',
        `--sl=${join(out, `${name}${stage}.iplr`)}`,
        `--spirv=${join(out, `${name}${stage}.spirv`)}`,
        `--include=${join(MOBILE, 'shaders')}`,
        `--include=${library}`,
        '--verbose',
      ],
      { encoding: 'utf8' },
    );
    if (result.status === 0) compiled += 1;
    else problems.push(`${name} per ${label}: ${(result.stderr || result.stdout || String(result.error)).trim().split('\n')[0]}`);
  }
}
rmSync(out, { recursive: true, force: true });

for (const problem of problems) console.error(`✗ ${problem}`);
console.log(`${compiled} compilazioni riuscite su ${shaders.length * Object.keys(STAGES).length}: ${shaders.length} shader per ${Object.values(STAGES).join(', ')}`);
process.exit(problems.length === 0 ? 0 : 1);
