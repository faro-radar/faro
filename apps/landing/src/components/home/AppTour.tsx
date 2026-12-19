import { ChartColumn, Radar, WalletCards, type LucideIcon } from 'lucide-react';
import { motion } from 'motion/react';
import { springTransition } from '../../lib/springs';
import { SectionHeading } from '../ui/bits';

interface Screen {
  id: 'radar' | 'vault' | 'pulse';
  icon: LucideIcon;
  title: string;
  text: string;
}

const SCREENS: readonly Screen[] = [
  { id: 'radar', icon: Radar, title: 'Radar', text: 'Apri l’app e vedi subito la cosa più urgente: quanti giorni restano e cosa fare. Il resto è in fila, per periodo.' },
  { id: 'vault', icon: WalletCards, title: 'Archivio', text: 'Documenti, garanzie e codici cliente sempre a portata di mano, anche senza rete. Con un pacchetto pronto per i viaggi e uno per le emergenze.' },
  { id: 'pulse', icon: ChartColumn, title: 'Spese', text: 'I mesi pesanti li vedi arrivare: assicurazioni, bolli e rinnovi, mese per mese. E tieni il conto di quanto hai risparmiato.' },
];

/** Real screenshots of the app (flutter test tool/screenshots_test.dart), in both themes. */
export function AppTour() {
  const base = import.meta.env.BASE_URL;
  return (
    <section id="app" aria-label="L’app" className="py-24 md:py-32">
      <div className="shell">
        <SectionHeading index="03" label="L’app" title="Tutto quello che scade, in un posto solo.">
          Tre schermate, nessun manuale. Quello che vedi qui sotto è l’app vera, con gli stessi esempi della pagina.
        </SectionHeading>
        <ul className="grid gap-6 md:grid-cols-3">
          {SCREENS.map(({ id, icon: Icon, title, text }, index) => (
            <motion.li
              key={id}
              className="card flex flex-col overflow-hidden"
              initial={{ opacity: 0, y: 24 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true, amount: 0.3 }}
              transition={{ ...springTransition('fluid'), delay: index * 0.08 }}
            >
              <div className="p-6 pb-4">
                <h3 className="flex items-center gap-2.5 text-[19px] font-extrabold">
                  <span className="gel grid size-9 place-items-center rounded-[11px] text-on-beacon">
                    <Icon size={17} aria-hidden="true" />
                  </span>
                  {title}
                </h3>
                <p className="mt-3 text-[14.5px] leading-relaxed text-ink-2">{text}</p>
              </div>
              <div className="mt-auto px-6">
                <img
                  src={`${base}app/light-${id}.webp`}
                  alt={`La schermata ${title} dell’app`}
                  width={589}
                  height={1278}
                  loading="lazy"
                  className="theme-light-only block h-auto w-full rounded-t-[26px] border border-b-0 border-hairline"
                />
                <img
                  src={`${base}app/dark-${id}.webp`}
                  alt={`La schermata ${title} dell’app, tema Notte`}
                  width={589}
                  height={1278}
                  loading="lazy"
                  className="theme-dark-only block h-auto w-full rounded-t-[26px] border border-b-0 border-hairline"
                />
              </div>
            </motion.li>
          ))}
        </ul>
      </div>
    </section>
  );
}
