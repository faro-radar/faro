import { readFileSync } from 'node:fs';
import AxeBuilder from '@axe-core/playwright';
import { expect, test } from './fixtures';

const THEMES = ['dark', 'light'] as const;

/** `bgElevated1` in tokens.dart ↔ `--bg-elevated-1` in index.css. */
const TOKENS: Record<string, string> = {
  bgPrimary: '--bg-primary',
  bgElevated1: '--bg-elevated-1',
  bgElevated2: '--bg-elevated-2',
  bgGlass: '--bg-glass',
  borderHairline: '--border-hairline',
  borderTopSpecular: '--border-top-specular',
  textPrimary: '--text-primary',
  textSecondary: '--text-secondary',
  textMuted: '--text-muted',
  beacon: '--beacon',
  onBeacon: '--ink-on-beacon',
  onCalm: '--ink-on-calm',
  skyTop: '--sky-top',
  skyMid: '--sky-mid',
  skyBottom: '--sky-bottom',
  statusCalm: '--status-calm',
  statusApproaching: '--status-approaching',
  statusActionWindow: '--status-action-window',
  statusUrgent: '--status-urgent',
};

test('i colori della pagina sono quelli di tokens.dart, in entrambi i temi', async ({ page, open }) => {
  const dart = readFileSync(new URL('../../../mobile/lib/design_system/tokens.dart', import.meta.url), 'utf8');
  await open();
  for (const [theme, constant] of [['dark', 'aeroNight'], ['light', 'aeroDay']] as const) {
    const block = new RegExp(`static const ${constant} = FaroPalette\\(([\\s\\S]*?)\\n  \\);`).exec(dart)?.[1] ?? '';
    const expected = Object.fromEntries(
      Object.keys(TOKENS).map((name) => {
        const hex = new RegExp(`${name}: Color\\(0xFF([0-9A-F]{6})\\)`).exec(block)?.[1];
        const rgba = new RegExp(`${name}: Color\\.fromRGBO\\(([^)]*)\\)`).exec(block)?.[1];
        if (!hex && !rgba) throw new Error(`${constant}.${name} not found in tokens.dart`);
        return [name, hex ? `#${hex}` : `rgba(${rgba})`];
      }),
    );
    // The build may rewrite #ffffff as #fff or rgba() as #rrggbbaa: let the
    // browser parse both sides into the same notation.
    const colors = await page.evaluate(
      ({ name, tokens, wanted }) => {
        document.documentElement.setAttribute('data-theme', name);
        const context = document.createElement('canvas').getContext('2d');
        if (!context) throw new Error('no canvas');
        const normalize = (value: string) => {
          context.fillStyle = '#123456';
          context.fillStyle = value;
          return context.fillStyle;
        };
        const style = getComputedStyle(document.documentElement);
        return {
          actual: Object.fromEntries(Object.entries(tokens).map(([key, variable]) => [key, normalize(style.getPropertyValue(variable).trim())])),
          expected: Object.fromEntries(Object.entries(wanted).map(([key, value]) => [key, normalize(value)])),
        };
      },
      { name: theme, tokens: TOKENS, wanted: expected },
    );
    expect(colors.actual, constant).toEqual(colors.expected);
  }
});

test('il tema si cambia e resta dopo il ricaricamento', async ({ page, open }) => {
  await open();
  const html = page.locator('html');
  // Cielo by default, Notte on request: the sky behind the page follows.
  await expect(html).toHaveAttribute('data-theme', 'light');
  await expect(html).toHaveCSS('background-color', 'rgb(221, 241, 252)');
  await page.getByTestId('theme-toggle').click();
  await expect(html).toHaveAttribute('data-theme', 'dark');
  await expect(html).toHaveCSS('background-color', 'rgb(11, 44, 80)');
  await page.reload();
  await expect(html).toHaveAttribute('data-theme', 'dark');
});

