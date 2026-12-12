import { Sparkles } from 'lucide-react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { useId, type ReactNode } from 'react';
import { springTransition } from '../../lib/springs';
import type { ParsedCapture, SpanKind, TokenSpan } from '../../lib/types';

/** Same colour per fragment kind as `spanColor` in the app: [mark, text]. */
const SPAN: Record<SpanKind, readonly [string, string]> = {
  amount: ['var(--beacon-gold)', 'var(--gold-ink)'],
  promo_amount: ['var(--status-action-window)', 'var(--window-ink)'],
  due_date: ['var(--status-approaching)', 'var(--approaching-ink)'],
  purchase_date: ['var(--cat-warranty)', 'var(--warranty-ink)'],
  notice: ['var(--status-calm)', 'var(--calm-ink)'],
  warranty: ['var(--cat-warranty)', 'var(--warranty-ink)'],
  return_window: ['var(--cat-warranty)', 'var(--warranty-ink)'],
  trial: ['var(--cat-subscription)', 'var(--subscription-ink)'],
  recurrence: ['var(--cat-home)', 'var(--home-ink)'],
  category: ['var(--cat-identity)', 'var(--identity-ink)'],
  provider: ['var(--text-secondary)', 'var(--text-primary)'],
  pack: ['var(--cat-vehicle)', 'var(--vehicle-ink)'],
};

/** Splits the input at the UTF-16 offsets returned by the parser. */
function highlight(text: string, spans: readonly TokenSpan[]): ReactNode[] {
  const nodes: ReactNode[] = [];
  let cursor = 0;
  for (const span of [...spans].sort((a, b) => a.start - b.start)) {
    if (span.start < cursor) continue;
    nodes.push(text.slice(cursor, span.start));
    const [mark, ink] = SPAN[span.kind];
    nodes.push(
      <mark
        key={`${span.start}-${span.kind}`}
        className="rounded-[5px] font-[inherit]"
        style={{ color: ink, backgroundColor: `color-mix(in srgb, ${mark} 15%, transparent)` }}
      >
        {text.slice(span.start, span.end)}
      </mark>,
    );
    cursor = span.end;
  }
  nodes.push(text.slice(cursor));
  return nodes;
}

const FIELD = 'col-start-1 row-start-1 w-full px-5 py-5 text-[clamp(1.15rem,2.6vw,1.6rem)] leading-[1.5] font-semibold tracking-[-0.015em] whitespace-pre-wrap break-words md:px-7 md:py-6';

/**
 * Natural-language input. The textarea keeps caret, selection and spell-check
 * native; its text is transparent over a layer that paints the Rust spans.
 */
export function MagicBar({ value, parsed, onChange }: { value: string; parsed: ParsedCapture | null; onChange: (value: string) => void }) {
  const id = useId();
  return (
    <div className="rounded-[22px] border border-hairline bg-raised-2 transition-shadow focus-within:border-gold/60 focus-within:shadow-[0_0_0_4px_color-mix(in_srgb,var(--beacon-gold)_14%,transparent)]">
      <label htmlFor={id} className="sr-only">
        Scrivi una scadenza come la diresti a voce
      </label>
      <div className="grid">
        <div aria-hidden="true" className={`${FIELD} pointer-events-none min-h-[6.5rem]`}>
          {highlight(value, parsed?.spans ?? [])}
          {/* A trailing newline needs a glyph to take up its line. */}
          {value.endsWith('\n') ? ' ' : null}
        </div>
        <textarea
          id={id}
          data-testid="magic-input"
          value={value}
          maxLength={280}
          rows={2}
          autoComplete="off"
          autoCapitalize="sentences"
          spellCheck={false}
          placeholder="Es. Palestra 39€ al mese dal 1 marzo, disdetta 30 giorni prima"
          onChange={(event) => onChange(event.target.value)}
          className={`${FIELD} resize-none overflow-hidden bg-transparent text-transparent caret-gold outline-none placeholder:text-ink-2`}
        />
      </div>
    </div>
  );
}

/** Chips pop in with FaroMotion.pop: what was read, then what was inferred. */
export function TokenChips({ parsed }: { parsed: ParsedCapture }) {
  const reduceMotion = useReducedMotion() ?? false;
  const chips = [
    ...parsed.spans.map((span) => ({ key: `${span.kind}:${span.label}`, label: span.label, kind: span.kind, inferred: false })),
    ...parsed.inferences.map((inference) => ({ key: `inf:${inference.label}`, label: inference.label, kind: null, inferred: true })),
  ];
  return (
    <ul aria-label="Dati estratti" data-testid="token-chips" className="flex flex-wrap gap-2">
      <AnimatePresence mode="popLayout" initial={false}>
        {chips.map((chip) => {
          const [mark, ink] = chip.kind ? SPAN[chip.kind] : ['var(--text-secondary)', 'var(--text-secondary)'];
          return (
            <motion.li
              key={chip.key}
              layout={!reduceMotion}
              initial={reduceMotion ? { opacity: 0 } : { opacity: 0, scale: 0.8 }}
              animate={{ opacity: 1, scale: 1 }}
              exit={{ opacity: 0, transition: { duration: 0.12 } }}
              transition={springTransition('pop')}
              data-kind={chip.kind ?? 'inference'}
              className="inline-flex min-h-8 items-center gap-1.5 rounded-full px-3.5 py-1.5 text-[13px] leading-tight font-bold"
              style={{
                color: ink,
                backgroundColor: chip.inferred ? 'transparent' : `color-mix(in srgb, ${mark} 14%, transparent)`,
                boxShadow: `inset 0 0 0 1px color-mix(in srgb, ${mark} ${chip.inferred ? 28 : 38}%, transparent)`,
              }}
            >
              {chip.inferred && <Sparkles size={13} aria-label="Dedotto dalle regole:" className="shrink-0" />}
              {chip.label}
            </motion.li>
          );
        })}
      </AnimatePresence>
    </ul>
  );
}
