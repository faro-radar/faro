/** Wire types of `faro-core` (serde camelCase), as returned by faro-wasm. */

export type Category =
  | 'identity_document'
  | 'warranty_return'
  | 'subscription_trial'
  | 'contract_promo'
  | 'vehicle_asset'
  | 'home_maintenance'
  | 'health_recurring'
  | 'custom';

export type HorizonStatus = 'expired' | 'urgent' | 'action_window' | 'approaching' | 'calm' | 'resolved';

export type RecurrenceType = 'none' | 'monthly' | 'quarterly' | 'semiannual' | 'annual' | 'biennial' | 'custom_days';

export type SpanKind =
  | 'amount'
  | 'promo_amount'
  | 'due_date'
  | 'purchase_date'
  | 'notice'
  | 'warranty'
  | 'return_window'
  | 'trial'
  | 'recurrence'
  | 'category'
  | 'provider'
  | 'pack';

export type ActionKitKind = 'cancellation' | 'legal_warranty' | 'withdrawal' | 'renewal_quote';

export interface TokenSpan {
  /** UTF-16 offsets into the input: usable directly with `String.slice`. */
  start: number;
  end: number;
  kind: SpanKind;
  label: string;
}

export interface Inference {
  field: string;
  label: string;
}

export interface ParsedCapture {
  input: string;
  language: 'it' | 'en';
  title: string | null;
  provider: string | null;
  category: Category | null;
  amountCents: number | null;
  currency: string;
  postPromoAmountCents: number | null;
  isPromoCliff: boolean;
  dueDate: string | null;
  purchaseDate: string | null;
  noticePeriodDays: number | null;
  warrantyMonths: number | null;
  returnWindowDays: number | null;
  isTrial: boolean;
  trialDays: number | null;
  recurrenceType: RecurrenceType | null;
  packFlags: ('travel' | 'emergency')[];
  spans: TokenSpan[];
  inferences: Inference[];
  confidence: number;
}

export interface Item {
  id: number;
  spaceId: number;
  title: string;
  provider: string | null;
  category: Category;
  purchaseDate: string | null;
  dueDate: string;
  noticePeriodDays: number;
  recurrenceType: RecurrenceType;
  amountCents: number | null;
  currency: string;
  isPromoCliff: boolean;
  postPromoAmountCents: number | null;
  [key: string]: unknown;
}

export interface Horizon {
  itemId: number;
  status: HorizonStatus;
  focus: 'due' | 'return_window';
  focusDate: string;
  dueDate: string;
  actionWindowStart: string;
  daysUntilDue: number;
  daysUntilFocus: number;
  daysUntilActionWindow: number;
  urgentThresholdDays: number;
  cycleStart: string;
  progressRatio: number;
  actionZoneStartRatio: number;
  returnWindow: { deadline: string; windowDays: number; daysLeft: number; isOpen: boolean } | null;
  warrantyEnd: string | null;
  annualizedCostCents: number | null;
  monthlyEquivalentCents: number | null;
  annualPromoJumpRiskCents: number | null;
  isSnoozed: boolean;
  headline: string;
}

export interface CaptureResult {
  parsed: ParsedCapture;
  item: Item | null;
  horizon: Horizon | null;
  actionKits: ActionKitKind[];
}

export interface HorizonSummary {
  headline: string;
  tone: HorizonStatus;
  urgentCount: number;
  actionWindowCount: number;
  approachingCount: number;
  calmCount: number;
  monthlyEquivalentCents: number;
  annualPromoRiskCents: number;
}

export interface RadarNode {
  itemId: number;
  t: number;
  lane: number;
  status: HorizonStatus;
  weight: number;
}

export interface ProjectedPayment {
  itemId: number;
  title: string;
  date: string;
  amountCents: number;
  category: Category;
  isPostPromo: boolean;
}

export interface MonthBucket {
  year: number;
  month: number;
  label: string;
  totalCents: number;
  isHeavy: boolean;
  payments: ProjectedPayment[];
}

export interface CostProjection {
  months: MonthBucket[];
  totalCents: number;
  monthlyAverageCents: number;
  peakThresholdCents: number;
  heavyMonthIndices: number[];
}

export interface Space {
  id: number;
  name: string;
}

export interface DemoVault {
  today: string;
  spaces: Space[];
  items: Item[];
  horizons: Horizon[];
  summary: HorizonSummary;
  radar: RadarNode[];
  projection: CostProjection;
  savedThisYearCents: number;
}

export interface ActionKitDocument {
  kind: ActionKitKind;
  title: string;
  subject: string;
  body: string;
  legalBasis: string | null;
  recipientHint: string | null;
  channels: string[];
  missingFields: string[];
}

export interface KdfParameters {
  memoryKib: number;
  iterations: number;
  parallelism: number;
}

export interface EncryptedEnvelope {
  format: string;
  version: number;
  cipher: string;
  kdf: KdfParameters & { algorithm: string; version: number; salt: string };
  nonce: string;
  ciphertext: string;
}
