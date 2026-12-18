import { ArrowUpRight } from 'lucide-react';
import { useEngine } from '../lib/engine';
import { MANIFESTO_URL, ORG, ORG_URL, REPO_URL, SECURITY_URL } from '../lib/links';

const PRINCIPLES = [
  { title: 'I tuoi dati restano tuoi', text: 'Database sul telefono, nessun account, nessuna telemetria. Se spariamo domani, la tua app funziona uguale.' },
  { title: 'Niente abbonamento per ricordarti degli abbonamenti', text: 'FARO non ti farà mai pagare ogni mese per avvisarti che stai pagando ogni mese.' },
  { title: 'Uscire deve essere facile come entrare', text: 'Esporti il tuo archivio quando vuoi, in un formato documentato. Con la tua passphrase, non con il nostro permesso.' },
  { title: 'Ti diciamo quando agire, non quando allarmarti', text: 'Un avviso quando la finestra si apre, uno a metà, uno il giorno prima. Poi silenzio.' },
];

const LINKS = [
  { href: ORG_URL, label: `Organizzazione ${ORG}` },
  { href: REPO_URL, label: 'Repository faro' },
  { href: SECURITY_URL, label: 'SECURITY.md' },
  { href: MANIFESTO_URL, label: 'Manifesto Anti-Subscription' },
];

export function Footer() {
  const state = useEngine();
  return (
    <footer className="pt-24 pb-12 md:pt-32">
      <div className="shell">
        <div className="grid gap-12 lg:grid-cols-[5fr_7fr]" id="manifesto">
          <h2 className="display text-[clamp(2rem,4.6vw,3.2rem)]">
            Manifesto <span className="whitespace-nowrap">Anti-Subscription</span>
          </h2>
          <ol className="grid gap-x-10 gap-y-9 sm:grid-cols-2">
            {PRINCIPLES.map((principle) => (
              <li key={principle.title} className="border-t border-hairline pt-5">
                <h3 className="text-[16px] leading-snug font-extrabold tracking-tight text-balance">{principle.title}</h3>
                <p className="mt-2 text-[14.5px] leading-relaxed text-ink-2">{principle.text}</p>
              </li>
            ))}
          </ol>
        </div>
        <div className="mt-24 flex flex-wrap items-center justify-between gap-x-8 gap-y-4 border-t border-hairline pt-7">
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
