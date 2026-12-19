import { Boxes, Cable, Cog, Globe, Smartphone, type LucideIcon } from 'lucide-react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { useState, type ReactNode } from 'react';
import { crates, packages } from 'virtual:faro-stack';
import { bytes, decimal, integer, micros } from '../../lib/format';
import { REPO_URL } from '../../lib/links';
import { useReport } from '../../lib/report';

type BlockId = 'core' | 'ffi' | 'flutter' | 'wasm' | 'page';

interface Block {
  id: BlockId;
  name: string;
  role: string;
  icon: LucideIcon;
  path: string;
  summary: string;
  flow: string[];
  facts: string[];
  stack: Record<string, string | undefined>;
}

/** Keeps only the named entries of a lockfile map. */
const pick = (source: Record<string, string>, names: string[]) => Object.fromEntries(names.map((name) => [name, source[name]]));

const BLOCKS: readonly Block[] = [
  {
    id: 'core',
    name: 'faro-core',
    role: 'Il motore',
    icon: Cog,
    path: 'crates/faro-core',
    summary: 'Finestre d’azione, parser, proiezioni, lettere, database, cifratura e PDF. Nessuna dipendenza dalla UI.',
    flow: ['Frase o scheda', 'Item validato', 'SQLite in WAL', 'evaluate(item, oggi)', 'Horizon'],
    facts: [
      'Niente garbage collector: la memoria si libera quando il valore esce di scena.',
      'Non legge mai l’orologio: «oggi» è sempre un parametro, quindi ogni risultato si può rifare in un test.',
      'Il denaro è in centesimi interi a 64 bit: nessun arrotondamento in virgola mobile.',
    ],
    stack: pick(crates, ['rusqlite', 'chrono', 'aes-gcm', 'argon2', 'image', 'hayro', 'proptest', 'criterion']),
  },
  {
    id: 'ffi',
    name: 'flutter_rust_bridge v2',
    role: 'Il ponte nativo',
    icon: Cable,
    path: 'crates/faro-ffi',
    summary: 'Collega Dart e Rust nello stesso processo. I/O, crittografia e immagini girano fuori dal thread della UI.',
    flow: ['Gesto in Dart', 'async fn in Rust', 'Scrittura su SQLite', 'StreamSink', 'Provider Riverpod'],
    facts: [
      'Database, backup, scontrini e PDF sono async fn: il thread della UI non aspetta mai.',
      'Due stream reattivi, watch_horizon e watch_pulse, avvisano la UI a ogni modifica.',
      'Le serie dei grafici di Spese attraversano il confine in un solo Float32List, mai valore per valore e mai a ogni fotogramma.',
    ],
    stack: pick(crates, ['faro-ffi', 'flutter_rust_bridge']),
  },
  {
    id: 'flutter',
    name: 'Flutter Impeller + GLSL',
    role: 'L’app iOS e Android',
    icon: Smartphone,
    path: 'apps/mobile',
    summary: 'UI nativa compilata in anticipo, quattro shader scritti a mano, animazioni a molla interrompibili. Nessuna WebView.',
    flow: ['HorizonSnapshot', 'ValueNotifier', 'CustomPainter', 'Shader GLSL', 'Metal o Vulkan'],
    facts: [
      'Quattro shader precompilati: horizon_radar, foil_sheen, scanner_reticle, savings_ripple.',
      'Scorrere il radar aggiorna un numero, non l’albero dei widget: nessun setState a ogni fotogramma.',
      'Il budget è 8,3 ms per fotogramma, cioè 120 Hz. È l’obiettivo di progetto: il report qui sotto non contiene misure su un telefono reale.',
    ],
    stack: pick(packages, ['flutter_riverpod', 'go_router', 'local_auth', 'flutter_secure_storage', 'camera']),
  },
  {
    id: 'wasm',
    name: 'faro-wasm',
    role: 'Lo stesso motore, per il web',
    icon: Boxes,
    path: 'crates/faro-wasm',
    summary: 'faro-core compilato in WebAssembly, senza riscrivere una riga: stesse regole, stesse date, stessa cifratura.',
    flow: ['Testo', 'parseSmartInput', 'faro-core', 'serde', 'Oggetto JavaScript'],
    facts: [
      'SQLite e immagini restano fuori da questa versione: nel browser servono parser, regole e crittografia.',
      'I numeri casuali di sale e nonce vengono da crypto.getRandomValues.',
      'Le unità di misura degli evidenziati sono UTF-16: combaciano con le stringhe di Dart e JavaScript.',
    ],
    stack: pick(crates, ['faro-wasm', 'wasm-bindgen', 'serde-wasm-bindgen', 'getrandom']),
  },
  {
    id: 'page',
    name: 'Questa pagina',
    role: 'La prova',
    icon: Globe,
    path: 'apps/landing',
    summary: 'React e TypeScript attorno al motore vero. Nessuna richiesta a terzi: lo impone la Content Security Policy.',
    flow: ['verified-test-report.json', 'Controllo dei totali', 'Dashboard'],
    facts: [
      'Lo sfondo in alto è horizon_radar.frag: lo stesso file GLSL dell’app, eseguito in WebGL 2.',
      'Le molle del laboratorio sono lette da motion_tokens.dart durante la build.',
      'Le versioni in questo pannello arrivano da Cargo.lock e pubspec.lock: se una sparisce, la build fallisce.',
    ],
    stack: {},
  },
];

