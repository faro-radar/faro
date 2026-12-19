import { PiggyBank, TrendingUp, Undo2 } from 'lucide-react';
import { AnimatePresence, motion, useIsPresent } from 'motion/react';
import { useRef, type ReactNode, type Ref } from 'react';
import { money } from '../../lib/format';
import { springTransition } from '../../lib/springs';
import type { DemoVault, Horizon, Item } from '../../lib/types';
import { CategoryBadge } from '../ui/category';
import { StatusPill } from '../ui/bits';
import { DualZoneBar, statusInk } from '../ui/DualZoneBar';
import { toneToken } from '../ui/HorizonCanvas';
import { RollingNumber } from '../ui/RollingNumber';
import { SwipeCard } from './SwipeCard';

export interface RadarEntry {
  item: Item;
  horizon: Horizon;
}

interface Props {
  vault: DemoVault;
  entries: RadarEntry[];
  highlighted: number | null;
  onCommit: (entry: RadarEntry) => void;
  onSnooze: (entry: RadarEntry, days: number) => void;
  onOpen: (entry: RadarEntry) => void;
}

function CardBody({ entry, space }: { entry: RadarEntry; space: string | undefined }) {
  const { item, horizon } = entry;
  const jump = item.isPromoCliff && item.postPromoAmountCents ? item.postPromoAmountCents - (item.amountCents ?? 0) : 0;
  const returnOpen = horizon.returnWindow?.isOpen ?? false;
  return (
    <>
      <div className="flex items-start gap-2.5">
        <CategoryBadge category={item.category} size={32} />
        <div className="min-w-0 flex-1">
          <p className="truncate text-[13px] font-bold">{item.title}</p>
          <p className="truncate text-[10.5px] text-ink-2">{[item.provider, space].filter(Boolean).join(' · ')}</p>
        </div>
        <div className="text-right leading-none">
          <span className="num text-[18px] font-bold" style={{ color: statusInk[horizon.status] }}>
            {Math.abs(horizon.daysUntilFocus)}
          </span>
          <span className="mt-0.5 block text-[9px] font-bold text-ink-2">{horizon.daysUntilFocus === 1 ? 'giorno' : 'giorni'}</span>
        </div>
      </div>
      <div className="mt-2 flex items-center gap-2">
        <StatusPill status={horizon.status} className="!px-2 !py-[3px] !text-[9.5px]" />
        <span className="truncate text-[10.5px] font-semibold" style={{ color: statusInk[horizon.status] }}>
          {horizon.headline}
        </span>
      </div>
      <DualZoneBar horizon={horizon} height={6} className="mt-2" decorative />
      {(item.amountCents !== null || jump > 0 || returnOpen) && (
        <div className="mt-1.5 flex items-center justify-between text-[10.5px] text-ink-2">
          <span className="num font-medium">{item.amountCents === null ? '' : money(item.amountCents)}</span>
          {jump > 0 && (
            <span className="flex items-center gap-1 font-bold text-window-ink">
              <TrendingUp size={11} aria-hidden="true" /> Aumento +{money(jump)}
            </span>
          )}
          {jump <= 0 && returnOpen && (
            <span className="flex items-center gap-1 font-bold text-calm-ink">
              <Undo2 size={11} aria-hidden="true" /> Reso: {horizon.returnWindow?.daysLeft} gg
            </span>
          )}
        </div>
      )}
    </>
  );
}

/**
 * A snoozed card leaves one list while it enters the other: the leaving copy
 * keeps its exit animation but loses id, focus and semantics at once.
 */
function ListItem({ id, highlighted, children, ref }: { id: number; highlighted: boolean; children: ReactNode; ref?: Ref<HTMLLIElement> }) {
  const present = useIsPresent();
  return (
    <motion.li
      ref={ref}
      {...(present ? { id: `phone-item-${id}` } : { inert: true, 'aria-hidden': true })}
      layout
      exit={{ opacity: 0, x: 120, transition: { duration: 0.22 } }}
      transition={springTransition('fluid')}
      className={`rounded-[18px] transition-shadow ${highlighted ? 'shadow-[0_0_0_2px_var(--beacon)]' : ''}`}
    >
      {children}
    </motion.li>
  );
}

