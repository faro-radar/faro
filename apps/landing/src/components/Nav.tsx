import { ArrowUpRight, Menu, Moon, Sun, X } from 'lucide-react';
import { AnimatePresence, motion, useMotionValueEvent, useScroll } from 'motion/react';
import { useRef, useState, type MouseEvent } from 'react';
import { useLiquidGlass } from '../lib/liquidGlass';
import type { Page } from '../App';
import { HOME_URL, REPO_URL } from '../lib/links';
import { useTheme } from '../lib/theme';

const LINKS: Record<Page, { href: string; label: string }[]> = {
  home: [
    { href: '#problema', label: 'Il problema' },
    { href: '#come-funziona', label: 'Come funziona' },
    { href: '#app', label: 'L’app' },
    { href: '#privacy', label: 'Privacy' },
    { href: '#domande', label: 'Domande' },
  ],
  developers: [
    { href: '#motore', label: 'Il motore' },
    { href: '#quinte', label: 'Dietro le quinte' },
    { href: '#test', label: 'Test' },
    { href: HOME_URL, label: 'Torna a FARO' },
  ],
};

export function Nav({ page }: { page: Page }) {
  const links = LINKS[page];
  const { theme, toggle } = useTheme();
  const { scrollY } = useScroll();
  const [solid, setSolid] = useState(false);
  const [open, setOpen] = useState(false);
  const destination = useRef<string | null>(null);
  useMotionValueEvent(scrollY, 'change', (y) => setSolid(y > 24));

  // The menu folds away first, then the page scrolls: starting both at once
  // lets the browser drop the smooth scroll.
  const follow = (event: MouseEvent, href: string) => {
    if (!href.startsWith('#')) return;
    event.preventDefault();
    destination.current = href;
    setOpen(false);
  };
  const arrive = () => {
    const href = destination.current;
    destination.current = null;
    if (!href) return;
    window.history.pushState(null, '', href);
    document.querySelector(href)?.scrollIntoView();
  };
  const glass = useLiquidGlass({ radius: 'pill', tint: 0.18 });
  const label = theme === 'dark' ? 'Passa a Cielo (chiaro)' : 'Passa a Notte (scuro)';

  return (
    <header className="pointer-events-none fixed inset-x-0 top-3 z-50 px-3">
      {/* Floating Liquid Glass bar: the page refracts through it as it scrolls. */}
      <nav
        ref={glass}
        aria-label="Principale"
        className={`card card-float pointer-events-auto mx-auto flex h-14 max-w-[1180px] items-center gap-6 rounded-full! pr-2 pl-6 transition-shadow ${solid || open ? '' : 'shadow-none!'}`}
      >
        <a href={page === 'home' ? '#top' : HOME_URL} className="flex min-h-11 items-center text-[14px] font-extrabold tracking-[0.36em] text-beacon-ink">
          FARO
        </a>
        <ul className="ml-auto hidden items-center gap-1 md:flex">
          {links.map((link) => (
            <li key={link.href}>
              <a href={link.href} className="flex min-h-11 items-center rounded-full px-3.5 text-[13.5px] font-semibold text-ink-2 transition-colors hover:text-ink">
                {link.label}
              </a>
            </li>
          ))}
        </ul>
        <div className="ml-auto flex items-center gap-1 md:ml-0">
          <a
            href={REPO_URL}
            className="hidden min-h-11 items-center gap-1 rounded-full px-3.5 text-[13.5px] font-semibold text-ink-2 transition-colors hover:text-ink sm:flex"
          >
            GitHub <ArrowUpRight size={14} aria-hidden="true" />
          </a>
          <button
            type="button"
            onClick={toggle}
            aria-label={label}
            title={label}
            data-testid="theme-toggle"
            className="grid size-11 place-items-center rounded-full text-ink-2 transition-colors hover:bg-raised-2 hover:text-ink"
          >
            {theme === 'dark' ? <Sun size={18} aria-hidden="true" /> : <Moon size={18} aria-hidden="true" />}
          </button>
          <button
            type="button"
            aria-expanded={open}
            aria-controls="mobile-menu"
            aria-label={open ? 'Chiudi il menu' : 'Apri il menu'}
            onClick={() => setOpen((value) => !value)}
            className="grid size-11 place-items-center rounded-full text-ink-2 hover:bg-raised-2 hover:text-ink md:hidden"
          >
            {open ? <X size={20} aria-hidden="true" /> : <Menu size={20} aria-hidden="true" />}
          </button>
        </div>
      </nav>
      <AnimatePresence onExitComplete={arrive}>
        {open && (
          <motion.ul
            id="mobile-menu"
            initial={{ height: 0, opacity: 0 }}
            animate={{ height: 'auto', opacity: 1 }}
            exit={{ height: 0, opacity: 0 }}
            transition={{ duration: 0.2 }}
            className="card card-float pointer-events-auto mx-auto mt-2 max-w-[1180px] overflow-hidden px-6 md:hidden"
          >
            {[...links, { href: REPO_URL, label: 'Codice su GitHub' }].map((link) => (
              <li key={link.href} className="border-t border-hairline">
                <a href={link.href} onClick={(event) => follow(event, link.href)} className="flex min-h-12 items-center text-[15px] font-semibold">
                  {link.label}
                </a>
              </li>
            ))}
          </motion.ul>
        )}
      </AnimatePresence>
    </header>
  );
}
