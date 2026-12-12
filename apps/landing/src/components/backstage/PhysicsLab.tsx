import { animate, motion, useMotionValue, useReducedMotion, useTransform } from 'motion/react';
import { useMemo, useState } from 'react';
import { decimal, integer } from '../../lib/format';
import {
  dampingRatio,
  overshoot,
  settlingTime,
  SPRING_NAMES,
  springPosition,
  SPRINGS,
  springTransition,
  type SpringName,
} from '../../lib/springs';
import { Pressable } from '../ui/bits';

const USES: Record<SpringName, string> = {
  snappy: 'Pressione delle card e ritorno dello swipe',
  fluid: 'Apertura di Magic Capture e dei mazzi',
  heavy: 'Superfici grandi: pannelli e linee lunghe',
  pop: 'Chip estratti dal testo, barra che si riempie',
  odometer: 'Cifre che ruotano come un contachilometri',
};

const WINDOW = 1.1; // seconds on the x axis
const WIDTH = 560;
const HEIGHT = 300;
const TOP = 1.28; // y domain: room for the overshoot
const x = (t: number) => (t / WINDOW) * WIDTH;
const y = (value: number) => HEIGHT - (value / TOP) * HEIGHT;

const path = (name: SpringName) => {
  const points: string[] = [];
  for (let i = 0; i <= 220; i += 1) {
    const t = (i / 220) * WINDOW;
    points.push(`${x(t).toFixed(1)},${y(springPosition(SPRINGS[name], t)).toFixed(1)}`);
  }
  return `M${points.join('L')}`;
};

/**
 * The five springs of the app: the chosen curve in gold, the others as
 * context. The puck runs the same constants through the same physics.
 */
