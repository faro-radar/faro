import { ArrowUpRight, Menu, Moon, Sun, X } from 'lucide-react';
import { AnimatePresence, motion, useMotionValueEvent, useScroll } from 'motion/react';
import { useRef, useState, type MouseEvent } from 'react';
import { REPO_URL } from '../lib/links';
import { useTheme } from '../lib/theme';

const LINKS = [
  { href: '#problema', label: 'Il problema' },
  { href: '#playground', label: 'Playground' },
  { href: '#quinte', label: 'Dietro le quinte' },
  { href: '#test', label: 'Test' },
];

export function Nav() {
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
  const label = theme === 'dark' ? 'Passa a Warm Alabaster (chiaro)' : 'Passa a Obsidian Studio (scuro)';

  return (
    <header
      className={`fixed inset-x-0 top-0 z-50 border-b transition-colors ${solid || open ? 'border-hairline bg-glass backdrop-blur-xl' : 'border-transparent'}`}
    >
      <nav aria-label="Principale" className="shell flex h-16 items-center gap-6">
        <a href="#top" className="flex min-h-11 items-center text-[14px] font-extrabold tracking-[0.36em] text-gold-ink">
          FARO
        </a>
        <ul className="ml-auto hidden items-center gap-1 md:flex">
          {LINKS.map((link) => (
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
            className="shell overflow-hidden md:hidden"
          >
            {[...LINKS, { href: REPO_URL, label: 'Codice su GitHub' }].map((link) => (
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
