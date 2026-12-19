import { ArrowRight, ArrowUpRight } from 'lucide-react';
import { useEngine } from '../lib/engine';
import type { Page } from '../App';
import { DEVELOPERS_URL, HOME_URL, MANIFESTO_URL, ORG, ORG_URL, REPO_URL, SECURITY_URL } from '../lib/links';

const LINKS = [
  { href: ORG_URL, label: `Organizzazione ${ORG}` },
  { href: REPO_URL, label: 'Repository faro' },
  { href: SECURITY_URL, label: 'SECURITY.md' },
  { href: MANIFESTO_URL, label: 'Manifesto Anti-Subscription' },
];

export function Footer({ page }: { page: Page }) {
  const state = useEngine();
  return (
    <footer className="pt-24 pb-12 md:pt-32">
      <div className="shell">
        <a
          href={page === 'home' ? DEVELOPERS_URL : HOME_URL}
          className="card flex flex-wrap items-center justify-between gap-4 p-6 md:p-8"
          data-testid="other-page"
        >
          <span>
            <span className="eyebrow block">{page === 'home' ? 'Per sviluppatori' : 'Per tutti'}</span>
            <span className="mt-2 block text-[clamp(1.3rem,3vw,1.8rem)] font-extrabold tracking-tight">
              {page === 'home' ? 'Come è fatto FARO: motore Rust, test verificati, crittografia' : 'Torna a FARO: cosa fa e come provarlo'}
            </span>
          </span>
          <ArrowRight size={22} aria-hidden="true" className="text-beacon-ink" />
        </a>
        <div className="mt-16 flex flex-wrap items-center justify-between gap-x-8 gap-y-4 border-t border-hairline pt-7">
          <span className="text-[14px] font-extrabold tracking-[0.36em] text-beacon-ink">FARO</span>
          <ul className="flex flex-wrap gap-x-6">
            {LINKS.map((link) => (
              <li key={link.href}>
                <a href={link.href} className="inline-flex min-h-11 items-center gap-1 text-[13.5px] font-semibold text-ink-2 hover:text-ink">
                  {link.label} <ArrowUpRight size={13} aria-hidden="true" />
                </a>
              </li>
            ))}
          </ul>
        </div>
        <p className="mt-6 text-[12.5px] leading-relaxed text-ink-2">
          Codice aperto con licenza MIT. Questa pagina non usa cookie e non contatta altri siti.
          {state.status === 'ready' && ` Motore faro-core ${state.engine.version}.`}
        </p>
      </div>
    </footer>
  );
}
