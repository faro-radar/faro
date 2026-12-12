import { ArrowDown, ArrowUpRight, BadgeCheck, CircleAlert, LoaderCircle } from 'lucide-react';
import { motion } from 'motion/react';
import { useEffect, useMemo, useRef, useState } from 'react';
import { useEngine } from '../../lib/engine';
import { longDate } from '../../lib/format';
import { REPO_URL } from '../../lib/links';
import { useReport } from '../../lib/report';
import { springTransition } from '../../lib/springs';
import { useToday } from '../../lib/today';
import type { DemoVault } from '../../lib/types';
import { HorizonCanvas, nodePosition, toneToken } from '../ui/HorizonCanvas';
import { Phone } from './Phone';

/** The canvas is taller than the hero, so the arc rises behind the content. */
const CANVAS_RATIO = 1.3;

function VerifiedBadge() {
  const state = useReport();
  const report = state.status === 'ready' ? state.report : null;
  const verified = report?.stage === 'final' && report.status === 'passed';
  const failed = report !== null && report.totals.failed + report.totals.checks - report.totals.checksPassed > 0;
  const verdict = verified
    ? 'All Tests Verified'
    : failed
      ? 'Test non superati'
      : state.status === 'missing'
        ? 'Report non generato'
        : 'Verifica in corso';
  const Icon = verified ? BadgeCheck : failed ? CircleAlert : LoaderCircle;
  return (
    <a
      href="#test"
      data-testid="verified-badge"
      className="group inline-flex max-w-full items-center gap-2.5 rounded-full border border-hairline bg-glass py-2 pr-3.5 pl-2.5 text-[12px] leading-snug font-semibold text-ink-2 backdrop-blur-md transition-colors hover:text-ink"
    >
      <Icon size={17} aria-hidden="true" className={`shrink-0 ${verified ? 'text-calm-ink' : failed ? 'text-urgent-ink' : 'text-gold-ink'}`} />
      <span>100% Rust Core • 120fps Impeller • Zero Cloud • {verdict}</span>
      <ArrowDown size={13} aria-hidden="true" className="shrink-0 transition-transform group-hover:translate-y-0.5" />
    </a>
  );
}

/** The 12 demo deadlines on the horizon, placed by `radar_layout` in Rust. */
function HorizonNodes({ vault, size, onPick }: { vault: DemoVault; size: { width: number; height: number }; onPick: (id: number) => void }) {
  const items = new Map(vault.items.map((item) => [item.id, item]));
  const horizons = new Map(vault.horizons.map((horizon) => [horizon.itemId, horizon]));
  return vault.radar.map((node, index) => {
    // Close to the arc: the copy above must stay clear of the nodes.
    const { x, y } = nodePosition(size.width, size.height, 0, node.t, node.lane * 0.22);
    const item = items.get(node.itemId);
    const color = `var(${toneToken[node.status]})`;
    const left = x / size.width < 0.5;
    return (
      <motion.button
        key={node.itemId}
        type="button"
        onClick={() => onPick(node.itemId)}
        aria-label={`${item?.title ?? ''}: ${horizons.get(node.itemId)?.headline ?? ''}. Mostra sul telefono`}
        className="group absolute -mt-4 -ml-4 grid size-8 place-items-center rounded-full"
        style={{ left: x, top: y }}
        initial={{ opacity: 0, scale: 0.2 }}
        animate={{ opacity: 1, scale: 1 }}
        transition={{ ...springTransition('pop'), delay: 0.35 + index * 0.055 }}
      >
        <span
          className="absolute size-5 rounded-full opacity-25 transition-transform group-hover:scale-150 group-focus-visible:scale-150"
          style={{ backgroundColor: color }}
        />
        <span className="size-2.5 rounded-full ring-2 ring-page" style={{ backgroundColor: color }} />
        <span
          className={`pointer-events-none absolute bottom-9 w-max max-w-56 rounded-[12px] border border-hairline bg-raised px-3 py-2 text-left opacity-0 shadow-(--shadow-card) transition-opacity group-hover:opacity-100 group-focus-visible:opacity-100 ${left ? 'left-0' : 'right-0'}`}
        >
          <span className="block text-[12.5px] font-bold text-ink">{item?.title}</span>
          <span className="block text-[11px] text-ink-2">{horizons.get(node.itemId)?.headline}</span>
        </span>
      </motion.button>
    );
  });
}

