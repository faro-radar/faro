import { ChevronDown } from 'lucide-react';
import { motion } from 'motion/react';
import { useId, useState, type CSSProperties } from 'react';
import { decimal, integer, money, moneyShort } from '../../lib/format';
import { springTransition } from '../../lib/springs';
import { RollingNumber } from '../ui/RollingNumber';

/** Everything the estimate depends on. Amounts in cents, shares in percent. */
export interface LossInputs {
  subscriptions: number;
  promos: number;
  techSpend: number;
  forgottenShare: number;
  subscriptionPrice: number;
  promoJump: number;
  promoDelayMonths: number;
  techLossShare: number;
}

const INITIAL: LossInputs = {
  subscriptions: 8,
  promos: 2,
  techSpend: 90_000,
  forgottenShare: 25,
  subscriptionPrice: 1_199,
  promoJump: 1_500,
  promoDelayMonths: 6,
  techLossShare: 8,
};

/** Pure model, spelled out on the page: no hidden coefficients. */
export function yearlyLosses(i: LossInputs) {
  const subscriptions = Math.round(i.subscriptions * (i.forgottenShare / 100) * i.subscriptionPrice * 12);
  const promos = i.promos * i.promoJump * i.promoDelayMonths;
  const tech = Math.round(i.techSpend * (i.techLossShare / 100));
  return { subscriptions, promos, tech, total: subscriptions + promos + tech };
}

interface SliderProps {
  label: string;
  value: number;
  min: number;
  max: number;
  step: number;
  display: string;
  onChange: (value: number) => void;
  compact?: boolean;
}

function Slider({ label, value, min, max, step, display, onChange, compact = false }: SliderProps) {
  const id = useId();
  return (
    <div>
      <div className="flex items-baseline justify-between gap-4">
        <label htmlFor={id} className={compact ? 'text-[13px] font-medium text-ink-2' : 'text-[15px] font-bold'}>
          {label}
        </label>
        <output htmlFor={id} className={`num shrink-0 font-bold ${compact ? 'text-[13px]' : 'text-[18px]'}`}>
          {display}
        </output>
      </div>
      <input
        id={id}
        type="range"
        className="range"
        min={min}
        max={max}
        step={step}
        value={value}
        aria-valuetext={display}
        style={{ '--fill': `${((value - min) / (max - min)) * 100}%` } as CSSProperties}
        onChange={(event) => onChange(Number(event.target.value))}
      />
    </div>
  );
}

