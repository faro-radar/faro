// Draws the FARO icon and writes every launcher size for iOS, Android and the
// landing page. Uses the Chromium installed for the Playwright tests:
//
//   node apps/mobile/tool/icon/generate.mjs
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..', '..', '..');
const require = createRequire(join(ROOT, 'apps', 'landing', 'package.json'));
const { chromium } = require('@playwright/test');

const OBSIDIAN = '#0A0C0F';
const GOLD = '#E8B85F';
const CORAL = '#FF6B4A';

/**
 * The Living Horizon as a mark: arc, beacon and beam on a 1024 grid.
 * `bold` thickens the strokes for the tiny sizes, `scale` shrinks the drawing
 * into the safe zone of Android adaptive icons.
 */
function mark({ background = true, bold = false, scale = 1, mono = false } = {}) {
  const stroke = bold ? 54 : 34;
  const beacon = bold ? 66 : 50;
  const gold = mono ? '#FFFFFF' : GOLD;
  const place = `translate(${512 * (1 - scale)} ${512 * (1 - scale)}) scale(${scale})`;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <defs>
    <radialGradient id="sky" cx="512" cy="560" r="620" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${GOLD}" stop-opacity=".46"/>
      <stop offset=".34" stop-color="#B9812F" stop-opacity=".2"/>
      <stop offset="1" stop-color="${OBSIDIAN}" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="halo" cx="512" cy="560" r="300" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFE9BE" stop-opacity=".95"/>
      <stop offset=".25" stop-color="${GOLD}" stop-opacity=".6"/>
      <stop offset=".5" stop-color="${GOLD}" stop-opacity=".24"/>
      <stop offset=".75" stop-color="${GOLD}" stop-opacity=".07"/>
      <stop offset="1" stop-color="${GOLD}" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="arc" x1="60" x2="964" y1="0" y2="0" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${CORAL}" stop-opacity=".75"/>
      <stop offset=".5" stop-color="#FFD88F"/>
      <stop offset="1" stop-color="${CORAL}" stop-opacity=".75"/>
    </linearGradient>
    <linearGradient id="beam" x1="512" y1="560" x2="770" y2="170" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFE3A8" stop-opacity=".78"/>
      <stop offset="1" stop-color="${GOLD}" stop-opacity="0"/>
    </linearGradient>
    <clipPath id="above"><path d="M-200 -200H1224V1224H-200Z"/></clipPath>
  </defs>
  ${background ? `<rect width="1024" height="1024" fill="${OBSIDIAN}"/><rect width="1024" height="1024" fill="url(#sky)"/>` : ''}
  <g transform="${place}">
    ${mono ? '' : '<path d="M512 560 640 60 1010 250Z" fill="url(#beam)"/>'}
    ${background ? `<path d="M-80 812A860 860 0 0 1 1104 812V1200H-80Z" fill="${OBSIDIAN}"/>` : ''}
    ${mono ? '' : '<circle cx="512" cy="560" r="300" fill="url(#halo)"/>'}
    <path d="M${background ? '-60 800' : '112 706'}A860 860 0 0 1 ${background ? '1084 800' : '912 706'}" fill="none" stroke="${mono ? '#FFFFFF' : 'url(#arc)'}" stroke-width="${stroke}" stroke-linecap="round"/>
    <circle cx="512" cy="560" r="${beacon}" fill="${mono ? gold : '#FFF3D9'}"/>
    <circle cx="744" cy="${bold ? 420 : 432}" r="${bold ? 40 : 27}" fill="${mono ? gold : CORAL}"/>
  </g>
</svg>`;
}

const browser = await chromium.launch();
const page = await browser.newPage();

/** PNG of `svg` at `size`; opaque images carry no alpha (App Store rule). */
async function render(svg, size, opaque) {
  await page.setViewportSize({ width: size, height: size });
  await page.setContent(`<style>html,body{margin:0;background:${opaque ? OBSIDIAN : 'transparent'}}svg{display:block;width:${size}px;height:${size}px}</style>${svg}`);
  return page.screenshot({ type: 'png', omitBackground: !opaque });
}

const save = (path, data) => {
  const file = join(ROOT, path);
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, data);
};

// iOS: every size listed by the asset catalog.
const appIcon = 'apps/mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset';
for (const { size, scale, filename } of JSON.parse(readFileSync(join(ROOT, appIcon, 'Contents.json'), 'utf8')).images) {
  const pixels = Math.round(Number(size.split('x')[0]) * Number(scale.replace('x', '')));
  save(`${appIcon}/${filename}`, await render(mark({ bold: pixels < 90 }), pixels, true));
}
for (const [suffix, factor] of [['', 1], ['@2x', 2], ['@3x', 3]]) {
  save(`apps/mobile/ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage${suffix}.png`, await render(mark({ background: false }), 168 * factor, false));
}

// Android: legacy icons, adaptive layers (108 dp canvas, 66 dp safe zone) and
// the monochrome layer of themed icons.
const res = 'apps/mobile/android/app/src/main/res';
for (const [density, factor] of Object.entries({ mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 })) {
  save(`${res}/mipmap-${density}/ic_launcher.png`, await render(mark({ bold: factor < 2 }), 48 * factor, true));
  save(`${res}/mipmap-${density}/ic_launcher_foreground.png`, await render(mark({ background: false, scale: 0.74 }), 108 * factor, false));
  // Status bar icon: white shape on transparent, 24 dp.
  save(`${res}/drawable-${density}/ic_stat_faro.png`, await render(mark({ background: false, bold: true, mono: true, scale: 1.12 }), 24 * factor, false));
  save(`${res}/mipmap-${density}/ic_launcher_monochrome.png`, await render(mark({ background: false, scale: 0.74, bold: true, mono: true }), 108 * factor, false));
}

// Landing
save('apps/landing/public/apple-touch-icon.png', await render(mark(), 180, true));
save('apps/landing/public/favicon.svg', mark({ bold: true }).replace('<rect width="1024" height="1024" fill="#0A0C0F"/>', '<rect width="1024" height="1024" rx="230" fill="#0A0C0F"/>').replace('<rect width="1024" height="1024" fill="url(#sky)"/>', '<rect width="1024" height="1024" rx="230" fill="url(#sky)"/>'));

await browser.close();
console.log('Icone FARO scritte per iOS, Android e landing');
