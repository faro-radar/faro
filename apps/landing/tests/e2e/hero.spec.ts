import type { Locator, Page } from '@playwright/test';
import { expect, plain, test } from './fixtures';

/** Drags a card horizontally in small steps, as a finger or a mouse would. */
async function swipe(page: Page, card: Locator, distance: number) {
  await card.scrollIntoViewIfNeeded();
  const box = await card.boundingBox();
  if (!box) throw new Error('Card without a box');
  const x = box.x + box.width / 2;
  const y = box.y + 20;
  await page.mouse.move(x, y);
  await page.mouse.down();
  for (let step = 1; step <= 14; step += 1) await page.mouse.move(x + (distance * step) / 14, y);
  await page.mouse.up();
}

const cardOf = (page: Page, title: string) => page.locator('[id^="phone-item-"]').filter({ hasText: title }).getByRole('button');

test.describe('Hero e telefono', () => {
  test.beforeEach(async ({ open }) => open());

  test('carica il motore Rust in WebAssembly e lo dichiara', async ({ page }) => {
    await expect(page.getByRole('heading', { level: 1 })).toHaveText(/Illumina\s+ciò che conta,\s+prima che scada\./);
    await expect(page.getByText(/12 esempi valutati ora, 12 dicembre 2026, da faro-core \d+\.\d+\.\d+ nel tuo browser/)).toBeVisible();
    const module = await page.evaluate(() => performance.getEntriesByType('resource').find((entry) => entry.name.endsWith('.wasm'))?.name);
    expect(module).toContain('/faro/assets/');
  });

  test('il badge porta ai test e dice solo quello che dice il report', async ({ page, request }) => {
    const report = await (await request.get('./verified-test-report.json')).json();
    const badge = page.getByTestId('verified-badge');
    await expect(badge).toContainText('100% Rust Core • 120fps Impeller • Zero Cloud');
    const verified = report.stage === 'final' && report.status === 'passed';
    await expect(badge).toContainText(verified ? 'All Tests Verified' : /Verifica in corso|Test non superati/);
    await badge.click();
    await expect(page.locator('#test')).toBeInViewport();
  });

  test('il radar mostra le scadenze calcolate dal motore', async ({ page }) => {
    const radar = page.getByRole('tabpanel', { name: 'Radar' });
    await expect(radar.getByText('1 Azione Urgente')).toBeVisible();
    const cards = radar.locator('[id^="phone-item-"]');
    await expect(cards).toHaveCount(12);
    await expect(cards.first()).toContainText('Prova Adobe Creative Cloud');
    await expect(cards.first()).toContainText('La prova termina domani');
  });

  test('swipe a destra archivia la scheda e si può annullare', async ({ page }) => {
    const card = cardOf(page, 'Cuffie Sony');
    await swipe(page, card, 150);
    await expect(page.getByRole('status').filter({ hasText: 'Cuffie Sony WH-1000XM6: completato' })).toBeVisible();
    await expect(card).toHaveCount(0);
    await page.getByRole('button', { name: 'Annulla' }).click();
    await expect(card).toBeVisible();
  });

  test('swipe a sinistra posticipa e il motore ricalcola lo stato', async ({ page }) => {
    const card = cardOf(page, 'Cuffie Sony');
    await expect(card).toContainText('Finestra aperta');
    await swipe(page, card, -145);
    await expect(page.getByRole('status').filter({ hasText: 'Posticipato di 3 giorni' })).toBeVisible();
    await expect(card).toContainText('In arrivo');
    await expect(card).toContainText('Posticipato');
  });

  test('le frecce della tastiera fanno lo stesso dello swipe', async ({ page }) => {
    const card = cardOf(page, 'Prova Adobe');
    await card.focus();
    await card.press('ArrowRight');
    await expect(page.getByRole('status').filter({ hasText: 'ciclo archiviato' })).toBeVisible();
    await expect(card).toHaveCount(0);
  });

  test('il Vault apre un mazzo a ventaglio', async ({ page }) => {
    await page.getByRole('tab', { name: 'Vault Stacks' }).click();
    const deck = page.getByRole('button', { name: 'Documenti, 2 schede' });
    await expect(deck).toHaveAttribute('aria-expanded', 'false');
    await deck.click();
    await expect(deck).toHaveAttribute('aria-expanded', 'true');
    const panel = page.getByRole('tabpanel', { name: 'Vault Stacks' });
    const [first, second] = [panel.getByText('Carta d’Identità di Giulia').or(panel.getByText("Carta d'Identità di Giulia")), panel.getByText('Passaporto')];
    await expect
      .poll(async () => ((await second.boundingBox())?.y ?? 0) - ((await first.boundingBox())?.y ?? 0))
      .toBeGreaterThan(80);
  });

  test('Pulse si esplora mese per mese', async ({ page }) => {
    await page.getByRole('tab', { name: 'Pulse Mesi Pesanti' }).click();
    const chart = page.getByRole('slider', { name: 'Mese selezionato' });
    await expect(chart).toHaveAttribute('aria-valuetext', /gen 2027: .*mese pesante/);
    await chart.focus();
    await chart.press('ArrowRight');
    await expect(chart).toHaveAttribute('aria-valuetext', /feb 2027/);
    const panel = page.getByRole('tabpanel', { name: 'Pulse Mesi Pesanti' });
    expect(plain(await panel.textContent())).toContain('Luce & Gas Enel');
  });
});

test('i nodi dell’orizzonte portano alla scheda nel telefono', async ({ page, open, isMobile }) => {
  await open();
  const node = page.getByRole('button', { name: /^RCA Auto: .*Mostra sul telefono/ });
  if (isMobile) {
    // On small screens the horizon has no labels: the phone below has them all.
    await expect(node).toHaveCount(0);
    return;
  }
  // Nodes pop in one after the other: wait for this one to settle, so the
  // click does not have to chase it by scrolling the page.
  await expect(node).toHaveCSS('opacity', '1');
  await expect(node).toHaveCSS('transform', 'none');
  await node.click();
  const card = cardOf(page, 'RCA Auto');
  await expect
    .poll(() =>
      card.evaluate((element) => {
        const list = element.closest('[data-phone-scroll]')?.getBoundingClientRect();
        const box = element.getBoundingClientRect();
        return list !== undefined && box.top >= list.top && box.bottom <= list.bottom;
      }),
    )
    .toBe(true);
});