/** One benchmark per kind of work, compared with the 8.3 ms frame. */
const BUDGET_IDS = ['nlp_parser/fibra_promo_cliff', 'action_window/evaluate_one', 'cost_projection/twelve_months_demo_vault', 'search/full_text_500_items'];
const FRAME_US = 8_333;

const byId = (id: BlockId) => BLOCKS.find((block) => block.id === id) as Block;

function Node({ id, active, onSelect }: { id: BlockId; active: boolean; onSelect: (id: BlockId) => void }) {
  const { name, role, icon: Icon } = byId(id);
  return (
    <button
      type="button"
      aria-pressed={active}
      onClick={() => onSelect(id)}
      data-testid={`arch-${id}`}
      className={`relative z-10 flex min-h-[92px] w-full items-center gap-3 rounded-[20px] border bg-raised px-3.5 py-3 text-left sm:px-4 transition-[border-color,box-shadow] ${active ? 'border-beacon/70 shadow-[0_0_0_4px_color-mix(in_srgb,var(--beacon)_13%,transparent)]' : 'border-hairline hover:border-ink-2/40'}`}
    >
      <span className={`grid size-10 shrink-0 place-items-center rounded-inner ${active ? 'bg-beacon text-on-beacon' : 'bg-raised-2 text-ink-2'}`}>
        <Icon size={19} aria-hidden="true" />
      </span>
      <span className="min-w-0">
        <span className="block text-[14px] leading-snug font-bold [overflow-wrap:anywhere]">{name}</span>
        <span className="mt-0.5 block text-[12px] leading-snug text-ink-2">{role}</span>
      </span>
    </button>
  );
}

/** Connector between two levels, with data moving along it. */
function Wire({ className, vertical = true }: { className: string; vertical?: boolean }) {
  const reduceMotion = useReducedMotion() ?? false;
  return (
    <span aria-hidden="true" className={`absolute overflow-hidden bg-hairline ${className}`}>
      {!reduceMotion && (
        <motion.span
          className={`absolute bg-linear-to-b from-transparent via-beacon to-transparent ${vertical ? 'inset-x-0 h-8' : 'inset-y-0 w-8 bg-linear-to-r'}`}
          animate={vertical ? { top: ['-2rem', '100%'] } : { left: ['-2rem', '100%'] }}
          transition={{ duration: 2.2, repeat: Infinity, ease: 'linear' }}
        />
      )}
    </span>
  );
}

