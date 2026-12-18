import { ArrowUpRight, BadgeCheck, ChevronDown, CircleCheck, CircleX, Clock3, GitCommitHorizontal, LoaderCircle, OctagonAlert } from 'lucide-react';
import { motion } from 'motion/react';
import { useState, type ReactNode } from 'react';
import { count, duration, integer, isoDay, shortDate } from '../../lib/format';
import { ACTIONS_URL, REPO_URL, workflowUrl } from '../../lib/links';
import { useReport, type ReportSuite, type VerifiedReport } from '../../lib/report';
import { springTransition } from '../../lib/springs';
import { SectionHeading } from '../ui/bits';
import { Benchmarks } from './Benchmarks';
import { TestExplorer } from './TestExplorer';

const when = (iso: string) => {
  const date = new Date(iso);
  return `${shortDate(isoDay(date))}, ${String(date.getHours()).padStart(2, '0')}:${String(date.getMinutes()).padStart(2, '0')}`;
};

function Banner({ report }: { report: VerifiedReport }) {
  const { totals, commit, environment } = report;
  const running = report.stage === 'interim';
  const ok = report.status === 'passed' && !running;
  const title = running ? 'VERIFICA IN CORSO' : ok ? 'ALL CHECKS PASSED' : 'CHECKS FAILED';
  const Icon = running ? LoaderCircle : ok ? BadgeCheck : OctagonAlert;
  const tone = running ? 'text-beacon-ink' : ok ? 'text-calm-ink' : 'text-urgent-ink';
  const broken = totals.failed + totals.checks - totals.checksPassed;
  const facts: { term: string; value: ReactNode }[] = [
    {
      term: 'Commit',
      value: (
        <a href={`${REPO_URL}/commit/${commit.sha}`} className="num inline-flex items-center gap-1.5 hover:underline" data-testid="report-commit">
          <GitCommitHorizontal size={14} aria-hidden="true" /> {commit.shortSha}
        </a>
      ),
    },
    { term: 'Eseguito il', value: <time dateTime={report.generatedAt}>{when(report.generatedAt)}</time> },
    {
      term: 'Dove',
      value:
        environment.runner === 'github-actions' && environment.runUrl ? (
          <a href={environment.runUrl} className="inline-flex items-center gap-1 hover:underline">
            GitHub Actions <ArrowUpRight size={13} aria-hidden="true" />
          </a>
        ) : (
          'In locale, prima del push'
        ),
    },
    { term: 'Durata', value: <span className="num">{duration(report.durationMs)}</span> },
  ];
  return (
    <div data-testid="report-banner" data-stage={report.stage} data-status={report.status} className={`card overflow-hidden ${ok ? 'border-calm/40' : running ? '' : 'border-urgent/50'}`}>
      <div className="grid gap-8 p-6 md:p-9 lg:grid-cols-[1.2fr_1fr] lg:items-end">
        <div>
          <p className={`flex items-center gap-3 text-[clamp(1.3rem,3.4vw,2rem)] leading-none font-extrabold tracking-tight ${tone}`}>
            <Icon size={30} aria-hidden="true" className="shrink-0" /> {title}
          </p>
          <p className="mt-6 text-[clamp(2.9rem,9vw,5rem)] leading-none font-extrabold tracking-[-0.04em]" data-testid="report-passed">
            {integer(totals.passed)}
            <span className="text-[0.42em] font-bold tracking-tight text-ink-2"> su {integer(totals.tests)} test superati</span>
          </p>
          <p className="mt-4 text-[14.5px] leading-relaxed text-ink-2">
            {broken === 0
              ? `Zero falliti. ${totals.checksPassed} controlli su ${totals.checks}: formattazione, lint, analisi statica, build.`
              : `${count(totals.failed, 'test fallito', 'test falliti')}, ${count(totals.checks - totals.checksPassed, 'controllo non superato', 'controlli non superati')}.`}
            {running && ' La suite end-to-end sta girando proprio su questa pagina.'}
          </p>
        </div>
        <dl className="grid grid-cols-2 gap-x-6 gap-y-5 border-t border-hairline pt-6 lg:border-t-0 lg:pt-0">
          {facts.map((fact) => (
            <div key={fact.term}>
              <dt className="text-[12px] text-ink-2">{fact.term}</dt>
              <dd className="mt-1 text-[14.5px] font-bold">{fact.value}</dd>
            </div>
          ))}
        </dl>
      </div>
      <p className="border-t border-hairline px-6 py-4 text-[12px] leading-relaxed text-ink-2 md:px-9">
        <span className="num">
          {environment.os} · {environment.cpu} · Rust {environment.rustc.split(' ')[0]} · Flutter {environment.flutter.split(' ')[0]} · Node{' '}
          {environment.node.replace('v', '')} · Playwright {environment.playwright}
        </span>
        {commit.dirty && ' · con modifiche non ancora nel commit'}
      </p>
    </div>
  );
}