function PhonePlaceholder({ message }: { message: string }) {
  return (
    <div className="grid h-[664px] w-full max-w-[320px] place-items-center rounded-[56px] border border-hairline bg-raised px-10 text-center text-sm text-ink-2" role="status">
      {message}
    </div>
  );
}

export function Hero() {
  const state = useEngine();
  const today = useToday();
  const section = useRef<HTMLElement>(null);
  const [size, setSize] = useState({ width: 0, height: 0 });
  const [focus, setFocus] = useState<{ id: number; pick: number } | null>(null);
  const engine = state.status === 'ready' ? state.engine : null;
  const vault = useMemo(() => engine?.demoVault(today) ?? null, [engine, today]);

  useEffect(() => {
    const element = section.current;
    if (!element) return;
    const observer = new ResizeObserver(() => setSize({ width: element.clientWidth, height: element.clientHeight * CANVAS_RATIO }));
    observer.observe(element);
    return () => observer.disconnect();
  }, []);

  return (
    <section ref={section} id="top" aria-labelledby="hero-title" className="relative overflow-clip">
      <HorizonCanvas
        tone="approaching"
        trackPointer
        className="absolute inset-x-0 top-0 h-[130%] w-full"
      />
      <div aria-hidden="true" className="pointer-events-none absolute inset-x-0 bottom-0 h-48 bg-linear-to-t from-page to-transparent" />
      {vault && size.width >= 1024 && (
        <div className="absolute inset-0">
          <HorizonNodes vault={vault} size={size} onPick={(id) => setFocus((current) => ({ id, pick: (current?.pick ?? 0) + 1 }))} />
        </div>
      )}
      <div className="shell pointer-events-none relative grid grid-cols-[minmax(0,1fr)] items-center gap-x-10 gap-y-14 pt-28 pb-20 lg:min-h-[min(100svh,960px)] lg:grid-cols-[minmax(0,1fr)_auto] lg:pt-24 lg:pb-16">
        <div className="max-w-[720px] lg:-mt-32 [&>*]:pointer-events-auto">
          <VerifiedBadge />
          <h1 id="hero-title" className="display mt-7 text-[clamp(2.65rem,6.6vw,5.3rem)]">
            Illumina <br />
            ciò che conta, <br />
            prima che scada.
          </h1>
          <p className="mt-6 max-w-[46ch] text-[1.08rem] leading-relaxed text-ink-2">
            FARO è il radar privato di scadenze, garanzie, contratti e abbonamenti. Non ti avvisa il giorno in cui è tardi: ti
            mostra <strong className="font-bold text-ink">da quando conviene agire</strong>.
          </p>
          <div className="mt-9 flex flex-wrap items-center gap-3">
            <a
              href="#playground"
              className="inline-flex min-h-13 items-center gap-2 rounded-[16px] bg-gold px-6 text-[15px] font-bold text-on-gold transition-[filter] hover:brightness-108"
            >
              Prova il motore qui sotto
            </a>
            <a
              href={REPO_URL}
              className="inline-flex min-h-13 items-center gap-1.5 rounded-[16px] border border-hairline bg-glass px-5 text-[15px] font-bold backdrop-blur-md transition-colors hover:bg-raised-2"
            >
              Leggi il codice <ArrowUpRight size={16} aria-hidden="true" />
            </a>
          </div>
        </div>
        <div className="pointer-events-auto mx-auto flex w-full max-w-[320px] flex-col items-center lg:mx-0 lg:w-[320px]">
          {engine && vault ? (
            <Phone engine={engine} vault={vault} focus={focus} />
          ) : (
            <PhonePlaceholder
              message={state.status === 'failed' ? `Il motore WebAssembly non si è avviato: ${state.message}` : 'Carico il motore Rust…'}
            />
          )}
          <p className="mt-4 max-w-[300px] text-center text-[11.5px] leading-relaxed text-ink-2">
            {engine && vault
              ? `12 esempi valutati ora, ${longDate(vault.today)}, da faro-core ${engine.version} nel tuo browser. Trascina una card.`
              : ' '}
          </p>
        </div>
      </div>
    </section>
  );
}
