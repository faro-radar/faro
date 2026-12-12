import { motion, useReducedMotion, type TargetAndTransition } from 'motion/react';
import { springTransition } from '../../lib/springs';

const DIGITS = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
const DIGIT_STAGGER = 0.04;

/**
 * Mechanical odometer: every digit rides its own 0–9 column with the app's
 * `odometer` spring, 40 ms apart from right to left. Interruptible, because a
 * spring restarts from wherever the column is. Rows are whole pixels tall
 * (`--row` in index.css), so settled digits share the same baseline. Screen
 * readers get the plain text.
 */
export function RollingNumber({ value, className = '' }: { value: string; className?: string }) {
  const reduceMotion = useReducedMotion() ?? false;
  const glyphs = [...value];
  return (
    <span className={`num odometer relative inline-flex whitespace-pre ${className}`}>
      <span className="sr-only">{value}</span>
      <span aria-hidden="true" className="inline-flex">
        {glyphs.map((glyph, index) => {
          const fromRight = glyphs.length - 1 - index;
          if (glyph < '0' || glyph > '9') return <span key={`s${fromRight}`}>{glyph}</span>;
          return (
            <span key={`d${fromRight}`} className="odometer-window">
              <motion.span
                className="odometer-column"
                initial={false}
                animate={{ '--digit': Number(glyph) } as TargetAndTransition}
                transition={reduceMotion ? { duration: 0 } : { ...springTransition('odometer'), delay: fromRight * DIGIT_STAGGER }}
              >
                {DIGITS.map((digit) => (
                  <span key={digit}>{digit}</span>
                ))}
              </motion.span>
            </span>
          );
        })}
      </span>
    </span>
  );
}