function SuiteCard({ suite, open, onToggle }: { suite: ReportSuite; open: boolean; onToggle: () => void }) {
  const failed = suite.status === 'failed';
  const pending = suite.status === 'skipped';
  const Icon = failed ? CircleX : pending ? Clock3 : CircleCheck;
  const groups = [...new Set(suite.tests.map((test) => test.category))].map((name) => {
    const tests = suite.tests.filter((test) => test.category === name);
    return {
      name,
      total: tests.length,
      passed: tests.filter((test) => test.status === 'passed').length,
      ms: tests.reduce((sum, test) => sum + test.durationMs, 0),
    };
  });
  const headline =
    suite.id === 'rust-bench'
      ? `${suite.benchmarks?.length ?? 0} misure`
      : pending
        ? 'in corso'
        : `${integer(suite.totals.passed)} su ${integer(suite.totals.tests)}`;
  return (
    <section className="card overflow-hidden" data-testid={`suite-${suite.id}`} data-status={suite.status}>
      <h3>
        <button type="button" aria-expanded={open} onClick={onToggle} className="flex min-h-[84px] w-full items-center gap-4 p-5 text-left md:px-7">
          <Icon size={22} aria-hidden="true" className={`shrink-0 ${failed ? 'text-urgent-ink' : pending ? 'text-beacon-ink' : 'text-calm-ink'}`} />
          <span className="min-w-0 flex-1">
            <span className="block text-[16px] leading-snug font-extrabold tracking-tight">{suite.title}</span>
            <span className="mt-0.5 block text-[12.5px] font-medium text-ink-2">
              {pending
                ? 'Gira su questa pagina, subito dopo le altre'
                : `${suite.checks.filter((c) => c.status === 'passed').length} controlli su ${suite.checks.length} · ${duration(suite.durationMs)}`}
            </span>
          </span>
          <span className="num shrink-0 text-[15px] font-bold">{headline}</span>
          <motion.span animate={{ rotate: open ? 180 : 0 }} transition={springTransition('snappy')} className="shrink-0 text-ink-2">
            <ChevronDown size={18} aria-hidden="true" />
          </motion.span>
        </button>
      </h3>
      <motion.div
        initial={false}
        animate={{ height: open ? 'auto' : 0, opacity: open ? 1 : 0 }}
        transition={{ duration: 0.26, ease: [0.22, 1, 0.36, 1] }}
        className="overflow-hidden"
        inert={!open}
      >
        <div className="grid gap-8 border-t border-hairline p-5 md:p-7">
          <ul className="grid gap-x-8 gap-y-4 md:grid-cols-2">
            {suite.checks.map((item) => (
              <li key={item.name} className="flex gap-3">
                {item.status === 'failed' ? (
                  <CircleX size={16} role="img" aria-label="non superato" className="mt-0.5 shrink-0 text-urgent-ink" />
                ) : (
                  <CircleCheck size={16} role="img" aria-label="superato" className="mt-0.5 shrink-0 text-calm-ink" />
                )}
                <div className="min-w-0 text-[13.5px]">
                  <p className="font-bold">{item.name}</p>
                  <p className="whitespace-pre-line text-ink-2">{item.detail}</p>
                  <p className="num mt-1 text-[11.5px] break-words text-ink-2">$ {item.command}</p>
                </div>
              </li>
            ))}
          </ul>
          {suite.id === 'rust-bench' && <Benchmarks suite={suite} />}
          {groups.length > 0 && (
            <dl className="grid gap-x-8 sm:grid-cols-2">
              {groups.map((group) => (
                <div key={group.name} className="flex items-baseline justify-between gap-4 border-t border-hairline py-2.5 text-[13.5px]">
                  <dt>{group.name}</dt>
                  <dd className="num shrink-0 font-semibold">
                    {group.passed}/{group.total} <span className="font-medium text-ink-2">· {duration(group.ms)}</span>
                  </dd>
                </div>
              ))}
            </dl>
          )}
          <a href={workflowUrl(suite.workflow)} className="inline-flex min-h-11 items-center gap-1 justify-self-start text-[13.5px] font-bold text-beacon-ink hover:underline">
            Vedi {suite.workflow} su GitHub Actions <ArrowUpRight size={14} aria-hidden="true" />
          </a>
        </div>
      </motion.div>
    </section>
  );
}

export function VerifiedTestsDashboard() {
  const state = useReport();
  const [open, setOpen] = useState<string | null>(null);
  return (
    <section id="test" aria-label="Test tutti affermati" className="border-y border-hairline bg-raised/35 py-24 md:py-32">
      <div className="shell">
        <SectionHeading index="04" label="Test tutti affermati" title="Non fidarti. Controlla.">
          Questi numeri non li ha scritti nessuno: escono da{' '}
          <a href={`${REPO_URL}/blob/main/scripts/run-all-verifications.mjs`} className="num text-[0.9em] font-semibold text-ink underline decoration-beacon/60 underline-offset-4">
            run-all-verifications.mjs
          </a>
          , che esegue ogni suite e salva il risultato. Se un test fallisce, qui lo vedi fallito.
        </SectionHeading>
        {state.status === 'loading' && <div className="card min-h-[280px]" role="status" aria-label="Carico il report" />}
        {state.status === 'missing' && (
          <div className="card p-8 text-[15px] leading-relaxed text-ink-2" role="alert">
            <p className="font-bold text-ink">Il report non è leggibile ({state.message}).</p>
            <p className="mt-2">
              Si genera con <code className="num text-ink">node scripts/run-all-verifications.mjs</code>. Senza report, questa sezione resta vuota: non
              mostra numeri di riserva.
            </p>
          </div>
        )}
        {state.status === 'ready' && (
          <>
            <Banner report={state.report} />
            <div className="mt-5 grid gap-4">
              {state.report.suites.map((suite) => (
                <SuiteCard key={suite.id} suite={suite} open={open === suite.id} onToggle={() => setOpen((current) => (current === suite.id ? null : suite.id))} />
              ))}
            </div>
            <div className="mt-14">
              <TestExplorer report={state.report} />
            </div>
            <p className="mt-6 text-[13.5px] text-ink-2">
              Ogni esecuzione pubblica è su{' '}
              <a href={ACTIONS_URL} className="inline-flex items-center gap-0.5 font-bold text-beacon-ink hover:underline">
                GitHub Actions <ArrowUpRight size={13} aria-hidden="true" />
              </a>
              .
            </p>
          </>
        )}
      </div>
    </section>
  );
}
