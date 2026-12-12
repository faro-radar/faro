import { readFileSync } from 'node:fs';
import type { Plugin } from 'vite';

const repoFile = (path: string) => readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8');

/** `name = "x"` / `version = "y"` pairs of a Cargo.lock. */
function cargoVersions(lock: string, names: readonly string[]): Record<string, string> {
  const found: Record<string, string> = {};
  for (const block of lock.split('[[package]]')) {
    const name = /^name = "(.+)"$/m.exec(block)?.[1];
    const version = /^version = "(.+)"$/m.exec(block)?.[1];
    if (name && version && names.includes(name)) found[name] = version;
  }
  return found;
}

/** Resolved versions of a pubspec.lock. */
function pubVersions(lock: string, names: readonly string[]): Record<string, string> {
  const found: Record<string, string> = {};
  for (const name of names) {
    const match = new RegExp(`^  ${name}:\\n(?:    .*\\n)*?    version: "(.+)"$`, 'm').exec(lock);
    if (match?.[1]) found[name] = match[1];
  }
  return found;
}

const CRATES = [
  'rusqlite', 'chrono', 'serde', 'aes-gcm', 'argon2', 'getrandom', 'image', 'hayro', 'thiserror',
  'proptest', 'criterion', 'flutter_rust_bridge', 'wasm-bindgen', 'serde-wasm-bindgen',
  'faro-core', 'faro-ffi', 'faro-wasm',
] as const;

const PACKAGES = [
  'flutter_riverpod', 'go_router', 'local_auth', 'flutter_secure_storage',
  'flutter_local_notifications', 'camera', 'share_plus',
] as const;

/**
 * Exposes `virtual:faro-stack`: the versions shown in the architecture panel
 * are read from the lockfiles at build time. A missing entry fails the build,
 * so the page can never advertise a dependency the repository does not use.
 */
export function faroStack(): Plugin {
  const id = 'virtual:faro-stack';
  return {
    name: 'faro-stack',
    resolveId: (source) => (source === id ? `\0${id}` : undefined),
    load(resolved) {
      if (resolved !== `\0${id}`) return undefined;
      const crates = cargoVersions(repoFile('Cargo.lock'), CRATES);
      const packages = pubVersions(repoFile('apps/mobile/pubspec.lock').replaceAll('\r\n', '\n'), PACKAGES);
      const missing = [...CRATES.filter((c) => !crates[c]), ...PACKAGES.filter((p) => !packages[p])];
      if (missing.length > 0) throw new Error(`faro-stack: not found in the lockfiles: ${missing.join(', ')}`);
      return `export const crates = ${JSON.stringify(crates)};\nexport const packages = ${JSON.stringify(packages)};`;
    },
  };
}
