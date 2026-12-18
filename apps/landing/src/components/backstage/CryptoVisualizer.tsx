import { FileJson, KeyRound, Lock, LockOpen, ShieldAlert, ShieldCheck, Shuffle } from 'lucide-react';
import { AnimatePresence, motion } from 'motion/react';
import { useId, useState, type ReactNode } from 'react';
import { useEngine, type FaroEngine } from '../../lib/engine';
import { duration, integer } from '../../lib/format';
import type { EncryptedEnvelope } from '../../lib/types';
import { Pressable } from '../ui/bits';

const SAMPLE = `{
  "titolo": "Passaporto",
  "numero": "YA1234567",
  "scadenza": "2027-08-18"
}`;

interface Sealed {
  envelope: EncryptedEnvelope;
  ms: number;
  tampered: boolean;
}

type Opened = { ok: true; text: string; ms: number } | { ok: false; message: string; ms: number };

/** Lets the browser paint the busy state before Argon2id takes the thread. */
const nextPaint = () => new Promise<void>((resolve) => requestAnimationFrame(() => setTimeout(resolve, 0)));

/** Flips one bit of the ciphertext, like a damaged or edited backup. */
function tamper(envelope: EncryptedEnvelope): EncryptedEnvelope {
  const data = Uint8Array.from(atob(envelope.ciphertext), (char) => char.charCodeAt(0));
  data[0] = (data[0] ?? 0) ^ 1;
  return { ...envelope, ciphertext: btoa(String.fromCharCode(...data)) };
}

const hex = (base64: string) => [...atob(base64)].map((char) => char.charCodeAt(0).toString(16).padStart(2, '0')).join(' ');

function Step({ icon, title, children, done }: { icon: ReactNode; title: string; children: ReactNode; done: boolean }) {
  return (
    <li className="relative flex gap-4 pb-7 last:pb-0">
      <span aria-hidden="true" className="absolute top-11 bottom-0 left-[21px] w-px bg-hairline [li:last-child>&]:hidden" />
      <span className={`z-10 grid size-11 shrink-0 place-items-center rounded-inner transition-colors ${done ? 'bg-beacon text-on-beacon' : 'bg-raised-2 text-ink-2'}`}>{icon}</span>
      <div className="min-w-0 flex-1 pt-1">
        <h4 className="text-[15px] font-bold">{title}</h4>
        <div className="mt-1 text-[13.5px] leading-relaxed text-ink-2">{children}</div>
      </div>
    </li>
  );
}

