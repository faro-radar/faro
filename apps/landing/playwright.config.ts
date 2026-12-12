import { defineConfig, devices } from '@playwright/test';

const PORT = 4173;
const finalReport = process.env['FARO_FINAL_REPORT'] === '1';

export default defineConfig({
  testDir: './tests/e2e',
  fullyParallel: true,
  forbidOnly: Boolean(process.env['CI']),
  // Software WebGL uses several threads per page: more workers only make the
  // frames slower, not the run faster.
  workers: process.env['CI'] ? 2 : 4,
  // A test that only passes the second time is a failing test.
  retries: 0,
  reporter: 'list',
  timeout: 45_000,
  expect: { timeout: 10_000 },
  // `@final` tests look at the published report: the verification script runs
  // them alone, after the report that already contains all the others.
  ...(finalReport ? { grep: /@final/ } : { grepInvert: /@final/ }),
  use: {
    baseURL: `http://localhost:${PORT}/faro/`,
    locale: 'it-IT',
    timezoneId: 'Europe/Rome',
    // Full traces snapshot the DOM at every step and slow the run tenfold.
    screenshot: 'only-on-failure',
    // Software WebGL: the hero shader runs on machines without a GPU too.
    launchOptions: { args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'] },
  },
  projects: [
    { name: 'Desktop Chromium', use: { ...devices['Desktop Chrome'], viewport: { width: 1440, height: 900 } } },
    { name: 'Mobile Chromium', use: { ...devices['Pixel 7'] } },
  ],
  webServer: {
    command: 'npm run preview',
    url: `http://localhost:${PORT}/faro/`,
    reuseExistingServer: !process.env['CI'],
    timeout: 60_000,
  },
});
