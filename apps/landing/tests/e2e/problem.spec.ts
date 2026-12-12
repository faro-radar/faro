import { cents, expect, setRange, test } from './fixtures';

test.describe('Il problema silenzioso', () => {
  test.beforeEach(async ({ open }) => open());

  test('i sei silos diventano un solo orizzonte, in ordine di finestra', async ({ page }) => {
    const section = page.locator('#problema');
    await section.getByRole('button', { name: 'Oggi: 6 posti' }).click();
    await expect(section.getByRole('heading', { name: 'Casella e-mail' })).toBeVisible();
    await expect(section.getByTestId('silo-card')).toHaveCount(6);

    await section.getByRole('button', { name: 'Con FARO: 1 orizzonte' }).click();
    const cards = section.getByTestId('silo-card');
    await expect(cards).toHaveCount(6);
    await expect(cards.getByRole('heading')).toHaveText([
      'Fibra Fastweb',
      'Cuffie Sony WH-1000XM6',
      'RCA Auto',
      'Visita dentistica',
      'Prova Adobe Creative Cloud',
      'Passaporto',
    ]);
    await expect(cards.first()).toContainText('3 dic 2026');
  });

  test('il calcolatore applica esattamente le formule che mostra', async ({ page }) => {
    const box = page.getByTestId('loss-calculator');
    await setRange(page, 'Abbonamenti e prove attive', 10);
    await setRange(page, 'Contratti in promo (fibra, luce, mobile)', 3);
    await setRange(page, 'Acquisti tech in un anno', 120_000);

    const read = async (id: string) => cents(await box.getByTestId(id).locator('.sr-only, :scope:not(:has(.sr-only))').first().textContent());
    // 10 × 25% × € 11,99 × 12 · 3 × € 15,00 × 6 · € 1.200 × 8%
    await expect.poll(() => read('loss-subscriptions')).toBe(Math.round(10 * 0.25 * 1_199 * 12));
    expect(await read('loss-promos')).toBe(3 * 1_500 * 6);
    expect(await read('loss-tech')).toBe(9_600);
    expect(await read('loss-total')).toBe((await read('loss-subscriptions')) + (await read('loss-promos')) + (await read('loss-tech')));
    await expect(box).toContainText('3 × € 15,00 × 6 mesi');
  });

  test('ogni ipotesi si può cambiare, fino ad azzerare la perdita', async ({ page }) => {
    const box = page.getByTestId('loss-calculator');
    await box.getByRole('button', { name: 'Cambia le ipotesi' }).click();
    await setRange(page, 'Quota che non usi più', 0);
    await setRange(page, 'Mesi prima di accorgertene', 0);
    await setRange(page, 'Valore tech perso in resi e garanzie', 0);
    await expect(box.getByTestId('loss-total').locator('.sr-only')).toHaveText(/€\s*0,00/);
  });
});
