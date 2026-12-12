import { createContext, use, useEffect, useState, type ReactNode } from 'react';

/** Shape of `public/verified-test-report.json`, written by scripts/run-all-verifications.mjs. */
export type ResultStatus = 'passed' | 'failed' | 'skipped';

export interface ReportTest {
  name: string;
  /** File, module or spec the test belongs to. */
  group: string;
  category: string;
  status: ResultStatus;
  durationMs: number;
  error?: string;
}

export interface ReportCheck {
  name: string;
  command: string;
  status: ResultStatus;
  durationMs: number;
  detail: string;
}

export interface ReportBenchmark {
  id: string;
  label: string;
  meanUs: number;
  lowUs: number;
  highUs: number;
  samples: number;
}

export type SuiteId = 'rust-core' | 'rust-bench' | 'flutter' | 'landing-e2e';

export interface ReportSuite {
  id: SuiteId;
  title: string;
  workflow: string;
  status: ResultStatus;
  durationMs: number;
  totals: { tests: number; passed: number; failed: number; skipped: number };
  checks: ReportCheck[];
  tests: ReportTest[];
  benchmarks?: ReportBenchmark[];
  wasm?: { rawBytes: number; gzipBytes: number; brotliBytes: number };
}

export interface VerifiedReport {
  schemaVersion: 1;
  /** `interim` while the end-to-end suite is still running against the page. */
  stage: 'interim' | 'final';
  status: ResultStatus;
  generatedAt: string;
  durationMs: number;
  commit: { sha: string; shortSha: string; branch: string; dirty: boolean };
  environment: {
    runner: 'local' | 'github-actions';
    runUrl: string | null;
    os: string;
    cpu: string;
    node: string;
    rustc: string;
    flutter: string;
    playwright: string;
  };
  totals: { tests: number; passed: number; failed: number; skipped: number; checks: number; checksPassed: number };
  suites: ReportSuite[];
}

export type ReportState =
  | { status: 'loading' }
  | { status: 'ready'; report: VerifiedReport }
  | { status: 'missing'; message: string };

export const REPORT_URL = `${import.meta.env.BASE_URL}verified-test-report.json`;

const SUITE_IDS: readonly SuiteId[] = ['rust-core', 'rust-bench', 'flutter', 'landing-e2e'];

/** The dashboard refuses a report whose totals do not add up. */
function validate(value: unknown): VerifiedReport {
  const report = value as VerifiedReport;
  if (report?.schemaVersion !== 1 || !Array.isArray(report.suites)) throw new Error('Formato del report non riconosciuto');
  for (const suite of report.suites) {
    if (!SUITE_IDS.includes(suite.id)) throw new Error(`Suite sconosciuta: ${String(suite.id)}`);
    const count = (status: ResultStatus) => suite.tests.filter((t) => t.status === status).length;
    const { totals } = suite;
    if (
      totals.tests !== suite.tests.length ||
      totals.passed !== count('passed') ||
      totals.failed !== count('failed') ||
      totals.skipped !== count('skipped')
    ) {
      throw new Error(`I totali della suite ${suite.id} non corrispondono ai suoi test`);
    }
  }
  const sum = (key: 'tests' | 'passed' | 'failed' | 'skipped') => report.suites.reduce((n, s) => n + s.totals[key], 0);
  for (const key of ['tests', 'passed', 'failed', 'skipped'] as const) {
    if (report.totals[key] !== sum(key)) throw new Error('I totali globali non corrispondono alle suite');
  }
  return report;
}

const ReportContext = createContext<ReportState>({ status: 'loading' });

export function ReportProvider({ children }: { children: ReactNode }) {
  const [state, setState] = useState<ReportState>({ status: 'loading' });
  useEffect(() => {
    const abort = new AbortController();
    fetch(REPORT_URL, { signal: abort.signal, cache: 'no-cache' })
      .then(async (response) => {
        if (!response.ok) throw new Error(`HTTP ${response.status}`);
        return validate(await response.json());
      })
      .then((report) => setState({ status: 'ready', report }))
      .catch((error: unknown) => {
        if (!abort.signal.aborted) setState({ status: 'missing', message: error instanceof Error ? error.message : String(error) });
      });
    return () => abort.abort();
  }, []);
  return <ReportContext value={state}>{children}</ReportContext>;
}

export const useReport = (): ReportState => use(ReportContext);