function Demo({ engine }: { engine: FaroEngine }) {
  const ids = { text: useId(), pass: useId(), open: useId() };
  const [plain, setPlain] = useState(SAMPLE);
  const [passphrase, setPassphrase] = useState('il mare di notte');
  const [attempt, setAttempt] = useState('il mare di notte');
  const [sealed, setSealed] = useState<Sealed | null>(null);
  const [opened, setOpened] = useState<Opened | null>(null);
  const [busy, setBusy] = useState<'seal' | 'open' | null>(null);
  const [error, setError] = useState<string | null>(null);
  const { kdf } = engine;

  const seal = async () => {
    setBusy('seal');
    setError(null);
    setOpened(null);
    await nextPaint();
    const start = performance.now();
    try {
      const envelope = engine.encrypt(plain, passphrase);
      setSealed({ envelope, ms: performance.now() - start, tampered: false });
      setAttempt(passphrase);
    } catch (cause) {
      setSealed(null);
      setError(cause instanceof Error ? cause.message : String(cause));
    }
    setBusy(null);
  };

  const open = async () => {
    if (!sealed) return;
    setBusy('open');
    await nextPaint();
    const start = performance.now();
    try {
      const text = engine.decrypt(sealed.envelope, attempt);
      setOpened({ ok: true, text, ms: performance.now() - start });
    } catch (cause) {
      setOpened({ ok: false, message: cause instanceof Error ? cause.message : String(cause), ms: performance.now() - start });
    }
    setBusy(null);
  };

  const field = 'w-full rounded-[14px] border border-hairline bg-raised-2 px-4 text-[14px] outline-none focus:border-beacon/70';

  return (
    <div className="grid gap-10 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.15fr)] lg:gap-14" data-testid="crypto-demo">
      <ol>
        <Step icon={<KeyRound size={19} aria-hidden="true" />} title="Passphrase" done>
          Resta nella tua testa: FARO non la salva e non può recuperarla.
        </Step>
        <Step icon={<Shuffle size={19} aria-hidden="true" />} title="Argon2id" done={sealed !== null}>
          {kdf.iterations} passate su {integer(kdf.memoryKib / 1024)} MiB di memoria, {kdf.parallelism} corsia. Rallenta chi prova le
          passphrase una a una.
          {sealed && (
            <span className="num mt-2 block text-[11.5px] break-all">
              sale {hex(sealed.envelope.kdf.salt)}
            </span>
          )}
        </Step>
        <Step icon={<Lock size={19} aria-hidden="true" />} title="AES-256-GCM" done={sealed !== null}>
          Cifra e firma insieme: se cambia un solo bit, il file non si apre.
          {sealed && <span className="num mt-2 block text-[11.5px] break-all">nonce {hex(sealed.envelope.nonce)}</span>}
        </Step>
        <Step icon={<FileJson size={19} aria-hidden="true" />} title="Backup .faro.json" done={sealed !== null}>
          Sale e nonce sono nuovi a ogni esportazione: lo stesso testo non produce mai due volte lo stesso file.
        </Step>
      </ol>

      <div className="card grid content-start gap-5 p-6 md:p-8">
        <div>
          <label htmlFor={ids.text} className="mb-2 block text-[13px] font-bold">
            Dati di prova
          </label>
          <textarea
            id={ids.text}
            data-testid="crypto-plain"
            rows={5}
            value={plain}
            spellCheck={false}
            onChange={(event) => setPlain(event.target.value)}
            className={`${field} num code resize-y py-3 text-[13px] leading-relaxed`}
          />
        </div>
        <div className="grid items-end gap-3 sm:grid-cols-[1fr_auto]">
          <div>
            <label htmlFor={ids.pass} className="mb-2 block text-[13px] font-bold">
              Passphrase (almeno 8 caratteri)
            </label>
            <input
              id={ids.pass}
              data-testid="crypto-passphrase"
              type="text"
              autoComplete="off"
              value={passphrase}
              onChange={(event) => setPassphrase(event.target.value)}
              className={`${field} h-12`}
            />
          </div>
          <Pressable
            onClick={() => void seal()}
            disabled={busy !== null}
            className="inline-flex h-12 items-center justify-center gap-2 gel rounded-full px-5 text-[14px] font-bold text-on-beacon disabled:opacity-60"
          >
            <Lock size={16} aria-hidden="true" /> {busy === 'seal' ? 'Derivo la chiave…' : 'Cifra'}
          </Pressable>
        </div>
        {error && (
          <p role="alert" className="text-[13.5px] font-semibold text-urgent-ink">
            {error}
          </p>
        )}

        <AnimatePresence initial={false}>
          {sealed && (
            <motion.div initial={{ opacity: 0, y: 10 }} animate={{ opacity: 1, y: 0 }} className="grid gap-5 border-t border-hairline pt-5">
              <div>
                <div className="mb-2 flex items-baseline justify-between gap-3">
                  <p className="text-[13px] font-bold">
                    Testo cifrato{sealed.tampered && <span className="text-window-ink"> · un bit modificato</span>}
                  </p>
                  <p className="num text-[12px] text-ink-2" data-testid="crypto-seal-time">
                    {duration(sealed.ms)}
                  </p>
                </div>
                <p data-testid="crypto-cipher" className="num max-h-28 overflow-y-auto rounded-[14px] border border-hairline bg-page/60 p-4 text-[12px] leading-relaxed break-all text-ink-2" tabIndex={0} aria-label="Testo cifrato in Base64">
                  {sealed.envelope.ciphertext}
                </p>
                <button
                  type="button"
                  onClick={() => {
                    setSealed({ ...sealed, envelope: tamper(sealed.envelope), tampered: !sealed.tampered });
                    setOpened(null);
                  }}
                  className="mt-1 min-h-11 text-[13px] font-bold text-beacon-ink hover:underline"
                >
                  {sealed.tampered ? 'Ripristina il bit' : 'Altera un bit e prova ad aprirlo'}
                </button>
              </div>
              <div className="grid items-end gap-3 sm:grid-cols-[1fr_auto]">
                <div>
                  <label htmlFor={ids.open} className="mb-2 block text-[13px] font-bold">
                    Passphrase per aprire
                  </label>
                  <input
                    id={ids.open}
                    data-testid="crypto-attempt"
                    type="text"
                    autoComplete="off"
                    value={attempt}
                    onChange={(event) => setAttempt(event.target.value)}
                    className={`${field} h-12`}
                  />
                </div>
                <Pressable
                  onClick={() => void open()}
                  disabled={busy !== null}
                  className="inline-flex h-12 items-center justify-center gap-2 rounded-[14px] bg-raised-2 px-5 text-[14px] font-bold ring-1 ring-hairline ring-inset disabled:opacity-60"
                >
                  <LockOpen size={16} aria-hidden="true" /> {busy === 'open' ? 'Verifico…' : 'Decifra'}
                </Pressable>
              </div>
              {opened && (
                <div
                  role="status"
                  data-testid="crypto-result"
                  data-ok={opened.ok}
                  className={`rounded-[14px] border p-4 ${opened.ok ? 'border-calm/40 bg-calm/8' : 'border-urgent/40 bg-urgent/8'}`}
                >
                  <p className={`flex items-center gap-2 text-[13.5px] font-bold ${opened.ok ? 'text-calm-ink' : 'text-urgent-ink'}`}>
                    {opened.ok ? <ShieldCheck size={16} aria-hidden="true" /> : <ShieldAlert size={16} aria-hidden="true" />}
                    {opened.ok ? 'Integro e decifrato' : 'Non si apre'}
                    <span className="num ml-auto text-[12px] font-medium text-ink-2">{duration(opened.ms)}</span>
                  </p>
                  <p className="num code mt-2 text-[12.5px] leading-relaxed whitespace-pre-wrap">{opened.ok ? opened.text : opened.message}</p>
                </div>
              )}
            </motion.div>
          )}
        </AnimatePresence>
      </div>
    </div>
  );
}

export function CryptoVisualizer() {
  const state = useEngine();
  return state.status === 'ready' ? <Demo engine={state.engine} /> : <div className="card min-h-[480px]" />;
}
