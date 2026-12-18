import { CornerDownRight, Cpu } from 'lucide-react';
import { useEffect, useMemo, useState } from 'react';
import { useEngine, type FaroEngine, type ParseTiming } from '../../lib/engine';
import { integer, micros } from '../../lib/format';
import type { ParsedCapture } from '../../lib/types';
import { useToday } from '../../lib/today';
import { SectionHeading, Segmented } from '../ui/bits';
import { ActionKitPreview } from './ActionKitPreview';
import { MagicBar, TokenChips } from './MagicBar';
import { TimeMachine } from './TimeMachine';

const PRESETS = [
  { short: 'Fibra con Promo Cliff', text: 'Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg' },
  { short: 'Passaporto', text: 'Passaporto scade 18 agosto 2027' },
  { short: 'Cuffie: reso e garanzia', text: 'Cuffie Sony 299€ comprate oggi garanzia 24 mesi reso 14gg' },
  { short: 'Prova gratuita', text: 'Prova gratuita Adobe 7 giorni poi 24€' },
] as const;

/** One frame at 120 Hz, in microseconds. */
const FRAME_US = 8_333;

type Tab = 'timeline' | 'kit';
const TABS = [
  { value: 'timeline', label: 'Finestra d’Azione' },
  { value: 'kit', label: 'Anteprima Action Kit' },
] as const;

/** Measured after typing pauses, never estimated. */
function useParseTiming(engine: FaroEngine, text: string, today: string): ParseTiming | null {
  const [timing, setTiming] = useState<ParseTiming | null>(null);
  useEffect(() => {
    if (!text.trim()) {
      setTiming(null);
      return;
    }
    const timer = setTimeout(() => setTiming(engine.timeParse(text, today)), 140);
    return () => clearTimeout(timer);
  }, [engine, text, today]);
  return timing;
}

/** The structured answer, minus the empty fields and the spans drawn above. */
function EngineAnswer({ parsed }: { parsed: ParsedCapture }) {
  const answer = Object.entries(parsed).filter(
    ([key, value]) => !['input', 'spans', 'inferences'].includes(key) && value !== null && value !== false && !(Array.isArray(value) && value.length === 0),
  );
  return (
    <div className="flex min-h-40 flex-1 flex-col">
      <h3 className="eyebrow mb-3">Risposta del motore</h3>
      <pre
        tabIndex={0}
        aria-label="ParsedCapture in JSON"
        className="num code min-h-0 flex-1 overflow-auto rounded-[16px] border border-hairline bg-page/60 p-4 text-[12px] leading-[1.75] lg:max-h-none"
      >
        {'{\n'}
        {answer.map(([key, value], index) => (
          <span key={key}>
            {'  '}
            <span className="text-ink-2">{key}</span>: {JSON.stringify(value)}
            {index < answer.length - 1 ? ',\n' : '\n'}
          </span>
        ))}
        {'}'}
      </pre>
    </div>
  );
}

function LivePlayground({ engine, today }: { engine: FaroEngine; today: string }) {
  const [text, setText] = useState<string>(PRESETS[0].text);
  const [tab, setTab] = useState<Tab>('timeline');
  const result = useMemo(() => (text.trim() ? engine.capture(text, today) : null), [engine, text, today]);
  const timing = useParseTiming(engine, text, today);

  return (
    <div className="card overflow-hidden" data-testid="playground">
      <div className="p-5 md:p-8">
        <MagicBar value={text} parsed={result?.parsed ?? null} onChange={setText} />
        <div role="group" aria-label="Frasi di esempio" className="mt-4 grid gap-2 sm:grid-cols-2 xl:grid-cols-4">
          {PRESETS.map((preset) => (
            <button
              key={preset.text}
              type="button"
              aria-pressed={preset.text === text}
              onClick={() => setText(preset.text)}
              title={preset.text}
              className={`flex min-h-12 items-center gap-2.5 rounded-[14px] px-3.5 text-left text-[13px] font-semibold ring-1 ring-inset transition-colors ${preset.text === text ? 'bg-beacon/12 text-ink ring-beacon/50' : 'text-ink-2 ring-hairline hover:text-ink'}`}
            >
              <CornerDownRight size={14} className="shrink-0 text-beacon-ink" aria-hidden="true" />
              {preset.short}
            </button>
          ))}
        </div>
      </div>

      <div className="grid border-t border-hairline lg:grid-cols-[1fr_1.12fr]">
        <div className="flex min-w-0 flex-col gap-8 p-5 md:p-8">
          <div>
            <h3 className="eyebrow mb-4">Cosa ha capito</h3>
            {result ? <TokenChips parsed={result.parsed} /> : <p className="text-[14px] text-ink-2">Scrivi una frase o scegli un esempio.</p>}
          </div>
          {result && <EngineAnswer parsed={result.parsed} />}
          <div className="border-t border-hairline pt-6">
            <p className="eyebrow flex items-center gap-2">
              <Cpu size={13} aria-hidden="true" /> Tempo di analisi, misurato ora
            </p>
            <p className="num mt-3 text-[clamp(2.2rem,6vw,3.2rem)] leading-none font-bold" data-testid="parse-micros">
              {timing ? micros(timing.microseconds) : '…'}
            </p>
            <p className="mt-3 max-w-[44ch] text-[13px] leading-relaxed text-ink-2">
              {timing
                ? `Per frase, su ${integer(timing.iterations)} esecuzioni nel tuo browser. In un fotogramma a 120 Hz (${integer(FRAME_US)} µs) ce ne stanno ${integer(Math.floor(FRAME_US / timing.microseconds))}.`
                : 'La misura parte quando smetti di scrivere.'}
            </p>
          </div>
        </div>
        <div className="border-t border-hairline bg-page/45 p-5 md:p-8 lg:border-t-0 lg:border-l">
          <Segmented id="playground" label="Risultato" options={TABS} value={tab} onChange={setTab} />
          <div className="mt-7 min-h-[420px]">
            {result?.item && result.horizon ? (
              tab === 'timeline' ? (
                <TimeMachine key={text} engine={engine} item={result.item} horizon={result.horizon} today={today} />
              ) : (
                <ActionKitPreview engine={engine} item={result.item} kinds={result.actionKits} today={today} />
              )
            ) : (
              <p className="max-w-[40ch] py-10 text-[15px] leading-relaxed text-ink-2">
                Manca una data. Aggiungi «15 novembre», «tra 7 giorni» o «12/03/2028» e la finestra compare qui.
              </p>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}

export function Playground() {
  const state = useEngine();
  const today = useToday();
  return (
    <section id="playground" aria-label="Playground" className="border-y border-hairline bg-raised/35 py-24 md:py-32">
      <div className="shell">
        <SectionHeading index="02" label="Provalo adesso" title="Scrivi come parli. Il resto lo fa Rust.">
          Qui sotto gira <code className="num text-[0.92em] text-ink">faro-core</code>, lo stesso motore dell’app, compilato in
          WebAssembly. Nessun server: puoi staccare la rete e continuare a scrivere.
        </SectionHeading>
        {state.status === 'ready' ? (
          <LivePlayground engine={state.engine} today={today} />
        ) : (
          <div className="card grid min-h-[640px] place-items-center p-8 text-center text-ink-2" role="status">
            {state.status === 'failed' ? `Il motore WebAssembly non si è avviato: ${state.message}` : 'Carico il motore Rust…'}
          </div>
        )}
      </div>
    </section>
  );
}
