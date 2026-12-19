import type { ReportSuite, VerifiedReport } from '../../src/lib/report';
import { expect, plain, test, DEVELOPERS } from './fixtures';

/**
 * These tests never expect a given number: they read the JSON the page reads
 * and check that the dashboard shows exactly that, failures included.
 */
async function load(request: { get: (url: string) => Promise<{ json: () => Promise<unknown> }> }): Promise<VerifiedReport> {
  return (await (await request.get('./verified-test-report.json')).json()) as VerifiedReport;
}

const number = (value: number) => String(value).replace(/\B(?=(\d{3})+(?!\d))/g, '.');

test.describe('Dashboard dei test verificati', () => {
  test.beforeEach(async ({ open }) => open(DEVELOPERS));

  test('il banner riporta totali, commit e ambiente del report', async ({ page, request }) => {
    const report = await load(request);
    const banner = page.getByTestId('report-banner');
    await expect(banner).toHaveAttribute('data-status', report.status);
    expect(plain(await page.getByTestId('report-passed').textContent())).toBe(`${number(report.totals.passed)} su ${number(report.totals.tests)} test superati`);
    await expect(page.getByTestId('report-commit')).toContainText(report.commit.shortSha);
    await expect(page.getByTestId('report-commit')).toHaveAttribute('href', `https://github.com/faro-radar/faro/commit/${report.commit.sha}`);
    await expect(banner).toContainText(`Node ${report.environment.node.slice(1)}`);
    expect(report.totals.tests).toBe(report.suites.reduce((total, suite) => total + suite.tests.length, 0));
  });

  test('le quattro suite si aprono e mostrano i loro controlli', async ({ page, request }) => {
    const report = await load(request);
    expect(report.suites.map((suite) => suite.id)).toEqual(['rust-core', 'rust-bench', 'flutter', 'landing-e2e']);
    for (const suite of report.suites) {
      const card = page.getByTestId(`suite-${suite.id}`);
      await expect(card).toHaveAttribute('data-status', suite.status);
      await card.getByRole('heading').getByRole('button').click();
      for (const check of suite.checks) {
        await expect(card.getByText(check.name, { exact: true })).toBeVisible();
        await expect(card.getByText(`$ ${check.command}`)).toBeVisible();
      }
      await expect(card.getByRole('link', { name: /su GitHub Actions/ })).toHaveAttribute('href', `https://github.com/faro-radar/faro/actions/workflows/${suite.workflow}`);
    }
  });

  test('i benchmark mostrano i microsecondi di criterion e il peso del WASM', async ({ page, request }) => {
    const suite = (await load(request)).suites.find((item) => item.id === 'rust-bench') as ReportSuite;
    const card = page.getByTestId('suite-rust-bench');
    await card.getByRole('heading').getByRole('button').click();
    const rows = card.getByTestId('benchmark-row');
    await expect(rows).toHaveCount(suite.benchmarks?.length ?? -1);
    for (const [index, benchmark] of (suite.benchmarks ?? []).entries()) {
      await expect(rows.nth(index)).toContainText(benchmark.label);
      await expect(rows.nth(index)).toContainText('µs');
      expect(benchmark.meanUs).toBeGreaterThan(0);
      expect(benchmark.lowUs).toBeLessThanOrEqual(benchmark.meanUs);
      expect(benchmark.highUs).toBeGreaterThanOrEqual(benchmark.meanUs);
    }
    const kilobytes = ((suite.wasm?.gzipBytes ?? 0) / 1024).toFixed(1).replace('.', ',');
    await expect(card.getByTestId('wasm-size')).toContainText(`${kilobytes} KB`);
  });

  test('l’esploratore filtra per suite, categoria e testo', async ({ page, request }) => {
    const report = await load(request);
    const explorer = page.getByTestId('test-explorer');
    const count = explorer.getByTestId('explorer-count');
    await explorer.scrollIntoViewIfNeeded();
    await expect(count).toHaveText(`${number(report.totals.tests)} di ${number(report.totals.tests)}`);

    const flutter = report.suites.find((suite) => suite.id === 'flutter') as ReportSuite;
    await explorer.getByRole('button', { name: 'Flutter' }).click();
    await expect(count).toHaveText(new RegExp(`^${number(flutter.tests.length)} di`));
    await expect(explorer.locator('[data-testid="test-row"]:not([data-suite="flutter"])')).toHaveCount(0);

    const category = 'Accessibilità';
    const accessible = flutter.tests.filter((item) => item.category === category);
    await explorer.getByRole('combobox', { name: 'Categoria' }).selectOption(category);
    await expect(count).toHaveText(new RegExp(`^${accessible.length} di`));

    await explorer.getByRole('button', { name: 'Tutte', exact: true }).click();
    const sample = report.suites[0]?.tests[0];
    await explorer.getByRole('searchbox', { name: 'Cerca un test' }).fill(sample?.name ?? '');
    await expect(explorer.getByTestId('test-row').first()).toContainText(sample?.name ?? '');

    await explorer.getByRole('searchbox', { name: 'Cerca un test' }).fill('nessun test si chiama così');
    await expect(explorer.getByText('Nessun test corrisponde ai filtri.')).toBeVisible();
  });

  test('mostra ogni test del report, non una selezione', async ({ page, request }) => {
    // Hundreds of clicks on "Mostra altri": slow on a CI runner without a GPU.
    test.slow();
    const report = await load(request);
    const explorer = page.getByTestId('test-explorer');
    await explorer.scrollIntoViewIfNeeded();
    const more = explorer.getByRole('button', { name: /^Mostra altri/ });
    while (await more.isVisible()) await more.click();
    await expect(explorer.getByTestId('test-row')).toHaveCount(report.totals.tests);
    for (const status of ['passed', 'failed', 'skipped'] as const) {
      await expect(explorer.locator(`[data-testid="test-row"][data-status="${status}"]`)).toHaveCount(report.totals[status]);
    }
  });
});

