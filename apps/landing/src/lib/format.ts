/** Italian formatting, identical to the Rust and Dart implementations. */
const MONTHS_SHORT = ['gen', 'feb', 'mar', 'apr', 'mag', 'giu', 'lug', 'ago', 'set', 'ott', 'nov', 'dic'];
const MONTHS_LONG = [
  'gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno',
  'luglio', 'agosto', 'settembre', 'ottobre', 'novembre', 'dicembre',
];

const group = (units: number) => String(units).replace(/\B(?=(\d{3})+(?!\d))/g, '.');

/** `€ 1.234,56` (non-breaking space after the symbol). */
export function money(cents: number): string {
  const abs = Math.abs(Math.round(cents));
  return `${cents < 0 ? '-' : ''}€ ${group(Math.floor(abs / 100))},${String(abs % 100).padStart(2, '0')}`;
}

/** `€ 1.235`, rounded to whole euros. */
export function moneyShort(cents: number): string {
  const units = Math.round(Math.abs(cents) / 100);
  return `${cents < 0 ? '-' : ''}€ ${group(units)}`;
}

/** `1.234,5` with Italian separators. */
export function decimal(value: number, digits: number): string {
  const [whole = '0', fraction] = Math.abs(value).toFixed(digits).split('.');
  return `${value < 0 ? '-' : ''}${group(Number(whole))}${fraction ? `,${fraction}` : ''}`;
}

export const integer = (value: number) => decimal(value, 0);

const parts = (iso: string) => iso.split('-').map(Number) as [number, number, number];

export function shortDate(iso: string): string {
  const [y, m, d] = parts(iso);
  return `${d} ${MONTHS_SHORT[m - 1]} ${y}`;
}

export function longDate(iso: string): string {
  const [y, m, d] = parts(iso);
  return `${d} ${MONTHS_LONG[m - 1]} ${y}`;
}

export function isoDay(date: Date): string {
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
}

/** Calendar arithmetic in UTC, so daylight saving never shifts a day. */
export function addDays(iso: string, days: number): string {
  const [y, m, d] = parts(iso);
  return new Date(Date.UTC(y, m - 1, d + days)).toISOString().slice(0, 10);
}

export function daysBetween(from: string, to: string): number {
  const [ay, am, ad] = parts(from);
  const [by, bm, bd] = parts(to);
  return Math.round((Date.UTC(by, bm - 1, bd) - Date.UTC(ay, am - 1, ad)) / 86_400_000);
}

/** Milliseconds with a sensible precision: `0,4 ms`, `38 ms`, `2,31 s`. */
export function duration(ms: number): string {
  if (ms >= 1000) return `${decimal(ms / 1000, 2)} s`;
  if (ms >= 10) return `${integer(ms)} ms`;
  return `${decimal(ms, ms >= 1 ? 1 : 2)} ms`;
}

/** Microseconds: `0,61 µs`, `4,2 µs`, `21.740 µs`. */
export function micros(us: number): string {
  if (us >= 100) return `${integer(us)} µs`;
  return `${decimal(us, us >= 10 ? 1 : 2)} µs`;
}

export function bytes(size: number): string {
  if (size >= 1024 * 1024) return `${decimal(size / (1024 * 1024), 2)} MB`;
  return `${decimal(size / 1024, 1)} KB`;
}

/** `1 test fallito`, `3 test falliti`. */
export const count = (n: number, one: string, many: string) => `${integer(n)} ${n === 1 ? one : many}`;
