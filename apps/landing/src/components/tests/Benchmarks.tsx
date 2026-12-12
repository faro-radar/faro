import { useState } from 'react';
import { bytes, integer, micros } from '../../lib/format';
import type { ReportSuite } from '../../lib/report';

const WIDTH = 560;
const ROW = 34;
const LABEL_GAP = 10;

/** 1 → "1 µs", 1000 → "1 ms". */
const tick = (us: number) => (us >= 1_000 ? `${integer(us / 1_000)} ms` : us >= 1 ? `${integer(us)} µs` : `${String(us).replace('.', ',')} µs`);

/**
 * Real criterion means, five orders of magnitude apart: a dot plot on a
 * logarithmic axis (bars have no honest baseline there), one hue, the value
 * printed on every row. Whiskers are the 95% confidence interval.
 */
export function Benchmarks({ suite }: { suite: ReportSuite }) {
  const [active, setActive] = useState<string | null>(null);
  const items = suite.benchmarks ?? [];
  if (items.length === 0) return <p className="text-[14px] text-ink-2">Nessuna misura in questo report.</p>;

  const low = Math.floor(Math.log10(Math.min(...items.map((b) => b.lowUs))));
  const high = Math.ceil(Math.log10(Math.max(...items.map((b) => b.highUs))));
  const x = (us: number) => ((Math.log10(us) - low) / (high - low)) * WIDTH;
  const ticks = Array.from({ length: high - low + 1 }, (_, i) => 10 ** (low + i));
  const height = items.length * ROW;

  return (
    <div>
      <div className="grid gap-x-6 md:grid-cols-[minmax(200px,1fr)_minmax(0,1.5fr)]">
        <ul className="hidden md:block" aria-hidden="true">
          {items.map((item) => (
            <li key={item.id} className={`flex items-center text-[13px] font-medium transition-colors ${active === item.id ? 'text-ink' : 'text-ink-2'}`} style={{ height: ROW }}>
              {item.label}
            </li>
          ))}
        </ul>
        <div className="hidden min-w-0 md:block">
          <svg viewBox={`0 0 ${WIDTH + 96} ${height + 24}`} className="h-auto w-full" role="img" aria-label="Tempi medi su scala logaritmica; i valori sono nella tabella sotto">
            {ticks.map((value) => (
              <g key={value}>
                <line x1={x(value)} x2={x(value)} y1={0} y2={height} stroke="var(--border-hairline)" />
                <text x={x(value)} y={height + 17} textAnchor={value === ticks[0] ? 'start' : 'middle'} className="num fill-ink-2 text-[10.5px]">
                  {tick(value)}
                </text>
              </g>
            ))}
            {items.map((item, index) => {
              const cy = index * ROW + ROW / 2;
              const on = active === item.id;
              return (
                <g key={item.id} onPointerEnter={() => setActive(item.id)} onPointerLeave={() => setActive(null)}>
                  <rect x={0} y={index * ROW} width={WIDTH + 96} height={ROW} fill={on ? 'var(--bg-elevated-2)' : 'transparent'} rx={8} opacity={0.6} />
                  <line x1={x(item.lowUs)} x2={x(item.highUs)} y1={cy} y2={cy} stroke="var(--beacon-gold)" strokeWidth={2} opacity={0.6} />
                  <circle cx={x(item.meanUs)} cy={cy} r={5} fill="var(--beacon-gold)" stroke="var(--bg-elevated-1)" strokeWidth={2} />
                  <text x={x(item.meanUs) + LABEL_GAP + 3} y={cy + 4} className="num fill-ink text-[12px] font-semibold">
                    {micros(item.meanUs)}
                  </text>
                </g>
              );
            })}
          </svg>
        </div>
      </div>

      <table className="w-full text-[13px] md:mt-6">
        <caption className="pb-3 text-left text-[12.5px] text-ink-2">
          Media e intervallo di confidenza al 95%, build release, {integer(items.reduce((total, b) => total + b.samples, 0))} esecuzioni in tutto.
        </caption>
        <thead>
          <tr className="border-y border-hairline text-left text-[12px] text-ink-2">
            <th scope="col" className="py-2.5 font-semibold">
              Operazione
            </th>
            <th scope="col" className="py-2.5 text-right font-semibold">
              Media
            </th>
            <th scope="col" className="hidden py-2.5 text-right font-semibold sm:table-cell">
              Intervallo
            </th>
            <th scope="col" className="hidden py-2.5 text-right font-semibold lg:table-cell">
              Esecuzioni
            </th>
          </tr>
        </thead>
        <tbody>
          {items.map((item) => (
            <tr key={item.id} data-testid="benchmark-row" className="border-b border-hairline last:border-0">
              <th scope="row" className="py-2.5 pr-4 text-left font-medium">
                {item.label}
              </th>
              <td className="num py-2.5 text-right font-semibold">{micros(item.meanUs)}</td>
              <td className="num hidden py-2.5 text-right text-ink-2 sm:table-cell">
                {micros(item.lowUs)} – {micros(item.highUs)}
              </td>
              <td className="num hidden py-2.5 text-right text-ink-2 lg:table-cell">{integer(item.samples)}</td>
            </tr>
          ))}
        </tbody>
      </table>

      {suite.wasm && (
        <p className="mt-5 text-[13.5px] leading-relaxed text-ink-2" data-testid="wasm-size">
          Il modulo <span className="num text-ink">faro_wasm_bg.wasm</span> pesa{' '}
          <span className="num font-semibold text-ink">{bytes(suite.wasm.gzipBytes)}</span> con gzip,{' '}
          <span className="num font-semibold text-ink">{bytes(suite.wasm.brotliBytes)}</span> con Brotli e{' '}
          <span className="num font-semibold text-ink">{bytes(suite.wasm.rawBytes)}</span> non compresso.
        </p>
      )}
    </div>
  );
}
