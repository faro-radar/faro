import { motion, useReducedMotion } from 'motion/react';
import { springTransition } from '../../lib/springs';
import type { Horizon, HorizonStatus } from '../../lib/types';

export const statusLabel: Record<HorizonStatus, string> = {
  expired: 'Scaduto',
  urgent: 'Urgente',
  action_window: 'Finestra aperta',
  approaching: 'In arrivo',
  calm: 'Sereno',
  resolved: 'Risolto',
};

/** Mark colour (fills, dots). */
export const statusColor: Record<HorizonStatus, string> = {
  expired: 'var(--status-urgent)',
  urgent: 'var(--status-urgent)',
  action_window: 'var(--status-action-window)',
  approaching: 'var(--status-approaching)',
  calm: 'var(--status-calm)',
  resolved: 'var(--text-muted)',
};

/** Text-safe version of the same colour. */
export const statusInk: Record<HorizonStatus, string> = {
  expired: 'var(--urgent-ink)',
  urgent: 'var(--urgent-ink)',
  action_window: 'var(--window-ink)',
  approaching: 'var(--approaching-ink)',
  calm: 'var(--calm-ink)',
  resolved: 'var(--text-secondary)',
};

interface Props {
  horizon: Pick<Horizon, 'progressRatio' | 'actionZoneStartRatio' | 'status'>;
  height?: number;
  className?: string;
  /** The surrounding text already says it all: hide the bar from readers. */
  decorative?: boolean;
}

/** Safe zone + hatched Action Window, with the "today" cursor. */
export function DualZoneBar({ horizon, height = 8, className = '', decorative = false }: Props) {
  const reduceMotion = useReducedMotion() ?? false;
  const color = statusColor[horizon.status];
  const progress = Math.min(Math.max(horizon.progressRatio, 0), 1) * 100;
  const zone = Math.min(Math.max(horizon.actionZoneStartRatio, 0), 1) * 100;
  const spring = reduceMotion ? { duration: 0 } : springTransition('fluid');
  return (
    <div
      {...(decorative
        ? { 'aria-hidden': true }
        : { role: 'img', 'aria-label': `Ciclo al ${Math.round(progress)}%, finestra d’azione dal ${Math.round(zone)}%` })}
      className={`relative w-full ${className}`}
      style={{ height: height + 8 }}
    >
      <div className="absolute inset-x-0 top-1 overflow-hidden rounded-full bg-raised-2 ring-1 ring-hairline ring-inset" style={{ height }}>
        <motion.div
          className="hatch absolute inset-y-0 right-0"
          style={{ color, backgroundColor: `color-mix(in srgb, ${color} 16%, transparent)` }}
          initial={false}
          animate={{ left: `${zone}%` }}
          transition={spring}
        />
        <motion.div
          className="absolute inset-y-0 left-0 bg-ink-2/55"
          initial={{ width: 0 }}
          animate={{ width: `${Math.min(progress, zone)}%` }}
          transition={spring}
        />
        <motion.div
          className="absolute inset-y-0"
          style={{ backgroundColor: color }}
          initial={{ left: `${zone}%`, width: 0 }}
          animate={{ left: `${zone}%`, width: `${Math.max(progress - zone, 0)}%` }}
          transition={spring}
        />
      </div>
      <motion.div
        className="absolute top-0 w-[1.5px]"
        style={{ height: height + 8, backgroundColor: color }}
        initial={false}
        animate={{ left: `${zone}%` }}
        transition={spring}
      />
      <motion.div
        className="absolute rounded-full border-ink"
        style={{
          backgroundColor: color,
          width: height + 5,
          height: height + 5,
          top: 1.5,
          marginLeft: -(height + 5) / 2,
          borderWidth: Math.max(2, height * 0.32),
        }}
        initial={{ left: '0%' }}
        animate={{ left: `${Math.min(Math.max(progress, 1.5), 98.5)}%` }}
        transition={spring}
      />
    </div>
  );
}
