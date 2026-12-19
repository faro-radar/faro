import { readFileSync } from 'node:fs';
import { expect, test, DEVELOPERS } from './fixtures';

const repo = (path: string) => readFileSync(new URL(`../../../../${path}`, import.meta.url), 'utf8').replaceAll('\r\n', '\n');

test.describe('Dietro le quinte', () => {
  test.beforeEach(async ({ open }) => open(DEVELOPERS));

  test('ogni blocco dell’architettura mostra le versioni dei lockfile', async ({ page }) => {
    const cargo = repo('Cargo.lock');
    const version = (crate: string) => new RegExp(`name = "${crate}"\\nversion = "(.+)"`).exec(cargo)?.[1];
    const panel = page.getByTestId('arch-panel');

    await expect(panel.getByRole('heading', { name: 'faro-core' })).toBeVisible();
    for (const crate of ['rusqlite', 'aes-gcm', 'argon2']) await expect(panel).toContainText(`${crate} ${version(crate)}`);

    await page.getByTestId('arch-ffi').click();
    await expect(panel.getByRole('heading', { name: 'flutter_rust_bridge v2' })).toBeVisible();
    await expect(panel).toContainText(`flutter_rust_bridge ${version('flutter_rust_bridge')}`);

    await page.getByTestId('arch-flutter').click();
    await expect(panel).toContainText('8,3 ms');
    await expect(panel).toContainText('non contiene misure su un telefono reale');

    await page.getByTestId('arch-wasm').click();
    await expect(panel).toContainText(`wasm-bindgen ${version('wasm-bindgen')}`);

    await page.getByTestId('arch-page').click();
    await expect(panel).toContainText('horizon_radar.frag');
  });

  test('cifra e decifra davvero con Argon2id e AES-256-GCM', async ({ page }) => {
    const demo = page.getByTestId('crypto-demo');
    const secret = '{"titolo":"Bolletta di prova","codice":"LU-2026-àèì"}';
    await page.getByTestId('crypto-plain').fill(secret);
    await page.getByTestId('crypto-passphrase').fill('una passphrase lunga');
    await demo.getByRole('button', { name: 'Cifra', exact: true }).click();

    const cipher = page.getByTestId('crypto-cipher');
    await expect(cipher).toHaveText(/^[A-Za-z0-9+/]{40,}={0,2}$/);
    const first = await cipher.textContent();
    expect(Buffer.from(first ?? '', 'base64').toString('latin1')).not.toContain('Bolletta');
    // AEAD: ciphertext = plaintext + 16-byte tag.
    expect(Buffer.from(first ?? '', 'base64').length).toBe(Buffer.byteLength(secret) + 16);

    await demo.getByRole('button', { name: 'Decifra' }).click();
    const result = page.getByTestId('crypto-result');
    await expect(result).toHaveAttribute('data-ok', 'true');
    await expect(result).toContainText(secret);

    // A fresh salt and nonce every time: same input, different file.
    await demo.getByRole('button', { name: 'Cifra', exact: true }).click();
    await expect(cipher).not.toHaveText(first ?? '');
  });

  test('rifiuta la passphrase sbagliata e un bit alterato', async ({ page }) => {
    const demo = page.getByTestId('crypto-demo');
    await demo.getByRole('button', { name: 'Cifra', exact: true }).click();
    await expect(page.getByTestId('crypto-cipher')).toBeVisible();
    const result = page.getByTestId('crypto-result');

    await page.getByTestId('crypto-attempt').fill('passphrase sbagliata');
    await demo.getByRole('button', { name: 'Decifra' }).click();
    await expect(result).toHaveAttribute('data-ok', 'false');

    await page.getByTestId('crypto-attempt').fill('il mare di notte');
    await demo.getByRole('button', { name: 'Altera un bit e prova ad aprirlo' }).click();
    await demo.getByRole('button', { name: 'Decifra' }).click();
    await expect(result).toHaveAttribute('data-ok', 'false');

    await demo.getByRole('button', { name: 'Ripristina il bit' }).click();
    await demo.getByRole('button', { name: 'Decifra' }).click();
    await expect(result).toHaveAttribute('data-ok', 'true');
  });

  test('non accetta passphrase troppo corte', async ({ page }) => {
    await page.getByTestId('crypto-passphrase').fill('corta');
    await page.getByTestId('crypto-demo').getByRole('button', { name: 'Cifra', exact: true }).click();
    await expect(page.getByTestId('crypto-demo').getByRole('alert')).toBeVisible();
    await expect(page.getByTestId('crypto-cipher')).toHaveCount(0);
  });

  test('il laboratorio usa le costanti fisiche dell’app', async ({ page }) => {
    const dart = repo('apps/mobile/lib/motion/motion_tokens.dart');
    const springs = [...dart.matchAll(/static const (\w+) = SpringDescription\(mass: ([\d.]+), stiffness: (\d+), damping: (\d+)\)/g)];
    expect(springs.map((match) => match[1])).toEqual(['snappy', 'fluid', 'heavy', 'pop', 'odometer']);
    const lab = page.getByTestId('physics-lab');
    for (const [, name = '', mass = '', stiffness = '', damping = ''] of springs) {
      await lab.getByRole('button', { name: new RegExp(`^${name}`) }).click();
      await expect(page.getByTestId('spring-massa')).toHaveText(Number(mass).toFixed(2).replace('.', ','));
      await expect(page.getByTestId('spring-rigidità')).toHaveText(stiffness);
      await expect(page.getByTestId('spring-smorzamento')).toHaveText(damping);
    }
  });

  test('la molla sposta il disco e si può rilanciare', async ({ page }) => {
    const lab = page.getByTestId('physics-lab');
    const puck = page.getByTestId('spring-puck');
    const x = async () => (await puck.boundingBox())?.x ?? 0;
    await lab.scrollIntoViewIfNeeded();
    const start = await x();
    await lab.getByRole('button', { name: 'Lancia snappy' }).click();
    await expect.poll(x).toBeGreaterThan(start + 100);
    await lab.getByRole('button', { name: 'Lancia snappy' }).click();
    await expect.poll(async () => Math.abs((await x()) - start)).toBeLessThan(3);
  });
});
