import { ChartColumn, Plus, Radar, WalletCards } from 'lucide-react';
import { animate, AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { FaroEngine } from '../../lib/engine';
import { addDays } from '../../lib/format';
import { springTransition } from '../../lib/springs';
import type { DemoVault, Horizon } from '../../lib/types';
import { PhonePulse } from './PhonePulse';
import { PhoneRadar, type RadarEntry } from './PhoneRadar';
import { PhoneVault } from './PhoneVault';
import { PhoneToast } from './SwipeCard';

const TABS = [
  { id: 'radar', label: 'Radar', icon: Radar },
  { id: 'vault', label: 'Archivio', icon: WalletCards },
  { id: 'pulse', label: 'Spese', icon: ChartColumn },
] as const;
type PhoneTab = (typeof TABS)[number]['id'];

const RANK: Record<Horizon['status'], number> = {
  urgent: 0,
  expired: 1,
  action_window: 2,
  approaching: 3,
  calm: 4,
  resolved: 5,
};

interface Props {
  engine: FaroEngine;
  vault: DemoVault;
  /** Item picked on the hero horizon (`pick` makes repeated picks distinct). */
  focus: { id: number; pick: number } | null;
}

/**
 * A working miniature of the app. Swiping re-evaluates the item with the Rust
 * engine: a snoozed card really changes status and moves down the list.
 */
export function Phone({ engine, vault, focus }: Props) {
  const [tab, setTab] = useState<PhoneTab>('radar');
  const [done, setDone] = useState<ReadonlySet<number>>(new Set());
  const [snoozed, setSnoozed] = useState<ReadonlyMap<number, string>>(new Map());
  const [toast, setToast] = useState<{ text: string; undo: () => void } | null>(null);
  const [highlighted, setHighlighted] = useState<number | null>(null);
  const screen = useRef<HTMLDivElement>(null);
  const reduceMotion = useReducedMotion() ?? false;

  const all = useMemo<RadarEntry[]>(() => {
    const horizons = new Map(vault.horizons.map((h) => [h.itemId, h]));
    const entries: RadarEntry[] = [];
    for (const item of vault.items) {
      const until = snoozed.get(item.id);
      const horizon = until ? engine.evaluate({ ...item, snoozedUntil: until }, vault.today) : horizons.get(item.id);
      if (horizon) entries.push({ item, horizon });
    }
    return entries.sort(
      (a, b) => RANK[a.horizon.status] - RANK[b.horizon.status] || a.horizon.daysUntilFocus - b.horizon.daysUntilFocus,
    );
  }, [engine, vault, snoozed]);
  const entries = all.filter((entry) => !done.has(entry.item.id));

  const reveal = useCallback(
    (id: number) => {
      setHighlighted(id);
      const card = screen.current?.querySelector(`#phone-item-${id}`);
      const list = card?.closest('[data-phone-scroll]');
      if (!card || !list) return;
      const top = card.getBoundingClientRect().top - list.getBoundingClientRect().top + list.scrollTop - 170;
      const target = Math.min(Math.max(top, 0), list.scrollHeight - list.clientHeight);
      // Driven by the app's spring: native smooth scrolling may be dropped by
      // a busy browser. The visitor can take over at any moment.
      const scroll = animate(list.scrollTop, target, {
        ...(reduceMotion ? { duration: 0 } : springTransition('heavy')),
        onUpdate: (value) => {
          list.scrollTop = value;
        },
      });
      const stop = () => scroll.stop();
      list.addEventListener('wheel', stop, { once: true, passive: true });
      list.addEventListener('pointerdown', stop, { once: true, passive: true });
    },
    [reduceMotion],
  );

  useEffect(() => {
    if (!focus) return;
    setTab('radar');
    // The radar tab may need a couple of frames to mount first.
    const open = setTimeout(() => reveal(focus.id), 220);
    const fade = setTimeout(() => setHighlighted(null), 2800);
    return () => {
      clearTimeout(open);
      clearTimeout(fade);
    };
  }, [focus, reveal]);

  const commit = ({ item }: RadarEntry) => {
    setDone((current) => new Set(current).add(item.id));
    setToast({
      text: item.recurrenceType === 'none' ? `${item.title}: completato` : `${item.title}: ciclo archiviato`,
      undo: () => {
        setDone((current) => new Set([...current].filter((id) => id !== item.id)));
        setToast(null);
      },
    });
  };

  const snooze = ({ item }: RadarEntry, days: number) => {
    setSnoozed((current) => new Map(current).set(item.id, addDays(vault.today, days)));
    setToast({
      text: `Posticipato di ${days} ${days === 1 ? 'giorno' : 'giorni'}`,
      undo: () => {
        setSnoozed((current) => new Map([...current].filter(([id]) => id !== item.id)));
        setToast(null);
      },
    });
  };

  return (
    <div className="relative w-full max-w-[320px]" data-testid="hero-phone">
      <div className="rounded-[56px] bg-linear-to-b from-[#3b414b] via-[#1b1f26] to-[#2c313a] p-[3px] shadow-[0_50px_100px_-30px_rgba(0,0,0,0.65)]">
        <div className="rounded-[53px] bg-black p-[9px]">
          <div ref={screen} className="relative h-[640px] overflow-hidden rounded-[44px] bg-[linear-gradient(180deg,var(--sky-top),var(--sky-mid)_55%,var(--sky-bottom))] text-ink">
            <div
              aria-hidden="true"
              className="absolute inset-x-0 top-0 z-20 flex h-11 items-center justify-between bg-linear-to-b from-[var(--sky-top)] via-[color-mix(in_srgb,var(--sky-top)_80%,transparent)] to-transparent px-6 text-[12px] font-bold"
            >
              <span className="num">9:41</span>
              <span className="absolute top-2 left-1/2 h-[24px] w-[84px] -translate-x-1/2 rounded-full bg-black" />
              <span className="text-[10px] text-ink-2">offline</span>
            </div>
            {/* Cross-fade: the panels overlap, so nothing waits for an exit to finish. */}
            <AnimatePresence initial={false}>
              <motion.div
                key={tab}
                role="tabpanel"
                id={`phone-panel-${tab}`}
                aria-label={TABS.find((t) => t.id === tab)?.label}
                className="absolute inset-0"
                initial={{ opacity: 0, y: reduceMotion ? 0 : 10 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0 }}
                transition={{ duration: 0.16 }}
              >
                {tab === 'radar' && (
                  <PhoneRadar
                    vault={vault}
                    entries={entries}
                    highlighted={highlighted}
                    onCommit={commit}
                    onSnooze={snooze}
                    onOpen={({ item }) => reveal(item.id)}
                  />
                )}
                {tab === 'vault' && <PhoneVault vault={vault} entries={entries} />}
                {tab === 'pulse' && <PhonePulse vault={vault} />}
              </motion.div>
            </AnimatePresence>
            <AnimatePresence>{toast && <PhoneToast key={toast.text} message={toast.text} onUndo={toast.undo} onExpire={() => setToast(null)} />}</AnimatePresence>
            <div
              aria-hidden="true"
              className="pointer-events-none absolute inset-x-0 bottom-0 z-10 h-28 bg-linear-to-t from-[var(--sky-bottom)] via-[color-mix(in_srgb,var(--sky-bottom)_85%,transparent)] to-transparent"
            />
            <div className="absolute inset-x-3 bottom-3 z-20 flex h-[60px] items-center rounded-full border border-hairline bg-glass px-2 backdrop-blur-xl">
              <div role="tablist" aria-label="Schede dell’app" className="flex flex-1">
                {TABS.map(({ id, label, icon: Icon }) => (
                  <button
                    key={id}
                    type="button"
                    role="tab"
                    aria-selected={tab === id}
                    aria-controls={`phone-panel-${id}`}
                    aria-label={label}
                    onClick={() => setTab(id)}
                    className={`relative grid h-11 flex-1 place-items-center rounded-full transition-colors ${tab === id ? 'text-beacon-ink' : 'text-ink-2 hover:text-ink'}`}
                  >
                    <Icon size={20} aria-hidden="true" />
                    {tab === id && (
                      <motion.span
                        layoutId="phone-dock"
                        transition={springTransition('snappy')}
                        className="absolute bottom-0.5 h-[3px] w-4 rounded-full bg-beacon"
                      />
                    )}
                  </button>
                ))}
              </div>
              <a
                href="#come-funziona"
                aria-label="Aggiungi una scadenza nel playground"
                className="grid size-12 shrink-0 place-items-center rounded-full gel text-on-beacon shadow-[0_8px_22px_-4px_color-mix(in_srgb,var(--beacon)_60%,transparent)]"
              >
                <Plus size={22} aria-hidden="true" />
              </a>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
