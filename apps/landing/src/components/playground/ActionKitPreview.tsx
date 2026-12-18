import { Check, Copy, Scale } from 'lucide-react';
import { useEffect, useMemo, useState } from 'react';
import type { FaroEngine } from '../../lib/engine';
import type { ActionKitKind, Item } from '../../lib/types';

const KIND_LABEL: Record<ActionKitKind, string> = {
  cancellation: 'Disdetta',
  legal_warranty: 'Garanzia legale 24 mesi',
  withdrawal: 'Recesso · reso 14 giorni',
  renewal_quote: 'Preventivo rinnovo',
};

/** Formal letter written by `action_kit.rs` from the parsed item. */
export function ActionKitPreview({ engine, item, kinds, today }: { engine: FaroEngine; item: Item; kinds: ActionKitKind[]; today: string }) {
  const [chosen, setChosen] = useState<ActionKitKind | null>(null);
  const [copied, setCopied] = useState(false);
  const kind = chosen && kinds.includes(chosen) ? chosen : kinds[0];
  const letter = useMemo(() => (kind ? engine.actionKit(item, kind, today) : null), [engine, item, kind, today]);

  useEffect(() => {
    if (!copied) return;
    const timer = setTimeout(() => setCopied(false), 1600);
    return () => clearTimeout(timer);
  }, [copied]);

  if (!letter) {
    return (
      <p className="max-w-[40ch] py-10 text-[15px] leading-relaxed text-ink-2">
        Per questa scheda non serve una lettera: un documento si rinnova di persona. Prova il preset Fibra o Cuffie per vedere una
        disdetta o una richiesta di garanzia.
      </p>
    );
  }

  return (
    <div data-testid="action-kit">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div role="group" aria-label="Tipo di documento" className="flex flex-wrap gap-2">
          {kinds.map((option) => (
            <button
              key={option}
              type="button"
              aria-pressed={option === kind}
              onClick={() => setChosen(option)}
              className={`min-h-11 rounded-full px-4 text-[13px] font-bold ring-1 ring-inset ${option === kind ? 'bg-beacon/14 text-beacon-ink ring-beacon/55' : 'text-ink-2 ring-hairline hover:text-ink'}`}
            >
              {KIND_LABEL[option]}
            </button>
          ))}
        </div>
        <button
          type="button"
          onClick={() => {
            void navigator.clipboard.writeText(`${letter.subject}\n\n${letter.body}`).then(() => setCopied(true));
          }}
          className="inline-flex min-h-11 items-center gap-2 rounded-full bg-raised-2 px-4 text-[13px] font-bold ring-1 ring-hairline ring-inset hover:bg-raised"
        >
          {copied ? <Check size={15} className="text-calm-ink" aria-hidden="true" /> : <Copy size={15} aria-hidden="true" />}
          {copied ? 'Copiato' : 'Copia'}
        </button>
      </div>
      <article className="mt-5 max-h-[430px] overflow-y-auto rounded-[18px] border border-hairline bg-raised-2/60 p-5 md:p-6" tabIndex={0} aria-label={letter.title}>
        <p className="eyebrow">Oggetto</p>
        <h4 className="mt-1.5 text-[15px] leading-snug font-bold">{letter.subject}</h4>
        <p data-testid="action-kit-body" className="mt-5 border-t border-hairline pt-5 text-[14px] leading-[1.7] whitespace-pre-line">
          {letter.body}
        </p>
      </article>
      {letter.legalBasis && (
        <p className="mt-4 flex gap-2 text-[12.5px] leading-relaxed text-ink-2">
          <Scale size={14} className="mt-0.5 shrink-0" aria-hidden="true" /> {letter.legalBasis}
        </p>
      )}
      {letter.missingFields.length > 0 && (
        <p className="mt-2 text-[12.5px] leading-relaxed text-ink-2">
          Nell’app i campi tra parentesi quadre si compilano dal tuo profilo, che resta sul telefono.
        </p>
      )}
    </div>
  );
}
