import { ArrowRight, ChevronDown } from 'lucide-react';
import { AnimatePresence, motion } from 'motion/react';
import { useId, useState } from 'react';
import { REPO_URL } from '../../lib/links';
import { springTransition } from '../../lib/springs';
import { SectionHeading } from '../ui/bits';

const QUESTIONS = [
  { q: 'Quanto costa?', a: 'Niente. FARO è gratuito e il codice è aperto, con licenza MIT. Non c’è un abbonamento e non ci sarà: un’app che ti aiuta a tagliare gli abbonamenti non può diventarne uno.' },
  { q: 'Dove la scarico?', a: 'Non è ancora sugli store. Oggi puoi provarla qui nel browser, con lo stesso motore dell’app, oppure installarla sul tuo telefono dal codice: le istruzioni per iPhone e Android sono su GitHub.' },
  { q: 'Dove finiscono i miei dati?', a: 'Restano sul telefono, in un database locale. Non c’è un account, non c’è un nostro server e non raccogliamo statistiche d’uso.' },
  { q: 'Funziona senza internet?', a: 'Sì. Tutto viene calcolato sul dispositivo. Anche questa pagina, una volta aperta, continua a funzionare se stacchi la rete.' },
  { q: 'E se cambio telefono?', a: 'Esporti un backup cifrato con una passphrase che scegli tu e lo importi sul nuovo telefono. Le foto degli scontrini, per ora, vanno copiate a parte.' },
  { q: 'Mi riempirà di notifiche?', a: 'No. Per ogni scadenza al massimo tre avvisi: quando si apre la finestra per agire, a metà e il giorno prima. E di notte resta in silenzio, negli orari che scegli tu.' },
  { q: 'Devo collegare il conto in banca?', a: 'No, mai. Scrivi tu cosa vuoi tenere d’occhio, parti da uno dei 28 modelli o fotografi lo scontrino.' },
] as const;

function Question({ q, a }: { q: string; a: string }) {
  const [open, setOpen] = useState(false);
  const id = useId();
  return (
    <li className="border-b border-hairline last:border-b-0">
      <h3>
        <button
          type="button"
          aria-expanded={open}
          aria-controls={id}
          onClick={() => setOpen((value) => !value)}
          className="flex min-h-14 w-full items-center justify-between gap-4 px-5 py-4 text-left text-[16px] font-bold"
        >
          {q}
          <motion.span animate={{ rotate: open ? 180 : 0 }} transition={springTransition('snappy')} className="shrink-0 text-ink-2">
            <ChevronDown size={18} aria-hidden="true" />
          </motion.span>
        </button>
      </h3>
      <AnimatePresence initial={false}>
        {open && (
          <motion.div
            id={id}
            role="region"
            aria-label={q}
            initial={{ height: 0, opacity: 0 }}
            animate={{ height: 'auto', opacity: 1 }}
            exit={{ height: 0, opacity: 0 }}
            transition={springTransition('fluid')}
            className="overflow-hidden"
          >
            <p className="max-w-[62ch] px-5 pb-5 text-[15px] leading-relaxed text-ink-2">{a}</p>
          </motion.div>
        )}
      </AnimatePresence>
    </li>
  );
}

export function Faq() {
  return (
    <section id="domande" aria-label="Domande frequenti" className="py-24 md:py-32">
      <div className="shell">
        <SectionHeading index="05" label="Domande frequenti" title="Le risposte, senza scritte in piccolo." />
        <ul className="card mx-auto max-w-[860px] overflow-hidden">
          {QUESTIONS.map((item) => (
            <Question key={item.q} q={item.q} a={item.a} />
          ))}
        </ul>
        <div className="mt-20 text-center">
          <h2 className="display text-[clamp(2rem,5vw,3.4rem)]">Non lasciare che scada.</h2>
          <p className="mx-auto mt-4 max-w-[46ch] text-[1.05rem] leading-relaxed text-ink-2">
            Prova FARO adesso con una tua scadenza: bastano pochi secondi, e non esce niente dal tuo browser.
          </p>
          <div className="mt-8 flex flex-wrap justify-center gap-3">
            <a href="#come-funziona" className="gel inline-flex min-h-13 items-center gap-2 rounded-full px-6 text-[15px] font-bold text-on-beacon">
              Provalo adesso <ArrowRight size={16} aria-hidden="true" />
            </a>
            <a href={REPO_URL} className="card inline-flex min-h-13 items-center rounded-full! px-5 text-[15px] font-bold text-ink">
              Installala dal codice
            </a>
          </div>
        </div>
      </div>
    </section>
  );
}