export function PhysicsLab() {
  const [selected, setSelected] = useState<SpringName>('snappy');
  const [hover, setHover] = useState<number | null>(null);
  const reduceMotion = useReducedMotion() ?? false;
  const spring = SPRINGS[selected];
  const curves = useMemo(() => Object.fromEntries(SPRING_NAMES.map((name) => [name, path(name)])) as Record<SpringName, string>, []);
  const travel = useMotionValue(0);
  const left = useTransform(travel, (value) => `calc(${value * 100}% - ${value * 64}px)`);
  const [side, setSide] = useState(0);

  const launch = (name: SpringName, target = side === 0 ? 1 : 0) => {
    setSide(target);
    // Interruptible: a new launch keeps the current position and velocity.
    animate(travel, target, reduceMotion ? { duration: 0 } : { ...springTransition(name), velocity: travel.getVelocity() });
  };

  const zeta = dampingRatio(spring);
  const facts = [
    { term: 'massa', value: decimal(spring.mass, 2) },
    { term: 'rigidità', value: integer(spring.stiffness) },
    { term: 'smorzamento', value: integer(spring.damping) },
    { term: 'rapporto ζ', value: decimal(zeta, 2) },
    { term: 'assestamento all’1%', value: `${integer(settlingTime(spring) * 1000)} ms` },
    { term: 'oltre il bersaglio', value: `${decimal(overshoot(spring) * 100, 1)}%` },
  ];
  const probe = hover ?? null;

  return (
    <div className="card overflow-hidden" data-testid="physics-lab">
      <div role="group" aria-label="Molle di FARO" className="grid gap-px border-b border-hairline bg-hairline sm:grid-cols-2 lg:grid-cols-5">
        {SPRING_NAMES.map((name) => (
          <button
            key={name}
            type="button"
            aria-pressed={name === selected}
            onClick={() => {
              setSelected(name);
              launch(name);
            }}
            className={`relative bg-raised p-4 text-left transition-colors md:p-5 ${name === selected ? '' : 'hover:bg-raised-2'}`}
          >
            {name === selected && <motion.span layoutId="spring-tab" transition={springTransition('snappy')} className="absolute inset-x-0 top-0 h-[3px] bg-gold" />}
            <span className={`num block text-[15px] font-bold ${name === selected ? 'text-gold-ink' : ''}`}>{name}</span>
            <span className="mt-1.5 block text-[12.5px] leading-snug text-ink-2">{USES[name]}</span>
          </button>
        ))}
      </div>

      <div className="grid lg:grid-cols-[1.35fr_1fr]">
        <figure className="m-0 p-5 md:p-8">
          <figcaption className="mb-4 flex flex-wrap items-baseline justify-between gap-2 text-[13px]">
            <span className="font-bold">Risposta della molla nel tempo</span>
            <span className="num text-[12px] text-ink-2" data-testid="spring-probe">
              {probe === null ? 'tocca il grafico per leggere i valori' : `${integer(probe * 1000)} ms · ${decimal(springPosition(spring, probe) * 100, 1)}%`}
            </span>
          </figcaption>
          <svg
            viewBox={`0 0 ${WIDTH} ${HEIGHT + 26}`}
            role="img"
            aria-label={`Curva della molla ${selected}: raggiunge il bersaglio e si assesta in ${integer(settlingTime(spring) * 1000)} millisecondi`}
            className="h-auto w-full touch-pan-y overflow-visible"
            onPointerMove={(event) => {
              const box = event.currentTarget.getBoundingClientRect();
              setHover(Math.min(Math.max(((event.clientX - box.left) / box.width) * WINDOW, 0), WINDOW));
            }}
            onPointerLeave={() => setHover(null)}
          >
            <line x1={0} x2={WIDTH} y1={HEIGHT} y2={HEIGHT} stroke="var(--border-hairline)" />
            <line x1={0} x2={WIDTH} y1={y(1)} y2={y(1)} stroke="var(--text-secondary)" strokeWidth={1.5} strokeDasharray="6 4" opacity={0.7} />
            <text x={WIDTH} y={y(1) - 8} textAnchor="end" className="fill-ink-2 text-[11px] font-semibold">
              bersaglio
            </text>
            {[0, 0.25, 0.5, 0.75, 1].map((t) => (
              <text key={t} x={x(t)} y={HEIGHT + 18} textAnchor={t === 0 ? 'start' : 'middle'} className="num fill-ink-2 text-[10.5px]">
                {integer(t * 1000)} ms
              </text>
            ))}
            {SPRING_NAMES.filter((name) => name !== selected).map((name) => (
              <path key={name} d={curves[name]} fill="none" stroke="var(--text-muted)" strokeWidth={1.25} opacity={0.5} />
            ))}
            <motion.path
              key={selected}
              d={curves[selected]}
              fill="none"
              stroke="var(--beacon-gold)"
              strokeWidth={2.5}
              strokeLinecap="round"
              strokeLinejoin="round"
              initial={{ pathLength: reduceMotion ? 1 : 0 }}
              animate={{ pathLength: 1 }}
              transition={{ duration: reduceMotion ? 0 : 0.7, ease: 'easeOut' }}
            />
            {probe !== null && (
              <g aria-hidden="true">
                <line x1={x(probe)} x2={x(probe)} y1={0} y2={HEIGHT} stroke="var(--text-primary)" opacity={0.3} />
                <circle cx={x(probe)} cy={y(springPosition(spring, probe))} r={6} fill="var(--beacon-gold)" stroke="var(--bg-elevated-1)" strokeWidth={2} />
              </g>
            )}
          </svg>
        </figure>

        <div className="flex flex-col justify-between gap-8 border-t border-hairline bg-page/45 p-5 md:p-8 lg:border-t-0 lg:border-l">
          <dl className="grid grid-cols-2 gap-x-6 gap-y-5">
            {facts.map((fact) => (
              <div key={fact.term}>
                <dt className="text-[12px] text-ink-2">{fact.term}</dt>
                <dd className="num mt-1 text-[19px] font-bold" data-testid={`spring-${fact.term.split(' ')[0]}`}>
                  {fact.value}
                </dd>
              </div>
            ))}
          </dl>
          <div>
            <div className="relative h-16 rounded-full bg-raised-2 ring-1 ring-hairline ring-inset">
              <motion.div
                aria-hidden="true"
                data-testid="spring-puck"
                className="absolute top-1 size-14 rounded-full bg-linear-to-br from-gold to-[color-mix(in_srgb,var(--beacon-gold)_60%,var(--status-action-window))] shadow-[0_10px_24px_-8px_color-mix(in_srgb,var(--beacon-gold)_70%,transparent)]"
                style={{ left, marginLeft: 4 }}
              />
            </div>
            <Pressable onClick={() => launch(selected)} className="mt-4 h-12 w-full rounded-[14px] bg-raised-2 text-[14px] font-bold ring-1 ring-hairline ring-inset hover:bg-raised">
              Lancia <span className="num">{selected}</span>
            </Pressable>
            <p className="mt-3 text-[12.5px] leading-relaxed text-ink-2">Premi di nuovo a metà corsa: la molla riparte da dov’è, con la velocità che ha.</p>
          </div>
        </div>
      </div>
    </div>
  );
}