export function LossCalculator() {
  const [inputs, setInputs] = useState(INITIAL);
  const [open, setOpen] = useState(false);
  const set = (key: keyof LossInputs) => (value: number) => setInputs((current) => ({ ...current, [key]: value }));
  const losses = yearlyLosses(inputs);
  const rows = [
    {
      key: 'subscriptions',
      name: 'Abbonamenti e prove dimenticati',
      cents: losses.subscriptions,
      formula: `${inputs.subscriptions} × ${inputs.forgottenShare}% × ${money(inputs.subscriptionPrice)} × 12`,
    },
    {
      key: 'promos',
      name: 'Promo finite senza accorgersene',
      cents: losses.promos,
      formula: `${inputs.promos} × ${money(inputs.promoJump)} × ${inputs.promoDelayMonths} mesi`,
    },
    {
      key: 'tech',
      name: 'Resi e garanzie non usati',
      cents: losses.tech,
      formula: `${moneyShort(inputs.techSpend)} × ${inputs.techLossShare}%`,
    },
  ];
  const widest = Math.max(...rows.map((row) => row.cents), 1);

  return (
    <div className="card grid overflow-hidden lg:grid-cols-[1.05fr_1fr]" data-testid="loss-calculator">
      <div className="grid content-start gap-5 p-6 md:p-9">
        <h3 className="text-[22px] font-extrabold tracking-tight">Quanto ti costa il silenzio?</h3>
        <Slider
          label="Abbonamenti e prove attive"
          value={inputs.subscriptions}
          min={0}
          max={20}
          step={1}
          display={integer(inputs.subscriptions)}
          onChange={set('subscriptions')}
        />
        <Slider
          label="Contratti in promo (fibra, luce, mobile)"
          value={inputs.promos}
          min={0}
          max={6}
          step={1}
          display={integer(inputs.promos)}
          onChange={set('promos')}
        />
        <Slider
          label="Acquisti tech in un anno"
          value={inputs.techSpend}
          min={0}
          max={400_000}
          step={5_000}
          display={moneyShort(inputs.techSpend)}
          onChange={set('techSpend')}
        />
        <div className="border-t border-hairline pt-2">
          <button
            type="button"
            aria-expanded={open}
            onClick={() => setOpen((value) => !value)}
            className="flex min-h-11 w-full items-center justify-between text-left text-[14px] font-bold text-beacon-ink"
          >
            Cambia le ipotesi
            <motion.span animate={{ rotate: open ? 180 : 0 }} transition={springTransition('snappy')}>
              <ChevronDown size={17} aria-hidden="true" />
            </motion.span>
          </button>
          <motion.div
            initial={false}
            animate={{ height: open ? 'auto' : 0, opacity: open ? 1 : 0 }}
            transition={{ duration: 0.22 }}
            className="overflow-hidden"
            inert={!open}
          >
            <div className="grid gap-1 pt-3">
              <Slider compact label="Quota che non usi più" value={inputs.forgottenShare} min={0} max={100} step={5} display={`${inputs.forgottenShare}%`} onChange={set('forgottenShare')} />
              <Slider compact label="Prezzo medio al mese" value={inputs.subscriptionPrice} min={199} max={3_999} step={100} display={money(inputs.subscriptionPrice)} onChange={set('subscriptionPrice')} />
              <Slider compact label="Aumento a fine promo, al mese" value={inputs.promoJump} min={0} max={4_000} step={100} display={money(inputs.promoJump)} onChange={set('promoJump')} />
              <Slider compact label="Mesi prima di accorgertene" value={inputs.promoDelayMonths} min={0} max={12} step={1} display={integer(inputs.promoDelayMonths)} onChange={set('promoDelayMonths')} />
              <Slider compact label="Valore tech perso in resi e garanzie" value={inputs.techLossShare} min={0} max={40} step={1} display={`${inputs.techLossShare}%`} onChange={set('techLossShare')} />
            </div>
          </motion.div>
        </div>
      </div>
      <div className="flex flex-col justify-between gap-9 border-t border-hairline bg-raised-2/55 p-6 md:p-9 lg:border-t-0 lg:border-l">
        <div aria-live="polite">
          <p className="eyebrow">Con le tue ipotesi, ogni anno</p>
          <p data-testid="loss-total" className="mt-3">
            <RollingNumber value={money(losses.total)} className="text-[clamp(2.4rem,7vw,3.7rem)] font-bold" />
          </p>
          <p className="mt-2 text-[14px] text-ink-2">
            In cinque anni: <span className="num font-semibold text-ink">{moneyShort(losses.total * 5)}</span>
          </p>
        </div>
        <ul className="grid gap-5">
          {rows.map((row) => (
            <li key={row.key}>
              <p className="flex items-baseline justify-between gap-4">
                <span className="text-[13.5px] font-semibold">{row.name}</span>
                <span className="num text-[14px] font-bold" data-testid={`loss-${row.key}`}>
                  {money(row.cents)}
                </span>
              </p>
              <div aria-hidden="true" className="mt-2 h-2">
                <motion.div
                  className="h-full rounded-r-[4px] bg-beacon"
                  initial={false}
                  animate={{ width: `${(row.cents / widest) * 100}%` }}
                  transition={springTransition('fluid')}
                />
              </div>
              <p className="num mt-1.5 text-[11.5px] text-ink-2">{row.formula}</p>
            </li>
          ))}
        </ul>
        <p className="text-[12.5px] leading-relaxed text-ink-2">
          È una stima fatta con i tuoi numeri, non una statistica. Le ipotesi di partenza (1 abbonamento su 4 inutilizzato, promo che
          sale di {decimal(INITIAL.promoJump / 100, 0)} euro, 8% degli acquisti) sono esempi: cambiale tutte.
        </p>
      </div>
    </div>
  );
}
