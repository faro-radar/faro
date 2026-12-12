#!/usr/bin/env node
/**
 * Collects the licence text of every Rust crate linked into the app, fonts and
 * tables embedded by those crates included, and writes
 * `apps/mobile/assets/licenses/rust.json`, shown in
 * Impostazioni → Licenze open source.
 *
 *   node scripts/rust-licenses.mjs           rewrite the file
 *   node scripts/rust-licenses.mjs --check   exit 1 if it is out of date
 *
 * The texts come from the published crates, never from a template: a crate that
 * ships none is listed with the licence its manifest declares.
 */
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const OUTPUT = join(ROOT, 'apps', 'mobile', 'assets', 'licenses', 'rust.json');
const TARGETS = ['aarch64-linux-android', 'aarch64-apple-ios'];

/** Crates that end up in the app binary: normal dependencies, no macros. */
function linkedCrates(target) {
  const args = ['metadata', '--format-version', '1', '--locked', '--filter-platform', target];
  const result = spawnSync('cargo', args, { cwd: ROOT, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024, windowsHide: true });
  if (result.status !== 0) throw new Error(result.stderr || String(result.error));
  const { packages, resolve: graph } = JSON.parse(result.stdout);
  const byId = new Map(packages.map((item) => [item.id, item]));
  const nodes = new Map(graph.nodes.map((node) => [node.id, node]));
  const queue = [packages.find((item) => item.name === 'faro-ffi').id];
  const seen = new Set(queue);
  const linked = [];
  while (queue.length > 0) {
    const crate = byId.get(queue.pop());
    if (crate.targets.some((item) => item.kind.includes('proc-macro'))) continue;
    if (crate.source) linked.push(crate);
    for (const { pkg, dep_kinds: kinds } of nodes.get(crate.id).deps) {
      if (seen.has(pkg) || !kinds.some((item) => item.kind === null)) continue;
      seen.add(pkg);
      queue.push(pkg);
    }
  }
  return linked;
}

const SKIPPED_FOLDERS = new Set(['src', 'tests', 'benches', 'examples', 'target']);

function licenceFiles(directory, depth = 0) {
  return readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const path = join(directory, entry.name);
    if (entry.isDirectory()) {
      return depth < 2 && !SKIPPED_FOLDERS.has(entry.name) ? licenceFiles(path, depth + 1) : [];
    }
    const named = /(^|[-_.])(licen[cs]e|copying|unlicense|notice)/i.test(entry.name) && !/\.(rs|py|toml|json)$/i.test(entry.name);
    return named ? [{ path, name: entry.name, nested: depth > 0 }] : [];
  });
}

/** Of a crate offered under several licences FARO picks MIT, its own. */
function applicable(crate) {
  const files = licenceFiles(dirname(crate.manifest_path));
  const choices = (crate.license ?? '').split(/ OR |\//);
  const mit = files.filter((file) => !file.nested && /mit/i.test(file.name));
  if (!choices.includes('MIT') || choices.length < 2 || mit.length === 0) return files;
  return [...mit, ...files.filter((file) => file.nested || /notice/i.test(file.name))];
}

const normalize = (text) =>
  text
    .replace(/^﻿/, '')
    .replace(/\r\n?/g, '\n')
    .replace(/[ \t]+$/gm, '')
    .trim();

const crates = new Map(TARGETS.flatMap(linkedCrates).map((crate) => [crate.id, crate]));
const byText = new Map();
for (const crate of crates.values()) {
  const texts = applicable(crate).map((file) => normalize(readFileSync(file.path, 'utf8')));
  if (texts.length === 0) {
    texts.push(`Licenza dichiarata: ${crate.license}\n\nIl pacchetto pubblicato non ne include il testo, che si trova in ${crate.repository}`);
  }
  for (const text of texts) byText.set(text, (byText.get(text) ?? new Set()).add(crate.name));
}

const entries = [...byText]
  .map(([text, names]) => ({ packages: [...names].sort(), text }))
  .sort((a, b) => (a.packages[0] + a.text < b.packages[0] + b.text ? -1 : 1));
const json = `${JSON.stringify(entries, null, 1)}\n`;
const summary = `${crates.size} crate, ${entries.length} testi`;

if (process.argv.includes('--check')) {
  if (existsSync(OUTPUT) && readFileSync(OUTPUT, 'utf8').replaceAll('\r\n', '\n') === json) {
    console.log(`Licenze aggiornate: ${summary}`);
  } else {
    console.error('apps/mobile/assets/licenses/rust.json non è aggiornato: esegui node scripts/rust-licenses.mjs');
    process.exitCode = 1;
  }
} else {
  mkdirSync(dirname(OUTPUT), { recursive: true });
  writeFileSync(OUTPUT, json);
  console.log(`Scritto rust.json: ${summary}`);
}
