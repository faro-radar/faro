import { AlarmClock, Check } from 'lucide-react';
import { animate, motion, useMotionValue, useReducedMotion, useTransform } from 'motion/react';
import { useEffect, useRef, useState, type KeyboardEvent, type PointerEvent, type ReactNode } from 'react';
import { springTransition } from '../../lib/springs';

// Same thresholds as FaroMotion in the app.
const COMMIT = 96;
const SNOOZE = [
  { at: -72, days: 1 },
  { at: -132, days: 3 },
  { at: -192, days: 7 },
] as const;

/** 1:1 up to the threshold, then rubber-banding at 0.35. */
function resist(raw: number): number {
  const deepest = SNOOZE[2].at;
  if (raw > COMMIT) return COMMIT + (raw - COMMIT) * 0.35;
  if (raw < deepest) return deepest + (raw - deepest) * 0.35;
  return raw;
}

interface Props {
  children: ReactNode;
  commitLabel: string;
  onCommit: () => void;
  onSnooze: (days: number) => void;
  onOpen: () => void;
}

interface Drag {
  id: number;
  startX: number;
  lastX: number;
  lastT: number;
  velocity: number;
  moved: boolean;
}

export function SwipeCard({ children, commitLabel, onCommit, onSnooze, onOpen }: Props) {
  const x = useMotionValue(0);
  const reduceMotion = useReducedMotion() ?? false;
  const drag = useRef<Drag | null>(null);
  const [armed, setArmed] = useState(false);
  const [notch, setNotch] = useState(-1);
  const check = useTransform(x, [0, COMMIT], [0, 1], { clamp: true });
  const rightOpacity = useTransform(x, [0, 12], [0, 1]);
  const leftOpacity = useTransform(x, [-12, 0], [1, 0]);

  const settle = (velocity: number) => {
    setArmed(false);
    setNotch(-1);
    animate(x, 0, reduceMotion ? { duration: 0 } : { ...springTransition('snappy'), velocity });
  };

  const onPointerDown = (event: PointerEvent<HTMLDivElement>) => {
    if (event.button !== 0) return;
    drag.current = {
      id: event.pointerId,
      startX: event.clientX,
      lastX: event.clientX,
      lastT: event.timeStamp,
      velocity: 0,
      moved: false,
    };
  };

  const onPointerMove = (event: PointerEvent<HTMLDivElement>) => {
    const state = drag.current;
    if (!state || state.id !== event.pointerId) return;
    const raw = event.clientX - state.startX;
    if (!state.moved) {
      if (Math.abs(raw) < 6) return;
      state.moved = true;
      event.currentTarget.setPointerCapture(event.pointerId);
    }
    const dt = Math.max(event.timeStamp - state.lastT, 1);
    state.velocity = ((event.clientX - state.lastX) / dt) * 1000;
    state.lastX = event.clientX;
    state.lastT = event.timeStamp;
    const value = resist(raw);
    x.set(value);
    setArmed(value >= COMMIT);
    setNotch(SNOOZE.findLastIndex((step) => value <= step.at));
  };

  const onPointerUp = (event: PointerEvent<HTMLDivElement>) => {
    const state = drag.current;
    if (!state || state.id !== event.pointerId) return;
    drag.current = null;
    if (!state.moved) {
      onOpen();
      return;
    }
    const days = SNOOZE[notch]?.days;
    const commit = armed;
    settle(Math.min(Math.max(state.velocity, -6000), 6000));
    if (commit) onCommit();
    else if (days) onSnooze(days);
  };

  const onPointerCancel = () => {
    const moved = drag.current?.moved;
    drag.current = null;
    if (moved) settle(0);
  };

  const onKeyDown = (event: KeyboardEvent) => {
    if (event.key === 'ArrowRight') onCommit();
    else if (event.key === 'ArrowLeft') onSnooze(3);
    else if (event.key === 'Enter' || event.key === ' ') onOpen();
    else return;
    event.preventDefault();
  };

  return (
    <div className="relative overflow-hidden rounded-[18px]">
      <motion.div
        aria-hidden="true"
        style={{ opacity: rightOpacity }}
        className={`absolute inset-0 flex items-center gap-2 pl-4 text-[13px] font-bold ${armed ? 'bg-calm text-on-emerald' : 'bg-calm/30 text-ink'}`}
      >
        <svg
          viewBox="0 0 22 22"
          className="size-5 fill-none stroke-current"
          strokeWidth={2.6}
          strokeLinecap="round"
          strokeLinejoin="round"
        >
          <motion.path d="M4 11.9 9.2 16.7 18.5 5.7" style={{ pathLength: check }} />
        </svg>
        {commitLabel}
      </motion.div>
      <motion.div
        aria-hidden="true"
        style={{ opacity: leftOpacity }}
        className="absolute inset-0 flex items-center justify-end gap-1.5 bg-raised-2 pr-3 text-ink-2"
      >
        {[2, 1, 0].map((index) => {
          const step = SNOOZE[index as 0 | 1 | 2];
          return (
            <span
              key={step.days}
              className={`num rounded-full px-2 py-1 text-[11px] font-bold transition-transform ${notch >= index ? 'scale-112 bg-approaching text-on-gold' : 'bg-raised text-ink'}`}
            >
              +{step.days}g
            </span>
          );
        })}
        <AlarmClock size={15} />
      </motion.div>
      <motion.div
        role="button"
        tabIndex={0}
        aria-description={`Freccia destra: ${commitLabel.toLowerCase()}. Freccia sinistra: posticipa di 3 giorni.`}
        style={{ x }}
        className="relative cursor-grab touch-pan-y rounded-[18px] border border-hairline bg-raised p-3 select-none active:cursor-grabbing"
        onPointerDown={onPointerDown}
        onPointerMove={onPointerMove}
        onPointerUp={onPointerUp}
        onPointerCancel={onPointerCancel}
        onKeyDown={onKeyDown}
      >
        {children}
      </motion.div>
    </div>
  );
}

const TOAST_MS = 8_000;

/** Confirmation inside the phone. The countdown stops while it is in use. */
export function PhoneToast({ message, onUndo, onExpire }: { message: string; onUndo: () => void; onExpire: () => void }) {
  const [held, setHeld] = useState(false);
  const expire = useRef(onExpire);
  expire.current = onExpire;
  useEffect(() => {
    if (held) return;
    const timer = setTimeout(() => expire.current(), TOAST_MS);
    return () => clearTimeout(timer);
  }, [held]);
  return (
    <motion.div
      role="status"
      initial={{ opacity: 0, y: 14, scale: 0.96 }}
      animate={{ opacity: 1, y: 0, scale: 1 }}
      exit={{ opacity: 0, y: 8 }}
      transition={springTransition('snappy')}
      onPointerEnter={() => setHeld(true)}
      onPointerLeave={() => setHeld(false)}
      onFocus={() => setHeld(true)}
      onBlur={() => setHeld(false)}
      className="absolute inset-x-3 bottom-[84px] z-30 flex items-center gap-2 rounded-[14px] border border-hairline bg-raised-2 py-1 pr-1 pl-3 text-[12px] font-semibold shadow-(--shadow-card)"
    >
      <Check size={14} className="shrink-0 text-calm-ink" aria-hidden="true" />
      <span className="flex-1 py-2">{message}</span>
      <button type="button" onClick={onUndo} className="min-h-9 rounded-[10px] px-2.5 font-bold text-gold-ink hover:bg-raised">
        Annulla
      </button>
    </motion.div>
  );
}
