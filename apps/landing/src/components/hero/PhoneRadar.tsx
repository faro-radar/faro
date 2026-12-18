import { PiggyBank, TrendingUp, Undo2 } from 'lucide-react';
import { AnimatePresence, motion, useIsPresent } from 'motion/react';
import { useRef, type ReactNode, type Ref } from 'react';
import { money } from '../../lib/format';
import { springTransition } from '../../lib/springs';
import type { DemoVault, Horizon, Item } from '../../lib/types';
import { CategoryBadge } from '../ui/category';
import { StatusPill } from '../ui/bits';
import { DualZoneBar, statusInk } from '../ui/DualZoneBar';
import { HorizonCanvas, nodePosition, toneToken } from '../ui/HorizonCanvas';
import { RollingNumber } from '../ui/RollingNumber';
import { SwipeCard } from './SwipeCard';

const HEADER_WIDTH = 296;
const HEADER_HEIGHT = 176;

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
              <TrendingUp size={11} aria-hidden="true" /> Promo Cliff +{money(jump)}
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
    { title: 'Finestra aperta — agisci ora', list: acting },
    { title: 'Sull’orizzonte', list: upcoming },
  ];

  return (
    <div ref={scroller} data-phone-scroll className="no-scrollbar h-full overflow-y-auto overscroll-contain pb-24">
      <div className="relative" style={{ height: HEADER_HEIGHT }}>
        <HorizonCanvas tone={summary.tone} maxPixelRatio={2} collapse={() => (scroller.current?.scrollTop ?? 0) / 320} />
        <svg
          aria-hidden="true"
          className="absolute inset-0 h-full w-full"
          viewBox={`0 0 ${HEADER_WIDTH} ${HEADER_HEIGHT}`}
          preserveAspectRatio="none"
        >
          {vault.radar.map((node) => {
            const { x, y } = nodePosition(HEADER_WIDTH, HEADER_HEIGHT, 0, node.t, node.lane * 0.4);
            const color = `var(${toneToken[node.status]})`;
            const radius = 2.2 + 1.5 * node.weight;
            return (
              <g key={node.itemId}>
                <circle cx={x} cy={y} r={radius * 2.6} fill={color} opacity={0.16} />
                <circle cx={x} cy={y} r={radius} fill={color} stroke="rgb(255 255 255 / 0.85)" strokeWidth={1.2} />
              </g>
            );
          })}
        </svg>
        <div className="absolute inset-x-4 top-11">
          <p className="display text-[22px]">{summary.headline}</p>
          <p className="mt-1 text-[11px] font-semibold" style={{ color: statusInk[summary.tone] }}>
            {summary.actionWindowCount} finestre aperte · {summary.approachingCount} in arrivo · {summary.calmCount} serene
          </p>
        </div>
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
