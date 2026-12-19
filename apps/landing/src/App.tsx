import { MotionConfig } from 'motion/react';
import { Backstage } from './components/backstage/Backstage';
import { Footer } from './components/Footer';
import { Hero } from './components/hero/Hero';
import { Nav } from './components/Nav';
import { Playground } from './components/playground/Playground';
import { Problem } from './components/problem/Problem';
import { AppTour } from './components/home/AppTour';
import { Faq } from './components/home/Faq';
import { Privacy } from './components/home/Privacy';
import { DevelopersIntro } from './components/tests/DevelopersIntro';
import { VerifiedTestsDashboard } from './components/tests/VerifiedTestsDashboard';
import { EngineProvider } from './lib/engine';
import { ReportProvider } from './lib/report';
import { ThemeProvider } from './lib/theme';

export type Page = 'home' | 'developers';

/** `home`: the product, for everyone. `developers`: how it is made, tests included. */
export function App({ page }: { page: Page }) {
  return (
    <MotionConfig reducedMotion="user">
      <ThemeProvider>
        <EngineProvider>
          <ReportProvider>
            <a
              href="#contenuto"
              className="fixed top-3 left-3 z-[60] -translate-y-20 rounded-full bg-beacon px-4 py-2.5 text-sm font-bold text-on-beacon focus:translate-y-0"
            >
              Vai al contenuto
            </a>
            <Nav page={page} />
            <main id="contenuto">
              {page === 'home' ? (
                <>
                  <Hero />
                  <Problem />
                  <Playground />
                  <AppTour />
                  <Privacy />
                  <Faq />
                </>
              ) : (
                <>
                  <DevelopersIntro />
                  <Playground variant="developers" />
                  <Backstage />
                  <VerifiedTestsDashboard />
                </>
              )}
            </main>
            <Footer page={page} />
          </ReportProvider>
        </EngineProvider>
      </ThemeProvider>
    </MotionConfig>
  );
}
