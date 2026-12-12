import { createContext, use, useEffect, useState, type ReactNode } from 'react';
import init, * as raw from '../wasm/faro_wasm.js';
import wasmUrl from '../wasm/faro_wasm_bg.wasm?url';
import type {
  ActionKitDocument,
  ActionKitKind,
  CaptureResult,
  DemoVault,
  EncryptedEnvelope,
  Horizon,
  Item,
  KdfParameters,
} from './types';

export interface ParseTiming {
  /** Average microseconds of one `parse_smart_input` call. */
  microseconds: number;
  /** Calls executed to obtain the average. */
  iterations: number;
}

/** Typed facade over the wasm-bindgen exports of `crates/faro-wasm`. */
export interface FaroEngine {
  version: string;
  kdf: KdfParameters;
  capture(text: string, today: string): CaptureResult;
  evaluate(item: Item, today: string): Horizon;
  actionKit(item: Item, kind: ActionKitKind, today: string): ActionKitDocument;
  demoVault(today: string): DemoVault;
  encrypt(plaintext: string, passphrase: string): EncryptedEnvelope;
  decrypt(envelope: EncryptedEnvelope, passphrase: string): string;
  timeParse(text: string, today: string): ParseTiming;
}

const run = (text: string, today: string, iterations: number): number => {
  const start = performance.now();
  raw.parseBatch(text, today, iterations);
  return performance.now() - start;
};

/**
 * Browsers clamp `performance.now()` to 5–100 µs, coarser than a single parse.
 * The batch grows until it lasts at least 4 ms (which also lets the browser
 * swap its baseline WASM code for the optimized one), then three batches are
 * timed and the median is reported. The loop runs inside WASM: no JS boundary
 * per call.
 */
function timeParse(text: string, today: string): ParseTiming {
  let iterations = 64;
  for (let elapsed = run(text, today, iterations); elapsed < 4 && iterations < 65_536; elapsed = run(text, today, iterations)) {
    iterations = Math.min(65_536, elapsed < 0.5 ? iterations * 8 : Math.ceil((iterations * 5) / elapsed));
  }
  const batches = [run(text, today, iterations), run(text, today, iterations), run(text, today, iterations)].sort((a, b) => a - b);
  return { microseconds: ((batches[1] ?? 0) * 1000) / iterations, iterations: iterations * 3 };
}

let pending: Promise<FaroEngine> | undefined;

/** Downloads and instantiates the module once for the whole page. */
export function loadEngine(): Promise<FaroEngine> {
  pending ??= init({ module_or_path: wasmUrl }).then(() => ({
    version: raw.engineVersion(),
    kdf: raw.kdfParameters() as KdfParameters,
    capture: (text, today) => raw.captureToHorizon(text, today) as CaptureResult,
    evaluate: (item, today) => raw.evaluateHorizon(item, today) as Horizon,
    actionKit: (item, kind, today) => raw.generateActionKit(item, kind, null, today) as ActionKitDocument,
    demoVault: (today) => raw.demoVault(today) as DemoVault,
    encrypt: (plaintext, passphrase) => raw.encryptDemo(plaintext, passphrase) as EncryptedEnvelope,
    decrypt: (envelope, passphrase) => raw.decryptDemo(envelope, passphrase),
    timeParse,
  }));
  return pending;
}

export type EngineState =
  | { status: 'loading' }
  | { status: 'ready'; engine: FaroEngine }
  | { status: 'failed'; message: string };

const EngineContext = createContext<EngineState>({ status: 'loading' });

export function EngineProvider({ children }: { children: ReactNode }) {
  const [state, setState] = useState<EngineState>({ status: 'loading' });
  useEffect(() => {
    let alive = true;
    loadEngine().then(
      (engine) => alive && setState({ status: 'ready', engine }),
      (error: unknown) => alive && setState({ status: 'failed', message: error instanceof Error ? error.message : String(error) }),
    );
    return () => {
      alive = false;
    };
  }, []);
  return <EngineContext value={state}>{children}</EngineContext>;
}

export const useEngine = (): EngineState => use(EngineContext);
