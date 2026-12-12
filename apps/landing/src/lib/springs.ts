import motionTokens from '@mobile/lib/motion/motion_tokens.dart?raw';

export interface Spring {
  name: SpringName;
  mass: number;
  stiffness: number;
  damping: number;
}

export const SPRING_NAMES = ['snappy', 'fluid', 'heavy', 'pop', 'odometer'] as const;
export type SpringName = (typeof SPRING_NAMES)[number];

/**
 * The physical constants are read from the Dart source of the app
 * (`apps/mobile/lib/motion/motion_tokens.dart`): the page always animates with
 * the values the phone uses, and the build breaks if one disappears.
 */
function parse(name: SpringName): Spring {
  const match = new RegExp(
    `static const ${name} = SpringDescription\\(mass: ([\\d.]+), stiffness: ([\\d.]+), damping: ([\\d.]+)\\)`,
  ).exec(motionTokens);
  if (!match) throw new Error(`Spring "${name}" not found in motion_tokens.dart`);
  return { name, mass: Number(match[1]), stiffness: Number(match[2]), damping: Number(match[3]) };
}

export const SPRINGS = Object.fromEntries(SPRING_NAMES.map((name) => [name, parse(name)])) as Record<SpringName, Spring>;

/** Transition object for `motion`, same physics as Flutter's SpringSimulation. */
export const springTransition = (name: SpringName) => {
  const { mass, stiffness, damping } = SPRINGS[name];
  return { type: 'spring', mass, stiffness, damping } as const;
};

export const dampingRatio = ({ mass, stiffness, damping }: Spring) => damping / (2 * Math.sqrt(stiffness * mass));

/** Closed-form position at `t` seconds of a unit step (0 → 1) at rest. */
export function springPosition(spring: Spring, t: number): number {
  const omega = Math.sqrt(spring.stiffness / spring.mass);
  const zeta = dampingRatio(spring);
  if (zeta < 1) {
    const damped = omega * Math.sqrt(1 - zeta * zeta);
    return 1 - Math.exp(-zeta * omega * t) * (Math.cos(damped * t) + ((zeta * omega) / damped) * Math.sin(damped * t));
  }
  if (zeta === 1) return 1 - Math.exp(-omega * t) * (1 + omega * t);
  const root = Math.sqrt(zeta * zeta - 1);
  const r1 = -omega * (zeta - root);
  const r2 = -omega * (zeta + root);
  return 1 + (r2 * Math.exp(r1 * t) - r1 * Math.exp(r2 * t)) / (r1 - r2);
}

/** Last instant (seconds) the response is more than 1% away from the target. */
export function settlingTime(spring: Spring): number {
  for (let ms = 3000; ms > 0; ms -= 1) {
    if (Math.abs(springPosition(spring, ms / 1000) - 1) > 0.01) return ms / 1000;
  }
  return 0;
}

/** Peak above the target, as a fraction (0.12 = 12%). */
export function overshoot(spring: Spring): number {
  let peak = 1;
  for (let ms = 0; ms < 3000; ms += 2) peak = Math.max(peak, springPosition(spring, ms / 1000));
  return peak - 1;
}
