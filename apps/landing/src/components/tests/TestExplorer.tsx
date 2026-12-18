import { CircleCheck, CircleDashed, CircleX, Search } from 'lucide-react';
import { useDeferredValue, useId, useMemo, useState } from 'react';
import { duration, integer } from '../../lib/format';
import type { ReportTest, ResultStatus, SuiteId, VerifiedReport } from '../../lib/report';

const SUITE_LABEL: Record<SuiteId, string> = {
  'rust-core': 'Rust',
  'rust-bench': 'Benchmark',
  flutter: 'Flutter',
  'landing-e2e': 'Landing',
};

const PAGE = 40;

const STATUS = {
  passed: { icon: CircleCheck, label: 'superato', className: 'text-calm-ink' },
  failed: { icon: CircleX, label: 'fallito', className: 'text-urgent-ink' },
  skipped: { icon: CircleDashed, label: 'saltato', className: 'text-ink-2' },
} satisfies Record<ResultStatus, { icon: typeof CircleCheck; label: string; className: string }>;

type Row = ReportTest & { suite: SuiteId; key: string };

const fold = (text: string) => text.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();

/** Every test of the report, by its real name. */
export function TestExplorer({ report }: { report: VerifiedReport }) {
  const id = useId();
  const [suite, setSuite] = useState<SuiteId | 'all'>('all');
  const [category, setCategory] = useState('all');
  const [query, setQuery] = useState('');
  const [limit, setLimit] = useState(PAGE);
  const needle = fold(useDeferredValue(query).trim());

  const rows = useMemo<Row[]>(
    () => report.suites.flatMap((s) => s.tests.map((test, index) => ({ ...test, suite: s.id, key: `${s.id}-${index}` }))),
    [report],
  );
  const inSuite = suite === 'all' ? rows : rows.filter((row) => row.suite === suite);
  const categories = [...new Set(inSuite.map((row) => row.category))].sort((a, b) => a.localeCompare(b, 'it'));
  const matches = inSuite.filter(
    (row) => (category === 'all' || row.category === category) && (needle === '' || fold(`${row.name} ${row.group} ${row.category}`).includes(needle)),
  );
  const visible = matches.slice(0, limit);
  const suites = report.suites.filter((s) => s.tests.length > 0);

  const choose = (next: SuiteId | 'all') => {
    setSuite(next);
    setCategory('all');
    setLimit(PAGE);
  };

  return (
    <div className="card overflow-hidden" data-testid="test-explorer">
      <div className="grid gap-4 border-b border-hairline p-5 md:p-7">
        <div className="flex flex-wrap items-baseline justify-between gap-3">
          <h3 className="text-[20px] font-extrabold tracking-tight">Ogni test, per nome</h3>
          <p className="text-[13px] text-ink-2" role="status" data-testid="explorer-count">
            <span className="num font-semibold text-ink">{integer(matches.length)}</span> di {integer(rows.length)}
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <div role="group" aria-label="Filtra per suite" className="flex flex-wrap gap-2">
            {[{ id: 'all' as const, label: 'Tutte' }, ...suites.map((s) => ({ id: s.id, label: SUITE_LABEL[s.id] }))].map((option) => (
              <button
                key={option.id}
                type="button"
                aria-pressed={suite === option.id}
                onClick={() => choose(option.id)}
                className={`min-h-11 rounded-full px-4 text-[13px] font-bold ring-1 ring-inset ${suite === option.id ? 'bg-beacon/14 text-beacon-ink ring-beacon/55' : 'text-ink-2 ring-hairline hover:text-ink'}`}
              >
                {option.label}
              </button>
            ))}
          </div>
          <label className="sr-only" htmlFor={`${id}-category`}>
            Categoria
          </label>
          <select
            id={`${id}-category`}
            value={category}
            onChange={(event) => {
              setCategory(event.target.value);
              setLimit(PAGE);
            }}
            className="h-11 max-w-full rounded-full border border-hairline bg-raised-2 px-4 text-[13px] font-semibold"
          >
            <option value="all">Tutte le categorie</option>
            {categories.map((name) => (
              <option key={name} value={name}>
                {name}
              </option>
            ))}
          </select>
          <div className="relative min-w-[220px] flex-1">
            <Search size={15} aria-hidden="true" className="absolute top-1/2 left-4 -translate-y-1/2 text-ink-2" />
            <label className="sr-only" htmlFor={`${id}-search`}>
              Cerca un test
            </label>
            <input
              id={`${id}-search`}
              type="search"
              value={query}
              placeholder="Cerca: promo, sha, swipe, contrast…"
              onChange={(event) => {
                setQuery(event.target.value);
                setLimit(PAGE);
              }}
              className="h-11 w-full rounded-full border border-hairline bg-raised-2 pr-4 pl-10 text-[13.5px] outline-none placeholder:text-ink-2 focus:border-beacon/70"
            />
          </div>
        </div>
      </div>

      {visible.length === 0 ? (
        <p className="p-10 text-center text-[14px] text-ink-2">Nessun test corrisponde ai filtri.</p>
      ) : (
        <table className="w-full table-fixed text-[13px]">
          <caption className="sr-only">Test eseguiti, con categoria e durata</caption>
          <colgroup>
            <col />
            <col className="hidden w-[23%] md:table-column" />
            <col className="w-[88px] md:w-[116px]" />
          </colgroup>
          <thead className="sr-only">
            <tr>
              <th scope="col">Esito e nome</th>
              <th scope="col">Categoria</th>
              <th scope="col">Durata</th>
            </tr>
          </thead>
          <tbody>
            {visible.map((row) => {
              const { icon: Icon, label, className } = STATUS[row.status];
              return (
                <tr key={row.key} data-testid="test-row" data-suite={row.suite} data-status={row.status} className="border-b border-hairline last:border-0">
                  <th scope="row" className="py-3 pl-5 text-left font-medium md:pl-7">
                    <span className="flex gap-3">
                      <Icon size={16} role="img" aria-label={label} className={`mt-0.5 shrink-0 ${className}`} />
                      <span className="min-w-0">
                        <span className={`block leading-snug break-words ${row.suite === 'rust-core' ? 'num text-[12.5px]' : ''}`}>{row.name}</span>
                        <span className="num mt-0.5 block truncate text-[11.5px] text-ink-2">{row.group}</span>
                        {row.error && <span className="num mt-2 block text-[11.5px] whitespace-pre-wrap text-urgent-ink">{row.error}</span>}
                      </span>
                    </span>
                  </th>
                  <td className="hidden px-3 py-3 align-top text-ink-2 md:table-cell">{row.category}</td>
                  <td className="num py-3 pr-5 text-right align-top text-ink-2 md:pr-7">{duration(row.durationMs)}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      )}
      {matches.length > visible.length && (
        <button
          type="button"
          onClick={() => setLimit((current) => current + PAGE * 2)}
          className="min-h-13 w-full border-t border-hairline text-[13.5px] font-bold text-beacon-ink hover:bg-raised-2"
        >
          Mostra altri {integer(Math.min(PAGE * 2, matches.length - visible.length))}
        </button>
      )}
    </div>
  );
}
