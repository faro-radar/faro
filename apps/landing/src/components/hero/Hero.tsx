import { ArrowDown, ArrowUpRight, BadgeCheck, CircleAlert, LoaderCircle } from 'lucide-react';
import { useMemo } from 'react';
import { useEngine } from '../../lib/engine';
import { useLiquidGlass } from '../../lib/liquidGlass';
import { longDate } from '../../lib/format';
import { REPO_URL } from '../../lib/links';
import { useReport } from '../../lib/report';
import { useToday } from '../../lib/today';
import { HorizonCanvas } from '../ui/HorizonCanvas';
import { Phone } from './Phone';

/** The canvas is taller than the hero, so the arc rises behind the content. */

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
      <Icon size={17} aria-hidden="true" className={`shrink-0 ${verified ? 'text-calm-ink' : failed ? 'text-urgent-ink' : 'text-beacon-ink'}`} />
      <span>100% Rust Core • 120fps Impeller • Zero Cloud • {verdict}</span>
      <ArrowDown size={13} aria-hidden="true" className="shrink-0 transition-transform group-hover:translate-y-0.5" />
    </a>
  );
}

function PhonePlaceholder({ message }: { message: string }) {
  return (
    <div className="grid h-[664px] w-full max-w-[320px] place-items-center rounded-[56px] border border-hairline bg-raised px-10 text-center text-sm text-ink-2" role="status">
      {message}
    </div>
  );
}

export function Hero() {
  const codeGlass = useLiquidGlass({ radius: 'pill', tint: 0.16 });
  const state = useEngine();
  const today = useToday();
  const engine = state.status === 'ready' ? state.engine : null;
  const vault = useMemo(() => engine?.demoVault(today) ?? null, [engine, today]);

  return (
    <section id="top" aria-labelledby="hero-title" className="relative overflow-clip">
      <HorizonCanvas
        tone="approaching"
        trackPointer
        className="absolute inset-x-0 top-0 h-[130%] w-full"
      />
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
              className="inline-flex min-h-13 items-center gap-2 gel rounded-full px-6 text-[15px] font-bold text-on-beacon transition-[filter] hover:brightness-108"
            >
              Prova il motore qui sotto
            </a>
            <a
              ref={codeGlass}
              href={REPO_URL}
              className="card inline-flex min-h-13 items-center gap-1.5 rounded-full! px-5 text-[15px] font-bold text-ink transition-colors hover:bg-raised-2"
            >
              Leggi il codice <ArrowUpRight size={16} aria-hidden="true" />
            </a>
          </div>
        </div>
        <div className="pointer-events-auto mx-auto flex w-full max-w-[320px] flex-col items-center lg:mx-0 lg:w-[320px]">
          {engine && vault ? (
            <Phone engine={engine} vault={vault} focus={null} />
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
