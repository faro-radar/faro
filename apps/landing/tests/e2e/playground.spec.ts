import { expect, test, DEVELOPERS } from './fixtures';

const PRESETS = [
  {
    button: 'Fibra con aumento di prezzo',
    text: 'Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg',
    chips: ['Contratti & Promo', 'Fastweb', '€ 24,90', 'Poi € 39,90', 'Scadenza 15 nov 2027', 'Preavviso 30 gg', 'Ricorrenza mensile'],
    headline: 'Sereno · scade il 15 nov 2027',
  },
  {
    button: 'Passaporto',
    text: 'Passaporto scade 18 agosto 2027',
    chips: ['Documenti · Viaggio', 'Scadenza 18 ago 2027', /Preavviso 180 gg/],
    headline: 'Sereno · scade il 18 ago 2027',
  },
  {
    button: 'Cuffie: reso e garanzia',
    text: 'Cuffie Sony 299€ comprate oggi garanzia 24 mesi reso 14gg',
    chips: ['Garanzie & Resi', 'Sony', '€ 299,00', 'Acquisto 12 dic 2026', 'Garanzia 24 mesi', 'Reso 14 gg', 'Fine garanzia 12 dic 2028'],
    headline: 'Reso possibile ancora 14 giorni',
  },
  {
    button: 'Prova gratuita',
    text: 'Prova gratuita Adobe 7 giorni poi 24€',
    chips: ['Abbonamenti & Prove', 'Adobe', 'Prova 7 gg', 'Poi € 24,00', 'Fine prova 19 dic 2026'],
    headline: 'Finestra d\'azione tra 5 giorni',
  },
] as const;

test.describe('Playground Rust/WASM', () => {
  test.beforeEach(async ({ page, open }) => {
    await open();
    await page.locator('#come-funziona').scrollIntoViewIfNeeded();
  });

  for (const preset of PRESETS) {
    test(`preset «${preset.button}»: chip e finestra d’azione`, async ({ page }) => {
      const playground = page.getByTestId('playground');
      await playground.getByRole('button', { name: preset.button }).click();
      await expect(page.getByTestId('magic-input')).toHaveValue(preset.text);
      for (const chip of preset.chips) {
        await expect(page.getByTestId('token-chips').getByRole('listitem').filter({ hasText: chip }).first()).toBeVisible();
      }
      await expect(page.getByTestId('timeline-headline')).toHaveText(preset.headline);
    });
  }

  test('una frase scritta a mano viene capita mentre si scrive', async ({ page }) => {
    const input = page.getByTestId('magic-input');
    await input.fill('');
    await expect(page.getByText('Manca una data.')).toBeVisible();
    await input.pressSequentially('Bollo auto 210€ scade il 31/01/2027 preavviso 20 giorni', { delay: 4 });
    const chips = page.getByTestId('token-chips');
    await expect(chips).toContainText('€ 210,00');
    await expect(chips).toContainText('Scadenza 31 gen 2027');
    await expect(chips).toContainText('Preavviso 20 gg');
    await expect(page.getByTestId('timeline-headline')).toHaveText("Finestra d'azione tra 30 giorni");
  });

  test('capisce anche l’inglese, e risponde in inglese', async ({ page }) => {
    await page.getByTestId('magic-input').fill('Netflix 13.99 euro every month renews on January 5');
    const chips = page.getByTestId('token-chips');
    for (const chip of ['Subscriptions & Trials', '€13.99', 'Monthly', 'Due 5 Jan 2027']) await expect(chips).toContainText(chip);
  });

  test('trascinare la timeline fa ricalcolare lo stato al motore', async ({ page }) => {
    await page.getByRole('button', { name: 'Fibra con aumento di prezzo' }).click();
    const slider = page.getByTestId('timeline-slider');
    const last = Number(await slider.getAttribute('max'));
    await slider.fill(String(last - 23)); // 20 days before the deadline
    await expect(page.getByTestId('timeline-headline')).toHaveText(/Agisci entro 20 giorni: poi \+€ 15,00\/mese/);
    await expect(page.getByTestId('time-machine')).toContainText('Finestra aperta');
    await slider.fill(String(last));
    await expect(page.getByTestId('timeline-headline')).toHaveText('Scaduto da 3 giorni');
    await page.getByRole('button', { name: 'Torna a oggi' }).click();
    await expect(page.getByTestId('timeline-headline')).toHaveText('Sereno · scade il 15 nov 2027');
  });

  test('la lettera pronta scrive la disdetta con i dati della frase', async ({ page }) => {
    await page.getByRole('button', { name: 'Fibra con aumento di prezzo' }).click();
    await page.getByRole('button', { name: 'Lettera pronta' }).click();
    const body = page.getByTestId('action-kit-body');
    await expect(body).toContainText('Spett.le Fastweb');
    await expect(body).toContainText('Fibra Fastweb');
    await expect(body).toContainText(/disdetta/i);
  });

  test('la lettera pronta cita la legge giusta per recesso e garanzia', async ({ page }) => {
    await page.getByRole('button', { name: 'Cuffie: reso e garanzia' }).click();
    await page.getByRole('button', { name: 'Lettera pronta' }).click();
    await expect(page.getByTestId('action-kit-body')).toContainText('artt. 52 e seguenti');
    await page.getByRole('button', { name: 'Garanzia legale 24 mesi' }).click();
    await expect(page.getByTestId('action-kit-body')).toContainText('206');
    await expect(page.getByTestId('action-kit')).toContainText('Codice del Consumo');
  });
});

test('per il cliente niente JSON né microsecondi: solo cosa ha capito e cosa fare', async ({ page, open }) => {
  await open();
  const playground = page.locator('#come-funziona');
  await expect(playground.getByText('Cosa ha capito')).toBeVisible();
  await expect(playground.getByTestId('parse-micros')).toHaveCount(0);
  await expect(playground.getByLabel('ParsedCapture in JSON')).toHaveCount(0);
  await expect(playground.getByRole('listitem').filter({ hasText: 'Scrivi come parli' })).toBeVisible();
});

test('nella pagina per sviluppatori la latenza è misurata nel browser, in microsecondi', async ({ page, open }) => {
  await open(DEVELOPERS);
  const micros = page.getByTestId('parse-micros');
  await expect(micros).toHaveText(/^[\d.]+(,\d+)? µs$/);
  const value = Number((await micros.textContent())?.replace(' µs', '').replaceAll('.', '').replace(',', '.'));
  expect(value).toBeGreaterThan(0);
  // The plan asks for a sub-millisecond parser; speed itself is not a test.
  expect(value).toBeLessThan(1_000);
  const executions = /su ([\d.]+) esecuzioni/.exec((await page.getByTestId('playground').textContent()) ?? '')?.[1];
  expect(Number(executions?.replaceAll('.', ''))).toBeGreaterThanOrEqual(192);
  await expect(page.getByLabel('ParsedCapture in JSON')).toBeVisible();
});
