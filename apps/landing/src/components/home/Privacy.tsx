import { ArrowUpRight, Download, EyeOff, LockKeyhole, Smartphone } from 'lucide-react';
import { motion } from 'motion/react';
import { MANIFESTO_URL, REPO_URL } from '../../lib/links';
import { springTransition } from '../../lib/springs';
import { SectionHeading } from '../ui/bits';

const PROMISES = [
  { icon: Smartphone, title: 'Tutto sul telefono', text: 'Le tue scadenze vivono in un database sul dispositivo. Nessun account da creare, nessun server da cui dipendere.' },
  { icon: EyeOff, title: 'Nessuno ti osserva', text: 'Niente pubblicità, niente telemetria, niente banche collegate. Questa pagina non usa cookie e non contatta altri siti.' },
  { icon: LockKeyhole, title: 'Backup che apri solo tu', text: 'Il backup è cifrato con una passphrase che scegli tu. Senza, nemmeno noi potremmo leggerlo.' },
  { icon: Download, title: 'Esci quando vuoi', text: 'Esporti tutto in un formato documentato e aperto. Niente abbonamento: non ti chiederemo mai di pagare ogni mese.' },
] as const;

export function Privacy() {
  return (
    <section id="privacy" aria-label="Privacy" className="border-y border-hairline bg-raised/35 py-24 md:py-32">
      <div className="shell">
        <SectionHeading index="04" label="Privacy" title="I tuoi dati restano tuoi.">
          FARO non ha bisogno di sapere chi sei per ricordarti cosa scade. È una scelta di progetto, scritta nel nostro manifesto.
        </SectionHeading>
        <ul className="grid gap-4 sm:grid-cols-2">
          {PROMISES.map(({ icon: Icon, title, text }, index) => (
            <motion.li
              key={title}
              className="card flex gap-4 p-6"
              initial={{ opacity: 0, y: 20 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true, amount: 0.4 }}
              transition={{ ...springTransition('fluid'), delay: index * 0.06 }}
            >
              <span className="grid size-11 shrink-0 place-items-center rounded-full bg-calm/14 text-calm-ink">
                <Icon size={20} aria-hidden="true" />
              </span>
              <span>
                <span className="block text-[16px] font-extrabold">{title}</span>
                <span className="mt-1.5 block text-[14.5px] leading-relaxed text-ink-2">{text}</span>
              </span>
            </motion.li>
          ))}
        </ul>
        <p className="mt-8 flex flex-wrap gap-x-6 gap-y-2 text-[14px] font-semibold">
          <a href={MANIFESTO_URL} className="inline-flex min-h-11 items-center gap-1 text-beacon-ink hover:underline">
            Leggi il manifesto <ArrowUpRight size={14} aria-hidden="true" />
          </a>
          <a href={`${REPO_URL}/blob/main/docs/BACKUP_FORMAT.md`} className="inline-flex min-h-11 items-center gap-1 text-beacon-ink hover:underline">
            Com’è fatto il backup <ArrowUpRight size={14} aria-hidden="true" />
          </a>
        </p>
      </div>
    </section>
  );
}
