import type { ReactNode } from 'react';
import { SectionHeading } from '../ui/bits';
import { Architecture } from './Architecture';
import { CryptoVisualizer } from './CryptoVisualizer';
import { PhysicsLab } from './PhysicsLab';

function Chapter({ id, title, lead, children }: { id: string; title: string; lead: string; children: ReactNode }) {
  return (
    <div id={id} className="mt-24 first-of-type:mt-0 md:mt-32">
      <div className="mb-9 max-w-[62ch]">
        <h3 className="text-[clamp(1.5rem,3vw,2.05rem)] leading-tight font-extrabold tracking-tight text-balance">{title}</h3>
        <p className="mt-3 text-[15.5px] leading-relaxed text-ink-2">{lead}</p>
      </div>
      {children}
    </div>
  );
}

export function Backstage() {
  return (
    <section id="quinte" aria-label="Dietro le quinte" className="py-24 md:py-32">
      <div className="shell">
        <SectionHeading index="02" label="Dietro le quinte" title="Un solo motore, due mondi.">
          La logica vive in un posto solo, scritta in Rust. Il telefono la usa in forma nativa, questa pagina in WebAssembly. Se una
          regola cambia, cambia per entrambi.
        </SectionHeading>
        <Chapter id="architettura" title="L’architettura, blocco per blocco" lead="Tocca un blocco per vedere dipendenze reali, percorso dei dati e le scelte che lo tengono leggero.">
          <Architecture />
        </Chapter>
        <Chapter id="crittografia" title="Un backup che solo tu puoi aprire" lead="È la stessa funzione che protegge i backup dell’app, qui nel tuo browser. Cifra, cambia passphrase, altera un bit: guarda quando si rifiuta.">
          <CryptoVisualizer />
        </Chapter>
        <Chapter id="molle" title="Cinque molle, nessuna durata fissa" lead="Le animazioni di FARO non hanno un tempo prestabilito: hanno massa, rigidità e smorzamento. Per questo puoi interromperle a metà gesto.">
          <PhysicsLab />
        </Chapter>
      </div>
    </section>
  );
}