for (const theme of THEMES) {
  test(`accessibilità WCAG 2.2 AA senza violazioni (${theme})`, async ({ page, open }) => {
    await page.addInitScript((value) => localStorage.setItem('faro-theme', value), theme);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await open();
    await page.getByTestId('crypto-demo').getByRole('button', { name: 'Cifra', exact: true }).click();
    await expect(page.getByTestId('crypto-cipher')).toBeVisible();
    const { violations } = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
    const summary = violations.flatMap((violation) => violation.nodes.map((node) => `${violation.id}: ${node.target.join(' ')} — ${node.failureSummary?.split('\n')[1]?.trim()}`));
    expect(summary).toEqual([]);
  });
}

test('nessuno scorrimento orizzontale, da 320 a 1920 pixel', async ({ page, open }) => {
  for (const width of [320, 375, 414, 768, 1024, 1440, 1920]) {
    await page.setViewportSize({ width, height: 900 });
    await open();
    const overflow = await page.evaluate(() => {
      const limit = document.documentElement.clientWidth;
      return [...document.querySelectorAll('main *, footer *, header *')]
        .filter((element) => {
          const box = element.getBoundingClientRect();
          if (box.width === 0 || box.right <= limit + 1) return false;
          // Clipped decorations are fine; content that widens the page is not.
          // <body> clips as a safety net, so it does not count as an excuse.
          for (let node = element.parentElement; node && node !== document.body; node = node.parentElement) {
            if (/(hidden|clip|auto|scroll)/.test(getComputedStyle(node).overflowX)) return false;
          }
          return true;
        })
        .map((element) => `${element.tagName.toLowerCase()}.${element.className}`.slice(0, 90));
    });
    expect(overflow, `viewport ${width}px`).toEqual([]);
    expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth), `viewport ${width}px`).toBeLessThanOrEqual(0);
  }
});

test('la navigazione porta a ogni sezione', async ({ page, open, isMobile }) => {
  await open();
  for (const [label, section] of [['Il problema', '#problema'], ['Playground', '#playground'], ['Dietro le quinte', '#quinte'], ['Test', '#test']] as const) {
    if (isMobile) await page.getByRole('button', { name: 'Apri il menu' }).click();
    await page.getByRole('navigation').or(page.locator('#mobile-menu')).getByRole('link', { name: label, exact: true }).filter({ visible: true }).click();
    await expect(page.locator(section)).toBeInViewport();
  }
});

test('con movimento ridotto le animazioni diventano immediate', async ({ page, open }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await open();
  const puck = page.getByTestId('spring-puck');
  await page.getByTestId('physics-lab').scrollIntoViewIfNeeded();
  const before = (await puck.boundingBox())?.x ?? 0;
  await page.getByRole('button', { name: 'Lancia snappy' }).click();
  const frames = await page.evaluate(
    () =>
      new Promise<number[]>((resolve) => {
        const element = document.querySelector('[data-testid="spring-puck"]');
        const seen: number[] = [];
        const step = () => {
          seen.push(Math.round(element?.getBoundingClientRect().x ?? 0));
          if (seen.length < 6) requestAnimationFrame(step);
          else resolve(seen);
        };
        requestAnimationFrame(step);
      }),
  );
  expect(frames.at(-1)).toBeGreaterThan(before + 100);
  expect(new Set(frames.slice(2)).size, 'no intermediate positions').toBe(1);
});

test('la pagina dichiara una Content Security Policy senza terze parti', async ({ page, open }) => {
  await open();
  const policy = await page.locator('meta[http-equiv="Content-Security-Policy"]').getAttribute('content');
  expect(policy).toContain("default-src 'self'");
  expect(policy).toContain("connect-src 'self'");
  expect(policy).not.toMatch(/https?:/);
});

test('senza GPU la barra resta vetro CSS, leggibile e senza foto della pagina', async ({ page, open }) => {
  await open();
  await page.mouse.wheel(0, 1400);
  await page.waitForTimeout(2500);
  const nav = page.getByRole('navigation', { name: 'Principale' });
  // The test browser renders WebGL in software (SwiftShader): Liquid Glass is
  // skipped and no capture canvas appears.
  await expect(nav).not.toHaveAttribute('data-liquid-glass', 'on');
  await expect(page.locator('.liquid-glass-canvas')).toHaveCount(0);
  await expect(nav).toHaveCSS('backdrop-filter', /blur/);
});