function Panel({ block }: { block: Block }) {
  const state = useReport();
  const report = state.status === 'ready' ? state.report : null;
  const bench = report?.suites.find((suite) => suite.id === 'rust-bench');
  const budget = (bench?.benchmarks ?? []).filter((b) => BUDGET_IDS.includes(b.id));
  const versions = Object.entries(block.stack).filter((entry): entry is [string, string] => entry[1] !== undefined);
  const section = (title: string, body: ReactNode) => (
    <div className="border-t border-hairline pt-5">
      <h4 className="eyebrow mb-3">{title}</h4>
      {body}
    </div>
  );
  return (
    <motion.div
      key={block.id}
      initial={{ opacity: 0, y: 8 }}
      animate={{ opacity: 1, y: 0 }}
      exit={{ opacity: 0 }}
      transition={{ duration: 0.18 }}
      className="grid gap-6"
      data-testid="arch-panel"
    >
      <div>
        <a href={`${REPO_URL}/tree/main/${block.path}`} className="num text-[12.5px] font-semibold text-beacon-ink hover:underline">
          {block.path}
        </a>
        <h3 className="mt-2 text-[24px] font-extrabold tracking-tight">{block.name}</h3>
        <p className="mt-2 max-w-[56ch] text-[15px] leading-relaxed text-ink-2">{block.summary}</p>
      </div>
      {section(
        'Il percorso dei dati',
        <ol className="flex flex-wrap items-center gap-x-2 gap-y-2">
          {block.flow.map((step, index) => (
            <li key={step} className="flex items-center gap-2 text-[13px] font-semibold">
              <span className="rounded-full bg-raised-2 px-3 py-1.5">{step}</span>
              {index < block.flow.length - 1 && (
                <span aria-hidden="true" className="text-ink-2">
                  →
                </span>
              )}
            </li>
          ))}
        </ol>,
      )}
      {section(
        'Scelte che contano',
        <ul className="grid gap-2.5 text-[14px] leading-relaxed">
          {block.facts.map((fact) => (
            <li key={fact} className="flex gap-3">
              <span aria-hidden="true" className="mt-2.5 h-px w-3 shrink-0 bg-beacon" />
              {fact}
            </li>
          ))}
        </ul>,
      )}
      {versions.length > 0 &&
        section(
          block.id === 'flutter' ? 'Pacchetti, da pubspec.lock' : 'Crate, da Cargo.lock',
          <ul className="flex flex-wrap gap-2">
            {versions.map(([name, version]) => (
              <li key={name} className="num rounded-[9px] border border-hairline px-2.5 py-1.5 text-[12px]">
                {name} <span className="text-ink-2">{version}</span>
              </li>
            ))}
          </ul>,
        )}
      {block.id === 'flutter' &&
        budget.length > 0 &&
        section(
          'Quanto pesa il motore su 8,3 ms',
          <>
          <dl className="grid gap-2">
            {budget.map((b) => (
              <div key={b.id} className="flex items-baseline justify-between gap-4 text-[13.5px]">
                <dt>{b.label}</dt>
                <dd className="num shrink-0 font-semibold">
                  {micros(b.meanUs)} <span className="font-medium text-ink-2">· {decimal((b.meanUs / FRAME_US) * 100, b.meanUs < 8 ? 3 : 1)}%</span>
                </dd>
              </div>
            ))}
          </dl>
          <p className="mt-3 text-[12.5px] leading-relaxed text-ink-2">Misurato sulla macchina dei test, non su un telefono.</p>
          </>,
        )}
      {block.id === 'wasm' &&
        bench?.wasm &&
        section(
          'Peso del modulo',
          <p className="text-[14px]">
            <span className="num font-semibold">{bytes(bench.wasm.gzipBytes)}</span> compresso con gzip,{' '}
            <span className="num font-semibold">{bytes(bench.wasm.rawBytes)}</span> in memoria.
          </p>,
        )}
      {block.id === 'page' &&
        report &&
        section(
          'In questo momento',
          <p className="text-[14px]">
            Il report caricato contiene <span className="num font-semibold">{integer(report.totals.tests)}</span> test su {report.suites.length}{' '}
            suite.
          </p>,
        )}
    </motion.div>
  );
}

export function Architecture() {
  const [active, setActive] = useState<BlockId>('core');
  const props = (id: BlockId) => ({ id, active: active === id, onSelect: setActive });
  return (
    <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.15fr)] lg:gap-14" data-testid="architecture">
      <div role="group" aria-label="Diagramma dell’architettura: scegli un blocco" className="content-center">
        <div className="relative mx-auto max-w-[560px]">
          <div className="mx-auto w-[72%]">
            <Node {...props('core')} />
          </div>
          {/* core → two targets */}
          <div className="relative h-24">
            <Wire className="top-0 left-1/2 h-10 w-px" />
            <span aria-hidden="true" className="absolute top-10 right-1/4 left-1/4 h-px bg-hairline" />
            <Wire className="top-10 left-1/4 h-14 w-px" />
            <Wire className="top-10 right-1/4 h-14 w-px" />
            <span className="absolute top-[54px] left-1/4 -translate-x-1/2 bg-page px-2 py-0.5 text-[11px] font-semibold text-ink-2">nativo ARM64</span>
            <span className="absolute top-[54px] right-1/4 translate-x-1/2 bg-page px-2 py-0.5 text-[11px] font-semibold text-ink-2">WebAssembly</span>
          </div>
          <div className="grid grid-cols-2 gap-4">
            <Node {...props('ffi')} />
            <Node {...props('wasm')} />
          </div>
          <div className="relative h-20">
            <Wire className="top-0 left-1/4 h-20 w-px" />
            <Wire className="top-0 right-1/4 h-20 w-px" />
          </div>
          <div className="grid grid-cols-2 gap-4">
            <Node {...props('flutter')} />
            <Node {...props('page')} />
          </div>
        </div>
      </div>
      <div className="card min-h-[560px] p-6 md:p-8" aria-live="polite">
        <AnimatePresence mode="wait" initial={false}>
          <Panel key={active} block={byId(active)} />
        </AnimatePresence>
      </div>
    </div>
  );
}
