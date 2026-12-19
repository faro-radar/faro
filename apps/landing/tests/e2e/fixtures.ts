import { expect, test as base, type Page } from '@playwright/test';

/** Every visitor in these tests lives on 12 December 2026. */
export const TODAY = '2026-12-12';

/**
 * Opens the page and fails the test on any console error, page error, HTTP
 * error or request to another origin. `performance.now()` stays real, so the
 * latency assertions measure something.
 */
/** The page for everyone and the page for developers. */
export const HOME = './';
export const DEVELOPERS = './sviluppatori/';

export const test = base.extend<{ problems: string[]; open: (path?: string) => Promise<void> }>({
  problems: [
    async ({ page, baseURL }, use) => {
      const problems: string[] = [];
      const origin = new URL(baseURL ?? '').origin;
      page.on('console', (message) => {
        if (message.type() === 'error') problems.push(`console: ${message.text()}`);
      });
      page.on('pageerror', (error) => problems.push(`page: ${error.message}`));
      page.on('request', (request) => {
        const url = new URL(request.url());
        if (['http:', 'https:', 'ws:', 'wss:'].includes(url.protocol) && url.origin !== origin) problems.push(`third party: ${request.url()}`);
      });
      page.on('response', (response) => {
        if (response.status() >= 400) problems.push(`HTTP ${response.status()}: ${response.url()}`);
      });
      await page.addInitScript(() => {
        const fixed = new Date(2026, 11, 12, 10, 0, 0).getTime();
        const RealDate = Date;
        class FrozenDate extends RealDate {
          constructor(...args: unknown[]) {
            if (args.length === 0) super(fixed);
            else super(...(args as [number]));
          }
          static override now() {
            return fixed;
          }
        }
        globalThis.Date = FrozenDate as DateConstructor;
      });
      await use(problems);
      expect(problems, 'no errors and no third-party requests').toEqual([]);
    },
    { auto: true },
  ],
  open: async ({ page }, use) => {
    await use(async (path = HOME) => {
      await page.goto(path);
      // Alone a page is ready in under a second; with two browsers rendering
      // WebGL in software on the same CPU (CI has no GPU) it can take longer.
      // This checks that the page works, not how fast: speed has its benchmarks.
      const boot = { timeout: 20_000 };
      if (path === HOME) await expect(page.getByTestId('hero-phone')).toBeVisible(boot);
      else await expect(page.getByTestId('report-banner')).toBeAttached(boot);
    });
  },
});

export { expect };

/** Collapses the non-breaking spaces used in prices. */
export const plain = (text: string | null) => (text ?? '').replace(/\s+/g, ' ').trim();

/** `€ 1.234,56` → 123456 */
export function cents(text: string | null): number {
  const match = /€\s*([\d.]+),(\d{2})/.exec(plain(text));
  if (!match) throw new Error(`Not an amount: "${text}"`);
  return Number(match[1]?.replaceAll('.', '')) * 100 + Number(match[2]);
}

/** Moves a range input like a user would, with the keyboard events it fires. */
export async function setRange(page: Page, label: string | RegExp, value: number) {
  const slider = page.getByRole('slider', { name: label });
  await slider.fill(String(value));
  await expect(slider).toHaveValue(String(value));
}
