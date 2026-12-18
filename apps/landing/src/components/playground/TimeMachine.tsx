import { RotateCcw } from 'lucide-react';
import { motion, useReducedMotion } from 'motion/react';
import { useMemo, useState } from 'react';
import type { FaroEngine } from '../../lib/engine';
import { addDays, daysBetween, longDate, money, shortDate } from '../../lib/format';
import { springTransition } from '../../lib/springs';
import type { Horizon, Item } from '../../lib/types';
import { StatusPill } from '../ui/bits';
import { statusColor, statusInk } from '../ui/DualZoneBar';

/** Days shown after the deadline, so "Scaduto" can be reached too. */
const AFTERMATH = 3;

interface Props {
  engine: FaroEngine;
  item: Item;
  horizon: Horizon;
  today: string;
}

/**
 * Interactive Dual-Zone timeline: dragging moves "today" and the Rust engine
 * re-evaluates the item for that day, so status and headline are never faked.
 */
export function TimeMachine({ engine, item, horizon, today }: Props) {
  const reduceMotion = useReducedMotion() ?? false;
  const start = horizon.cycleStart < today ? horizon.cycleStart : today;
  const end = addDays(horizon.focusDate, AFTERMATH);
  const span = Math.max(daysBetween(start, end), 1);
  const origin = daysBetween(start, today);
  const [offset, setOffset] = useState(origin);
  const day = addDays(start, offset);
  const live = useMemo(() => engine.evaluate(item, day), [engine, item, day]);

  const at = (iso: string) => Math.min(Math.max((daysBetween(start, iso) / span) * 100, 0), 100);
  const zoneStart = at(horizon.actionWindowStart);
  const zoneEnd = at(horizon.focusDate);
  const cursor = (offset / span) * 100;
  const color = statusColor[live.status];
  const spring = reduceMotion ? { duration: 0 } : springTransition('snappy');
  const facts = [
    { term: 'La finestra si apre', value: shortDate(horizon.actionWindowStart) },
    { term: horizon.focus === 'return_window' ? 'Reso entro il' : 'Scade il', value: shortDate(horizon.focusDate) },
    ...(horizon.warrantyEnd ? [{ term: 'Garanzia fino al', value: shortDate(horizon.warrantyEnd) }] : []),
    ...(horizon.annualPromoJumpRiskCents ? [{ term: 'Costo extra in un anno', value: money(horizon.annualPromoJumpRiskCents) }] : []),
  ];

  return (
    <div data-testid="time-machine">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
        <StatusPill status={live.status} />
        <p className="text-[12.5px] text-ink-2">
          {offset === origin ? 'Oggi, ' : 'Simulazione: '}
          <span className="font-semibold text-ink">{longDate(day)}</span>
        </p>
      </div>
      <p aria-live="polite" data-testid="timeline-headline" className="mt-3 min-h-[2.2em] text-[clamp(1.25rem,2.6vw,1.65rem)] leading-tight font-extrabold tracking-tight" style={{ color: statusInk[live.status] }}>
        {live.headline}
      </p>

      <div className="relative mt-7">
        <div aria-hidden="true" className="relative h-4">
          <div className="absolute inset-0 overflow-hidden rounded-full bg-raised-2 ring-1 ring-hairline ring-inset">
            <div
              className="hatch absolute inset-y-0"
              style={{ left: `${zoneStart}%`, width: `${zoneEnd - zoneStart}%`, color, backgroundColor: `color-mix(in srgb, ${color} 18%, transparent)` }}
            />
            <motion.div className="absolute inset-y-0 left-0 bg-ink-2/55" initial={false} animate={{ width: `${Math.min(cursor, zoneStart)}%` }} transition={spring} />
            <motion.div
              className="absolute inset-y-0"
              style={{ left: `${zoneStart}%`, backgroundColor: color }}
              initial={false}
              animate={{ width: `${Math.max(Math.min(cursor, zoneEnd) - zoneStart, 0)}%` }}
              transition={spring}
            />
          </div>
          <span className="absolute -top-1 h-6 w-[2px] rounded-full" style={{ left: `${zoneStart}%`, backgroundColor: color }} />
          <motion.span
            className="absolute top-1/2 -mt-3 -ml-3 size-6 rounded-full border-[6px] border-ink shadow-[0_4px_14px_-2px_rgba(0,0,0,0.55)]"
            style={{ backgroundColor: color }}
            initial={false}
            animate={{ left: `${cursor}%` }}
            transition={spring}
          />
        </div>
        <input
          type="range"
          min={0}
          max={span}
          step={1}
          value={offset}
          aria-label="Simula un altro giorno"
          aria-valuetext={`${longDate(day)}: ${live.headline}`}
          data-testid="timeline-slider"
          onChange={(event) => setOffset(Number(event.target.value))}
          className="absolute inset-x-0 -top-3.5 m-0 h-11 w-full cursor-ew-resize opacity-0"
        />
        <div className="mt-3.5 flex justify-between text-[11.5px] text-ink-2">
          <span className="num">{shortDate(start)}</span>
          <span className="num">{shortDate(horizon.focusDate)}</span>
        </div>
      </div>

      <div className="mt-3 flex min-h-11 items-center justify-between gap-3">
        <p className="text-[12.5px] text-ink-2">Trascina il cursore: il motore ricalcola ogni giorno.</p>
        {offset !== origin && (
          <button type="button" onClick={() => setOffset(origin)} className="inline-flex min-h-11 items-center gap-1.5 rounded-full px-3 text-[13px] font-bold text-beacon-ink hover:bg-raised-2">
            <RotateCcw size={14} aria-hidden="true" /> Torna a oggi
          </button>
        )}
      </div>

      <dl className="mt-5 grid grid-cols-2 gap-px overflow-hidden rounded-[16px] border border-hairline bg-hairline">
        {facts.map((fact) => (
          <div key={fact.term} className="bg-raised p-4 last:odd:col-span-2">
            <dt className="text-[12px] text-ink-2">{fact.term}</dt>
            <dd className="num mt-1 text-[15px] font-bold">{fact.value}</dd>
          </div>
        ))}
      </dl>
    </div>
  );
}
