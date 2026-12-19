import { ArrowDown, BadgeCheck, CircleAlert, LoaderCircle } from 'lucide-react';
import { useReport } from '../../lib/report';

/** The technical promise, and what the test report says about it. */
export function VerifiedBadge() {
  const state = useReport();
  const report = state.status === 'ready' ? state.report : null;
  const verified = report?.stage === 'final' && report.status === 'passed';
  const failed = report !== null && report.totals.failed + report.totals.checks - report.totals.checksPassed > 0;
  const verdict = verified
    ? 'All Tests Verified'
    : failed
      ? 'Test non superati'
      : state.status === 'missing'
        ? 'Report non generato'
        : 'Verifica in corso';
  const Icon = verified ? BadgeCheck : failed ? CircleAlert : LoaderCircle;
  return (
    <a
      href="#test"
      data-testid="verified-badge"
      className="group inline-flex max-w-full items-center gap-2.5 rounded-full border border-hairline bg-glass py-2 pr-3.5 pl-2.5 text-[12px] leading-snug font-semibold text-ink-2 backdrop-blur-md transition-colors hover:text-ink"
    >
      <Icon size={17} aria-hidden="true" className={`shrink-0 ${verified ? 'text-calm-ink' : failed ? 'text-urgent-ink' : 'text-beacon-ink'}`} />
      <span>100% Rust Core • 120fps Impeller • Zero Cloud • {verdict}</span>
      <ArrowDown size={13} aria-hidden="true" className="shrink-0 transition-transform group-hover:translate-y-0.5" />
    </a>
  );
}
