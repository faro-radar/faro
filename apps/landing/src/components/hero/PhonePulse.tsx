import { useState } from 'react';
import { money } from '../../lib/format';
import type { DemoVault } from '../../lib/types';
import { HeavyMonths } from '../ui/HeavyMonths';
import { RollingNumber } from '../ui/RollingNumber';

export function PhonePulse({ vault }: { vault: DemoVault }) {
  const { projection, summary } = vault;
  const { months } = projection;
  const heaviest = months.reduce((best, month, index) => (month.totalCents > (months[best]?.totalCents ?? 0) ? index : best), 0);
  const [selected, setSelected] = useState(heaviest);
  const month = months[selected];
  return (
    <div data-phone-scroll className="no-scrollbar h-full overflow-y-auto overscroll-contain px-3 pt-12 pb-24">
      <p className="display px-1 text-[24px]">Pulse</p>
      <div className="mt-3 grid grid-cols-2 gap-2">
        <div className="rounded-[16px] border border-hairline bg-raised px-3 py-2.5">
          <p className="text-[10px] font-semibold text-ink-2">Costo mensile</p>
          <RollingNumber value={money(summary.monthlyEquivalentCents)} className="text-[15px] font-bold" />
        </div>
        <div className="rounded-[16px] border border-hairline bg-raised px-3 py-2.5">
          <p className="text-[10px] font-semibold text-ink-2">Totale 12 mesi</p>
          <RollingNumber value={money(projection.totalCents)} className="text-[15px] font-bold" />
        </div>
      </div>
      <div className="mt-2 rounded-[18px] border border-hairline bg-raised p-3">
        <div className="mb-3 flex min-h-11 items-start justify-between">
          <div>
            <p className="eyebrow !text-[9.5px]">{month?.label}</p>
            <RollingNumber value={money(month?.totalCents ?? 0)} className="text-[21px] font-bold" />
          </div>
          {month?.isHeavy && (
            <span className="rounded-full bg-window/14 px-2 py-1 text-[10px] font-bold text-window-ink">Mese pesante</span>
          )}
        </div>
        <HeavyMonths projection={projection} selected={selected} onSelect={setSelected} height={120} />
        <ul className="mt-2.5 grid gap-1.5 border-t border-hairline pt-2.5">
          {month?.payments.map((payment) => (
            <li key={`${payment.itemId}-${payment.date}`} className="flex items-baseline gap-2 text-[11.5px]">
              <span className="num w-4 text-right text-[10.5px] text-ink-2">{Number(payment.date.slice(8))}</span>
              <span className="flex-1 truncate font-semibold">{payment.title}</span>
              <span className="num font-semibold">{money(payment.amountCents)}</span>
            </li>
          ))}
          {month?.payments.length === 0 && <li className="text-[11.5px] text-ink-2">Nessun pagamento in questo mese.</li>}
        </ul>
      </div>
    </div>
  );
}
