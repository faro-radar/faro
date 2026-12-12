import { ChevronDown, LifeBuoy, Plane } from 'lucide-react';
import { motion, type MotionStyle } from 'motion/react';
import { useState, type CSSProperties, type PointerEvent } from 'react';
import { shortDate } from '../../lib/format';
import { springTransition } from '../../lib/springs';
import type { Category, DemoVault } from '../../lib/types';
import { StatusPill } from '../ui/bits';
import { CATEGORY } from '../ui/category';
import { statusInk } from '../ui/DualZoneBar';
import type { RadarEntry } from './PhoneRadar';

const CARD = 86;
const PEEK = 11;
const GAP = 8;
/** Depth of the collapsed deck, front card first (as WalletCardStack). */
const SCALE = [1, 0.97, 0.94];

/** Moves the foil sheen under the pointer. */
const tilt = (event: PointerEvent<HTMLElement>) => {
  const box = event.currentTarget.getBoundingClientRect();
  event.currentTarget.style.setProperty('--tilt', `${((event.clientX - box.left) / box.width) * 100}%`);
};

interface DeckProps {
  category: Category;
  entries: RadarEntry[];
  open: boolean;
  onToggle: () => void;
}

/** Wallet-style deck: fans out with the `fluid` spring. */
function Deck({ category, entries, open, onToggle }: DeckProps) {
  const { label, icon: Icon, color } = CATEGORY[category];
  const peeking = Math.min(entries.length, 3) - 1;
  const height = open ? entries.length * (CARD + GAP) - GAP : CARD + peeking * PEEK;
  return (
    <section className="px-3 pt-3">
      <button
        type="button"
        aria-expanded={open}
        aria-label={`${label}, ${entries.length === 1 ? '1 scheda' : `${entries.length} schede`}`}
        onClick={onToggle}
        className="mb-1 flex min-h-11 w-full items-center gap-2.5 px-1 text-left"
      >
        <span
          className="grid size-7 place-items-center rounded-[9px]"
          style={{ color, backgroundColor: `color-mix(in srgb, ${color} 16%, transparent)` }}
        >
          <Icon size={14} aria-hidden="true" />
        </span>
        <span className="flex-1 text-[13px] font-bold">{label}</span>
        <span className="num text-[11px] font-semibold text-ink-2">{entries.length}</span>
        <motion.span animate={{ rotate: open ? 180 : 0 }} transition={springTransition('fluid')} className="text-ink-2">
          <ChevronDown size={15} aria-hidden="true" />
        </motion.span>
      </button>
      <motion.div className="relative" initial={false} animate={{ height }} transition={springTransition('fluid')}>
        {entries.map(({ item, horizon }, index) => {
          const depth = Math.min(index, 2);
          return (
            <motion.article
              key={item.id}
              aria-hidden={!open && index > 0}
              onPointerMove={tilt}
              className="foil absolute inset-x-0 flex items-center justify-between rounded-[18px] border border-hairline px-3.5 shadow-(--shadow-card)"
              style={{ '--accent': color, height: CARD, zIndex: entries.length - index, transformOrigin: 'top center' } as MotionStyle}
              initial={false}
              animate={{
                y: open ? index * (CARD + GAP) : depth * PEEK,
                scale: open ? 1 : (SCALE[depth] ?? 1),
                opacity: !open && index > 2 ? 0 : 1,
              }}
              transition={springTransition('fluid')}
            >
              <div className="min-w-0">
                <p className="truncate text-[13px] font-bold">{item.title}</p>
                <StatusPill status={horizon.status} className="mt-1.5 !px-2 !py-[3px] !text-[9.5px]" />
              </div>
              <div className="shrink-0 pl-2 text-right">
                <p className="eyebrow !text-[8.5px]">Scadenza</p>
                <p className="num mt-1 text-[11.5px] font-semibold" style={{ color: statusInk[horizon.status] }}>
                  {shortDate(item.dueDate)}
                </p>
              </div>
            </motion.article>
          );
        })}
      </motion.div>
    </section>
  );
}

export function PhoneVault({ vault, entries }: { vault: DemoVault; entries: RadarEntry[] }) {
  const [open, setOpen] = useState<Category | null>(null);
  const decks = new Map<Category, RadarEntry[]>();
  for (const entry of entries) {
    const deck = decks.get(entry.item.category);
    if (deck) deck.push(entry);
    else decks.set(entry.item.category, [entry]);
  }
  const packed = (flag: string) => vault.items.filter((item) => (item['packFlags'] as string[]).includes(flag)).length;
  const packs = [
    { name: 'Travel Pack', icon: Plane, color: 'var(--cat-identity)', count: packed('travel') },
    { name: 'Emergency Pack', icon: LifeBuoy, color: 'var(--status-urgent)', count: packed('emergency') },
  ];
  return (
    <div data-phone-scroll className="no-scrollbar h-full overflow-y-auto overscroll-contain pt-12 pb-24">
      <p className="display px-4 text-[24px]">Vault</p>
      <div className="mt-3 grid grid-cols-2 gap-2 px-3">
        {packs.map(({ name, icon: Icon, color, count }) => (
          <div
            key={name}
            onPointerMove={tilt}
            className="foil h-[98px] rounded-[18px] border border-hairline p-3"
            style={{ '--accent': color } as CSSProperties}
          >
            <Icon size={17} style={{ color }} aria-hidden="true" />
            <p className="mt-5 text-[12.5px] font-bold">{name}</p>
            <p className="text-[10px] text-ink-2">{count === 1 ? '1 scheda' : `${count} schede`} · offline</p>
          </div>
        ))}
      </div>
      {[...decks].map(([category, deck]) => (
        <Deck
          key={category}
          category={category}
          entries={deck}
          open={open === category}
          onToggle={() => setOpen((current) => (current === category ? null : category))}
        />
      ))}
    </div>
  );
}