test('un report con totali che non tornano viene rifiutato', async ({ page, request, problems }) => {
  const report = await load(request);
  report.totals.passed += 1;
  await page.route('**/verified-test-report.json', (route) => route.fulfill({ json: report }));
  await page.goto(`${DEVELOPERS}#test`);
  await expect(page.getByText(/Il report non è leggibile/)).toBeVisible();
  await expect(page.getByTestId('report-banner')).toHaveCount(0);
  expect(problems).toEqual([]);
});

test('un test fallito appare come fallito', async ({ page, request }) => {
  const report = await load(request);
  const suite = report.suites[0] as ReportSuite;
  const victim = suite.tests[0];
  if (!victim) throw new Error('empty report');
  Object.assign(victim, { status: 'failed', error: 'assertion failed: prova di trasparenza' });
  suite.totals.passed -= 1;
  suite.totals.failed += 1;
  suite.status = 'failed';
  report.totals.passed -= 1;
  report.totals.failed += 1;
  Object.assign(report, { status: 'failed', stage: 'final' });
  await page.route('**/verified-test-report.json', (route) => route.fulfill({ json: report }));
  await page.goto(DEVELOPERS);
  await expect(page.getByTestId('report-banner')).toContainText('CHECKS FAILED');
  await expect(page.getByTestId('verified-badge')).toContainText('Test non superati');
  await expect(page.getByTestId('test-row').filter({ hasText: 'prova di trasparenza' })).toHaveAttribute('data-status', 'failed');
});

test('@final la dashboard pubblicata è verde e completa', async ({ page, request, open }) => {
  await open(DEVELOPERS);
  const report = await load(request);
  expect(report.stage).toBe('final');
  expect(report.totals.failed).toBe(0);
  expect(report.suites.every((suite) => suite.status === 'passed')).toBe(true);
  expect(report.suites.find((suite) => suite.id === 'landing-e2e')?.tests.length).toBeGreaterThan(0);
  await expect(page.getByTestId('report-banner')).toContainText('ALL CHECKS PASSED');
  await expect(page.getByTestId('verified-badge')).toContainText('All Tests Verified');
});
