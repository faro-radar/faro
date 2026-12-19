import { VerifiedBadge } from './VerifiedBadge';

/** Top of the developers page: what is here, and the verdict of the report. */
export function DevelopersIntro() {
  return (
    <section id="top" aria-labelledby="developers-title" className="pt-32 pb-16 md:pt-40">
      <div className="shell">
        <VerifiedBadge />
        <h1 id="developers-title" className="display mt-7 max-w-[16ch] text-[clamp(2.4rem,6vw,4.6rem)]">
          Come è fatto FARO.
        </h1>
        <p className="mt-6 max-w-[58ch] text-[1.08rem] leading-relaxed text-ink-2">
          Un motore in Rust che gira nativo sul telefono e in WebAssembly qui sotto, un’app Flutter con quattro shader GLSL, backup
          cifrati e una suite di test che a ogni commit decide se questa pagina può essere pubblicata.
        </p>
      </div>
    </section>
  );
}
