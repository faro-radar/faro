import { motion, useReducedMotion } from 'motion/react';
import { useRef, type KeyboardEvent, type PointerEvent } from 'react';
import { money, moneyShort } from '../../lib/format';
import { springTransition } from '../../lib/springs';
import type { CostProjection } from '../../lib/types';

interface Props {
  projection: CostProjection;
  selected: number;
  onSelect: (index: number) => void;
  height?: number;
}

/**
 * "Mesi Pesanti": 12 bars on one baseline, one hue, emphasis on the selected
 * month. Dragging anywhere on the plot moves the crosshair month by month;
 * arrow keys do the same. The table twin is visually hidden.
 */
export function HeavyMonths({ projection, selected, onSelect, height = 150 }: Props) {
  const plot = useRef<HTMLDivElement>(null);
  const reduceMotion = useReducedMotion() ?? false;
  const { months, peakThresholdCents } = projection;
  const max = Math.max(...months.map((m) => m.totalCents), peakThresholdCents) * 1.08;
  const threshold = (peakThresholdCents / max) * 100;

  const pick = (event: PointerEvent) => {
    const box = plot.current?.getBoundingClientRect();
    if (!box) return;
    const index = Math.floor(((event.clientX - box.left) / box.width) * months.length);
    const next = Math.min(Math.max(index, 0), months.length - 1);
    if (next !== selected) onSelect(next);
  };
  const onKey = (event: KeyboardEvent) => {
    const step = event.key === 'ArrowRight' ? 1 : event.key === 'ArrowLeft' ? -1 : 0;
    if (!step) return;
    event.preventDefault();
    onSelect(Math.min(Math.max(selected + step, 0), months.length - 1));
  };
  const current = months[selected];

  return (
    <div>
      <div
        ref={plot}
        role="slider"
        tabIndex={0}
        aria-label="Mese selezionato"
        aria-valuemin={1}
        aria-valuemax={months.length}
        aria-valuenow={selected + 1}
        aria-valuetext={current ? `${current.label}: ${money(current.totalCents)}${current.isHeavy ? ', mese pesante' : ''}` : ''}
        onKeyDown={onKey}
        onPointerDown={(event) => {
          event.currentTarget.setPointerCapture(event.pointerId);
          pick(event);
        }}
        onPointerMove={(event) => {
          if (event.pointerType === 'mouse' || event.buttons > 0) pick(event);
        }}
        className="relative touch-pan-y rounded-lg select-none"
      >
        <div className="relative flex items-end gap-0.5 border-b border-hairline" style={{ height }}>
          <div
            aria-hidden="true"
            className="pointer-events-none absolute inset-x-0 border-t-[1.5px] border-dashed border-ink-2/70"
            style={{ bottom: `${threshold}%` }}
          />
          {months.map((month, index) => {
            const isSelected = index === selected;
            const color = month.isHeavy ? 'var(--status-action-window)' : 'var(--beacon-gold)';
            return (
              <div key={month.label} className="relative flex h-full flex-1 items-end justify-center">
                {isSelected && <span aria-hidden="true" className="absolute inset-y-0 left-1/2 w-px bg-ink/30" />}
                <motion.div
                  className="relative w-[62%] max-w-6 rounded-t-[4px]"
                  style={{ backgroundColor: color }}
                  initial={{ height: 0 }}
                  animate={{ height: `${Math.max((month.totalCents / max) * 100, 0.6)}%`, opacity: isSelected ? 1 : 0.42 }}
                  transition={reduceMotion ? { duration: 0 } : { ...springTransition('fluid'), delay: index * 0.028 }}
                />
              </div>
            );
          })}
        </div>
        <div aria-hidden="true" className="mt-1.5 flex gap-0.5">
          {months.map((month, index) => (
            <span
              key={month.label}
              className={`flex-1 text-center text-[10px] leading-tight ${index === selected ? 'font-extrabold text-ink' : 'font-semibold text-ink-2'}`}
            >
              {month.label.split(' ')[0]}
            </span>
          ))}
        </div>
      </div>
      <p className="mt-2.5 text-[11px] font-medium text-ink-2">
        Soglia mese pesante <span className="num font-semibold">{moneyShort(peakThresholdCents)}</span> · trascina per esplorare
      </p>
      <table className="sr-only">
        <caption>Spese previste nei prossimi 12 mesi</caption>
        <thead>
          <tr>
            <th scope="col">Mese</th>
            <th scope="col">Totale</th>
            <th scope="col">Mese pesante</th>
          </tr>
        </thead>
        <tbody>
          {months.map((month) => (
            <tr key={month.label}>
              <th scope="row">{month.label}</th>
              <td>{money(month.totalCents)}</td>
              <td>{month.isHeavy ? 'sì' : 'no'}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
