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

// Frutiger Aero: sky, meadow, glossy aqua arc (lib/design_system/tokens.dart).
const SKY_TOP = '#2F9FE0';
const SKY_HORIZON = '#D8F2FF';
const MEADOW = '#5FC24A';
const MEADOW_DARK = '#2E8A3C';
const AQUA = '#4FC3F7';
const CORAL = '#FF8A5B';

/**
 * The Living Horizon as an Aero mark: a glossy arc over a green hill, a pearly
 * beacon and its beam, under a glass highlight, on a 1024 grid.
 * `bold` thickens the strokes for the tiny sizes, `scale` shrinks the drawing
 * into the safe zone of Android adaptive icons, `mono` is a white silhouette.
 */
function mark({ background = true, bold = false, scale = 1, mono = false } = {}) {
  const stroke = bold ? 54 : 34;
  const beacon = bold ? 66 : 50;
  const place = `translate(${512 * (1 - scale)} ${512 * (1 - scale)}) scale(${scale})`;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1024" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${SKY_TOP}"/>
      <stop offset=".78" stop-color="${SKY_HORIZON}"/>
    </linearGradient>
    <linearGradient id="hill" x1="0" y1="760" x2="0" y2="1024" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${MEADOW}"/>
      <stop offset="1" stop-color="${MEADOW_DARK}"/>
    </linearGradient>
    <radialGradient id="halo" cx="512" cy="560" r="300" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity=".95"/>
      <stop offset=".3" stop-color="${AQUA}" stop-opacity=".55"/>
      <stop offset=".7" stop-color="${AQUA}" stop-opacity=".12"/>
      <stop offset="1" stop-color="${AQUA}" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="arc" x1="60" x2="964" y1="0" y2="0" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#1E88C8"/>
      <stop offset=".5" stop-color="#FFFFFF"/>
      <stop offset="1" stop-color="#1E88C8"/>
    </linearGradient>
    <linearGradient id="beam" x1="512" y1="560" x2="770" y2="170" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity=".8"/>
      <stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/>
    </linearGradient>
    <linearGradient id="gloss" x1="0" y1="0" x2="0" y2="520" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity=".55"/>
      <stop offset="1" stop-color="#FFFFFF" stop-opacity=".04"/>
    </linearGradient>
    <radialGradient id="pearl" cx="0" cy="0" r="1" gradientTransform="translate(492 540) scale(${beacon * 1.3})" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF"/>
      <stop offset="1" stop-color="#BDEBFF"/>
    </radialGradient>
  </defs>
  ${background ? `<rect width="1024" height="1024" fill="url(#sky)"/>` : ''}
  <g transform="${place}">
    ${mono ? '' : '<path d="M512 560 640 60 1010 250Z" fill="url(#beam)"/>'}
    ${background ? `<path d="M-80 812A860 860 0 0 1 1104 812V1200H-80Z" fill="url(#hill)"/>` : ''}
    ${mono ? '' : '<circle cx="512" cy="560" r="300" fill="url(#halo)"/>'}
    <path d="M${background ? '-60 800' : '112 706'}A860 860 0 0 1 ${background ? '1084 800' : '912 706'}" fill="none" stroke="${mono ? '#FFFFFF' : 'url(#arc)'}" stroke-width="${stroke}" stroke-linecap="round"/>
    <circle cx="512" cy="560" r="${beacon}" fill="${mono ? '#FFFFFF' : 'url(#pearl)'}" ${mono ? '' : 'stroke="#FFFFFF" stroke-width="6"'}/>
    <circle cx="744" cy="${bold ? 420 : 432}" r="${bold ? 40 : 27}" fill="${mono ? '#FFFFFF' : CORAL}" ${mono ? '' : 'stroke="#FFFFFF" stroke-width="6"'}/>
  </g>
  ${background && !mono ? '<path d="M0 0H1024V430C760 360 300 360 0 470Z" fill="url(#gloss)"/>' : ''}
</svg>`;
}

const browser = await chromium.launch();
const page = await browser.newPage();

/** PNG of `svg` at `size`; opaque images carry no alpha (App Store rule). */
async function render(svg, size, opaque) {
  await page.setViewportSize({ width: size, height: size });
  await page.setContent(`<style>html,body{margin:0;background:${opaque ? SKY_TOP : 'transparent'}}svg{display:block;width:${size}px;height:${size}px}</style>${svg}`);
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
// Rounded like an app icon; everything else is clipped to the same squircle.
save(
  'apps/landing/public/favicon.svg',
  mark({ bold: true })
    .replace('</defs>', '<clipPath id="round"><rect width="1024" height="1024" rx="230"/></clipPath></defs><g clip-path="url(#round)">')
    .replace('</svg>', '</g></svg>'),
);

await browser.close();
console.log('Icone FARO scritte per iOS, Android e landing');
