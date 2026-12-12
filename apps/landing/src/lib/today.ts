import { useState } from 'react';
import { isoDay } from './format';

/** The visitor's calendar day, read once: every section agrees on "today". */
export function useToday(): string {
  const [today] = useState(() => isoDay(new Date()));
  return today;
}
