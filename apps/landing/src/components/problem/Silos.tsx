import { Brain, CalendarDays, Images, Landmark, Mail, Receipt, type LucideIcon } from 'lucide-react';
import { motion, useInView, useReducedMotion } from 'motion/react';
import { useEffect, useRef, useState } from 'react';
import { shortDate } from '../../lib/format';
import { springTransition } from '../../lib/springs';
import type { DemoVault, Horizon, Item } from '../../lib/types';
import { Segmented, StatusPill } from '../ui/bits';
import { CategoryBadge } from '../ui/category';
import { DualZoneBar, statusInk } from '../ui/DualZoneBar';

type View = 'silos' | 'faro';

interface Silo {
  place: string;
  icon: LucideIcon;
  /** What you find there today. */
  today: string;
  /** Demo item that lives in that place. */
  item: string;
  angle: number;
}

const SILOS: readonly Silo[] = [
  { place: 'Casella e-mail', icon: Mail, today: 'La fine della promo è a pagina 7 del contratto allegato.', item: 'Fibra Fastweb', angle: -1.6 },
  { place: 'Cassetto', icon: Receipt, today: 'Lo scontrino termico sbiadisce prima della garanzia.', item: 'Cuffie Sony WH-1000XM6', angle: 1.1 },
  { place: 'App della banca', icon: Landmark, today: 'L’addebito lo vedi quando è già partito.', item: 'Prova Adobe Creative Cloud', angle: -0.7 },
  { place: 'Calendario', icon: CalendarDays, today: 'Ti avvisa il giorno della scadenza: è già tardi.', item: 'RCA Auto', angle: 1.5 },
  { place: 'Rullino foto', icon: Images, today: 'Il documento è tra le foto delle vacanze.', item: 'Passaporto', angle: -1.2 },
  { place: 'Memoria', icon: Brain, today: '«Devo ricordarmi di prenotare.»', item: 'Visita dentistica', angle: 0.8 },
];

interface Entry {
  silo: Silo;
  item: Item;
  horizon: Horizon;
}

const OPTIONS = [
  { value: 'silos', label: 'Oggi: 6 posti' },
  { value: 'faro', label: 'Con FARO: 1 orizzonte' },
] as const;

/**
 * The same six deadlines, scattered where people keep them or ordered by the
 * Action Windows computed in Rust. Cards fly between the two layouts.
 */
export function Silos({ vault }: { vault: DemoVault }) {
  const root = useRef<HTMLDivElement>(null);
  const inView = useInView(root, { once: true, amount: 0.55 });
  const reduceMotion = useReducedMotion() ?? false;
  const [view, setView] = useState<View>('silos');
  const touched = useRef(false);

  // Plays once by itself, unless the visitor is already driving it.
  useEffect(() => {
    if (!inView || reduceMotion) return;
    const timer = setTimeout(() => {
      if (!touched.current) setView('faro');
    }, 1900);
    return () => clearTimeout(timer);
  }, [inView, reduceMotion]);

  const entries: Entry[] = SILOS.flatMap((silo) => {
    const item = vault.items.find((candidate) => candidate.title === silo.item);
    const horizon = vault.horizons.find((candidate) => candidate.itemId === item?.id);
    return item && horizon ? [{ silo, item, horizon }] : [];
  });
  const ordered = view === 'faro' ? entries.toSorted((a, b) => a.horizon.actionWindowStart.localeCompare(b.horizon.actionWindowStart)) : entries;

  return (
    <div ref={root}>
      <div className="mb-6 flex flex-wrap items-center justify-between gap-4">
        <p className="max-w-[46ch] text-[15px] font-semibold">
          {view === 'silos'
            ? 'Sei scadenze vere, sei posti diversi. Nessuno ti dice quando muoverti.'
            : 'Le stesse sei, in ordine di quando si apre la finestra per agire.'}
        </p>
        <Segmented
          id="silos"
          label="Confronto"
          options={OPTIONS}
          value={view}
          onChange={(next) => {
            touched.current = true;
            setView(next);
          }}
        />
      </div>
      <div className="relative">
        {view === 'faro' && (
          <motion.div
            aria-hidden="true"
            className="absolute top-4 bottom-4 left-[17px] w-px origin-top bg-linear-to-b from-window via-beacon to-calm md:left-[21px]"
            initial={{ scaleY: 0 }}
            animate={{ scaleY: 1 }}
            transition={springTransition('heavy')}
          />
        )}
        <ul
          className={
            view === 'silos'
              ? 'grid gap-4 sm:grid-cols-2 lg:grid-cols-3'
              : 'grid grid-cols-[minmax(0,1fr)] gap-2.5 pl-10 md:pl-14'
          }
        >
          {ordered.map(({ silo, item, horizon }) => {
            const Icon = silo.icon;
            return (
              <motion.li
                key={silo.place}
                layout
                transition={springTransition('fluid')}
                className="card relative overflow-visible p-5 data-[view=faro]:p-4"
                data-view={view}
                data-testid="silo-card"
                initial={false}
                animate={{ rotate: view === 'silos' ? silo.angle : 0 }}
                style={{ borderRadius: 24 }}
              >
                {view === 'silos' ? (
                  <motion.div layout="position" className="flex min-h-[104px] flex-col justify-between gap-5">
                    <div className="flex items-center gap-3 text-ink-2">
                      <Icon size={18} aria-hidden="true" />
                      <h3 className="text-[13px] font-bold">{silo.place}</h3>
                    </div>
                    <p className="text-[15px] leading-snug font-medium text-balance">{silo.today}</p>
                  </motion.div>
                ) : (
                  <motion.div
                    layout="position"
                    className="grid items-center gap-x-5 gap-y-3 md:grid-cols-[minmax(0,1.25fr)_minmax(0,1fr)_auto]"
                  >
                    <span
                      aria-hidden="true"
                      className="absolute top-1/2 -left-[29px] size-3 -translate-y-1/2 rounded-full border-2 border-page md:-left-[41px]"
                      style={{ backgroundColor: statusInk[horizon.status] }}
                    />
                    <div className="flex min-w-0 items-center gap-3">
                      <CategoryBadge category={item.category} size={38} />
                      <div className="min-w-0">
                        <h3 className="truncate text-[15px] font-bold">{item.title}</h3>
                        <p className="truncate text-[12.5px] font-semibold" style={{ color: statusInk[horizon.status] }}>
                          {horizon.headline}
                        </p>
                      </div>
                    </div>
                    <DualZoneBar horizon={horizon} height={7} />
                    <div className="flex items-center justify-between gap-4 md:flex-col md:items-end md:gap-1.5">
                      <StatusPill status={horizon.status} />
                      <p className="text-[11.5px] whitespace-nowrap text-ink-2">
                        agisci dal <span className="num font-semibold text-ink">{shortDate(horizon.actionWindowStart)}</span>
                      </p>
                    </div>
                  </motion.div>
                )}
              </motion.li>
            );
          })}
        </ul>
      </div>
    </div>
  );
}
