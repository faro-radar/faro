import { motion } from 'motion/react';
import type { ComponentProps, ReactNode } from 'react';
import { springTransition } from '../../lib/springs';
import type { HorizonStatus } from '../../lib/types';
import { statusColor, statusInk, statusLabel } from './DualZoneBar';

/** Numbered section opener, instrument style: index, hairline, title, lead. */
export function SectionHeading({ index, label, title, children }: { index: string; label: string; title: ReactNode; children?: ReactNode }) {
  return (
    <header className="mb-12 md:mb-16">
      <div className="mb-8 flex items-center gap-4">
        <span className="num text-xs font-semibold text-beacon-ink">{index}</span>
        <span className="eyebrow">{label}</span>
        <span aria-hidden="true" className="h-px flex-1 bg-hairline" />
      </div>
      <div className="grid gap-x-12 gap-y-5 lg:grid-cols-[7fr_5fr] lg:items-end">
        <h2 className="display text-[clamp(2rem,5.2vw,3.6rem)]">{title}</h2>
        {children && <div className="max-w-[58ch] text-[1.02rem] leading-relaxed text-ink-2">{children}</div>}
      </div>
    </header>
  );
}

export function StatusPill({ status, className = '' }: { status: HorizonStatus; className?: string }) {
  return (
    <span
      className={`inline-flex shrink-0 items-center gap-1.5 rounded-full px-2.5 py-1 text-[11px] leading-none font-bold ${className}`}
      style={{ color: statusInk[status], backgroundColor: `color-mix(in srgb, ${statusColor[status]} 14%, transparent)` }}
    >
      <span aria-hidden="true" className="size-1.5 rounded-full" style={{ backgroundColor: statusColor[status] }} />
      {statusLabel[status]}
    </span>
  );
}

/** Button that scales to 0.972 with the app's `snappy` spring. */
export function Pressable({ className = '', ...props }: ComponentProps<typeof motion.button>) {
  return <motion.button type="button" whileTap={{ scale: 0.972 }} transition={springTransition('snappy')} className={className} {...props} />;
}

/** Segmented control with a physical sliding pill. */
export function Segmented<T extends string>({
  options,
  value,
  onChange,
  label,
  id,
  size = 'md',
}: {
  options: readonly { value: T; label: string }[];
  value: T;
  onChange: (value: T) => void;
  label: string;
  id: string;
  size?: 'sm' | 'md';
}) {
  return (
    <div role="group" aria-label={label} className="inline-flex max-w-full rounded-full bg-raised-2 p-1 ring-1 ring-hairline ring-inset">
      {options.map((option) => {
        const selected = option.value === value;
        return (
          <button
            key={option.value}
            type="button"
            aria-pressed={selected}
            onClick={() => onChange(option.value)}
            className={`relative rounded-full font-bold whitespace-nowrap transition-colors ${size === 'sm' ? 'min-h-9 px-3 text-xs' : 'min-h-11 px-3 text-[13px] sm:px-4 sm:text-sm'} ${selected ? 'text-ink' : 'text-ink-2 hover:text-ink'}`}
          >
            {selected && (
              <motion.span
                layoutId={`segmented-${id}`}
                transition={springTransition('snappy')}
                className="absolute inset-0 rounded-full bg-raised shadow-sm ring-1 ring-hairline"
              />
            )}
            <span className="relative">{option.label}</span>
          </button>
        );
      })}
    </div>
  );
}
