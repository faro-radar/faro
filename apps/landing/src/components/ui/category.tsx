import { Car, FileSignature, HeartPulse, House, IdCard, Repeat, ShieldCheck, Sparkles, type LucideIcon } from 'lucide-react';
import type { Category } from '../../lib/types';

/** Same labels, icons and accents as `Category` in faro-core. */
export const CATEGORY: Record<Category, { label: string; icon: LucideIcon; color: string; ink: string }> = {
  identity_document: { label: 'Documenti', icon: IdCard, color: 'var(--cat-identity)', ink: 'var(--identity-ink)' },
  warranty_return: { label: 'Garanzie & Resi', icon: ShieldCheck, color: 'var(--cat-warranty)', ink: 'var(--warranty-ink)' },
  subscription_trial: { label: 'Abbonamenti & Prove', icon: Repeat, color: 'var(--cat-subscription)', ink: 'var(--subscription-ink)' },
  contract_promo: { label: 'Contratti & Promo', icon: FileSignature, color: 'var(--cat-contract)', ink: 'var(--contract-ink)' },
  vehicle_asset: { label: 'Auto & Moto', icon: Car, color: 'var(--cat-vehicle)', ink: 'var(--vehicle-ink)' },
  home_maintenance: { label: 'Casa', icon: House, color: 'var(--cat-home)', ink: 'var(--home-ink)' },
  health_recurring: { label: 'Salute', icon: HeartPulse, color: 'var(--cat-health)', ink: 'var(--health-ink)' },
  custom: { label: 'Altro', icon: Sparkles, color: 'var(--text-secondary)', ink: 'var(--text-secondary)' },
};

export function CategoryBadge({ category, size = 36 }: { category: Category; size?: number }) {
  const { icon: Icon, color } = CATEGORY[category];
  return (
    <span
      aria-hidden="true"
      className="grid shrink-0 place-items-center rounded-inner"
      style={{ width: size, height: size, color, backgroundColor: `color-mix(in srgb, ${color} 15%, transparent)` }}
    >
      <Icon size={size * 0.5} strokeWidth={2} />
    </span>
  );
}
