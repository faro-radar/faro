import { useMemo } from 'react';
import { useEngine } from '../../lib/engine';
import { useToday } from '../../lib/today';
import { SectionHeading } from '../ui/bits';
import { LossCalculator } from './LossCalculator';
import { Silos } from './Silos';

export function Problem() {
  const state = useEngine();
  const today = useToday();
  const engine = state.status === 'ready' ? state.engine : null;
  const vault = useMemo(() => engine?.demoVault(today) ?? null, [engine, today]);
  return (
    <section id="problema" aria-label="Il problema silenzioso" className="py-24 md:py-32">
      <div className="shell">
        <SectionHeading index="01" label="Il problema silenzioso" title="Non perdi soldi. Li lasci scadere.">
          Il contratto è nella posta, lo scontrino nel cassetto, il passaporto tra le foto. Ogni posto ricorda la data. Nessuno
          ricorda la finestra in cui potevi ancora disdire, rendere, rinegoziare.
        </SectionHeading>
        {/* The space is reserved, so nothing jumps while the engine loads. */}
        <div className="min-h-[430px]">{vault && <Silos vault={vault} />}</div>
        <div className="mt-20 md:mt-28">
          <LossCalculator />
        </div>
      </div>
    </section>
  );
}