export function PhoneRadar({ vault, entries, highlighted, onCommit, onSnooze, onOpen }: Props) {
  const scroller = useRef<HTMLDivElement>(null);
  const spaces = new Map(vault.spaces.map((space) => [space.id, space.name]));
  const { summary } = vault;
  const acting = entries.filter((e) => ['urgent', 'action_window', 'expired'].includes(e.horizon.status));
  const upcoming = entries.filter((e) => !acting.includes(e));
  const sections = [
    { title: 'Da fare ora', list: acting },
    { title: 'Più avanti', list: upcoming },
  ];
  const next = acting[0] ?? upcoming[0];

  return (
    <div ref={scroller} data-phone-scroll className="no-scrollbar h-full overflow-y-auto overscroll-contain pb-24">
      {/* As in the app: large title, the most pressing deadline as a glass
          card (the horizon glows along its bottom edge) and three counts. */}
      <div className="px-4 pt-11 pb-2">
        <p className="display text-[24px]">Radar</p>
        <p className="text-[11px] font-semibold" style={{ color: statusInk[summary.tone] }}>
          {summary.headline}
        </p>
      </div>
      {next && (
        <button
          type="button"
          onClick={() => onOpen(next)}
          data-testid="phone-next-up"
          className="card relative mx-3 mb-2 block w-[calc(100%-1.5rem)] overflow-hidden rounded-[22px]! px-4 pt-3.5 pb-14 text-left"
        >
          <span className="flex items-center justify-between">
            <StatusPill status={next.horizon.status} className="!px-2 !py-[3px] !text-[9.5px]" />
            <span className="eyebrow !text-[8.5px]">Prossima scadenza</span>
          </span>
          <span className="mt-2 block truncate text-[16px] font-bold">{next.item.title}</span>
          <span className="mt-1 flex items-baseline gap-1.5">
            <span style={{ color: statusInk[next.horizon.status] }}>
              <RollingNumber value={String(Math.abs(next.horizon.daysUntilFocus))} className="text-[34px] font-bold" />
            </span>
            <span className="text-[12px] font-semibold text-ink-2">{next.horizon.daysUntilFocus === 1 ? 'giorno' : 'giorni'}</span>
          </span>
          <span className="block truncate text-[11px] font-semibold" style={{ color: statusInk[next.horizon.status] }}>
            {next.horizon.headline}
          </span>
          <span className="gel mt-3 inline-flex items-center rounded-full px-3.5 py-1.5 text-[11.5px] font-bold text-on-beacon">Vedi cosa fare</span>
          {/* The app's horizon glow, drawn in CSS: a third WebGL canvas on the
              page would cost more than this 48 px strip is worth. */}
          <span
            aria-hidden="true"
            className="pointer-events-none absolute inset-x-0 bottom-0 h-12"
            style={{
              background: `radial-gradient(70% 120% at 50% 120%, color-mix(in srgb, var(--ground) 70%, transparent) 55%, color-mix(in srgb, var(${toneToken[next.horizon.status]}) 60%, white) 57%, transparent 66%)`,
            }}
          />
        </button>
      )}
      <div className="mx-3 mb-2 grid grid-cols-3 gap-2">
        {[
          [summary.urgentCount + summary.actionWindowCount, 'da fare', 'action_window'],
          [summary.approachingCount, 'in arrivo', 'approaching'],
          [summary.calmCount, 'tranquille', 'calm'],
        ].map(([value, label, status]) => (
          <div key={label} className="card rounded-[14px]! px-2.5 py-2">
            <p className="num text-[16px] font-bold" style={{ color: statusInk[status as Horizon['status']] }}>
              {value}
            </p>
            <p className="text-[9.5px] font-semibold text-ink-2">{label}</p>
          </div>
        ))}
      </div>
      <div className="grid grid-cols-2 gap-2 px-3">
        <div className="rounded-[16px] border border-hairline bg-raised px-3 py-2.5">
          <p className="text-[10px] font-semibold text-ink-2">Al mese</p>
          <RollingNumber value={money(summary.monthlyEquivalentCents)} className="text-[15px] font-bold" />
        </div>
        <div className="rounded-[16px] border border-hairline bg-raised px-3 py-2.5">
          <p className="flex items-center gap-1 text-[10px] font-semibold text-ink-2">
            <PiggyBank size={11} aria-hidden="true" /> Risparmiati
          </p>
          <RollingNumber value={money(vault.savedThisYearCents)} className="text-[15px] font-bold" />
        </div>
      </div>
      {sections.map(({ title, list }) =>
        list.length === 0 ? null : (
          <section key={title} className="px-3 pt-4">
            <div className="mb-2 flex justify-between px-1">
              <h3 className="eyebrow !text-[9.5px]">{title}</h3>
              <span className="num text-[10px] font-semibold text-ink-2">{list.length}</span>
            </div>
            <ul className="grid grid-cols-[minmax(0,1fr)] gap-2">
              <AnimatePresence initial={false} mode="popLayout">
                {list.map((entry) => (
                  <ListItem key={entry.item.id} id={entry.item.id} highlighted={highlighted === entry.item.id}>
                    <SwipeCard
                      commitLabel={entry.item.recurrenceType === 'none' ? 'Completa' : 'Rinnova'}
                      onCommit={() => onCommit(entry)}
                      onSnooze={(days) => onSnooze(entry, days)}
                      onOpen={() => onOpen(entry)}
                    >
                      <CardBody entry={entry} space={spaces.get(entry.item.spaceId)} />
                    </SwipeCard>
                  </ListItem>
                ))}
              </AnimatePresence>
            </ul>
          </section>
        ),
      )}
    </div>
  );
}
