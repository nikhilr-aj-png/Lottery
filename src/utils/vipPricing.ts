export type VipPlanId = '1_month' | '2_months' | '1_year';

export interface VipPlanComputed {
  id: VipPlanId;
  label: string;
  months: number;
  duration_months: number;
  duration_years: number;
  base_monthly_price: number;
  original_price: number;
  discount_percent: number;
  discount_amount: number;
  saved_amount: number;
  price: number;
  enabled: boolean;
}

export interface NormalizedVipConfig {
  monthlyBasePrice: number;
  vipPurchasesEnabled: boolean;
  vipRenewalsEnabled: boolean;
  plans: Record<VipPlanId, VipPlanComputed>;
}

function roundMoney(val: number): number {
  return Math.round((Number(val) + Number.EPSILON) * 100) / 100;
}

function clampDiscount(val: number): number {
  if (!Number.isFinite(val)) return 0;
  return Math.min(100, Math.max(0, val));
}

/**
 * Authoritative shared pricing calculation matching backend:
 *   Original Plan Price = Monthly Base Price * Months
 *   Discount Amount = Original Plan Price * (Discount % / 100)
 *   Final Payable Price = Original Plan Price - Discount Amount
 */
export function calculateVipPlanPricing(
  planId: VipPlanId,
  monthlyBasePrice: number,
  discountPercent: number,
  enabled: boolean = true
): VipPlanComputed {
  const safeBase = Number.isFinite(monthlyBasePrice) && monthlyBasePrice > 0 ? roundMoney(monthlyBasePrice) : 25;
  const months = planId === '1_month' ? 1 : planId === '2_months' ? 2 : 12;
  const label = planId === '1_month' ? '1 Month' : planId === '2_months' ? '2 Months' : '1 Year';
  const safePct = planId === '1_month' ? 0 : clampDiscount(discountPercent);

  const originalPrice = roundMoney(safeBase * months);
  const discountAmount = roundMoney((originalPrice * safePct) / 100);
  const finalPrice = Math.max(0, roundMoney(originalPrice - discountAmount));

  return {
    id: planId,
    label,
    months,
    duration_months: planId === '1_year' ? 0 : months,
    duration_years: planId === '1_year' ? 1 : 0,
    base_monthly_price: safeBase,
    original_price: originalPrice,
    discount_percent: Number(safePct.toFixed(4)),
    discount_amount: discountAmount,
    saved_amount: discountAmount,
    price: finalPrice,
    enabled: Boolean(enabled),
  };
}

export function normalizeVipConfig(
  rawPlans: any,
  fallbackOneMonth: number = 25,
  rawPurchasesEnabled?: boolean,
  rawRenewalsEnabled?: boolean
): NormalizedVipConfig {
  const rawBase = Number(
    rawPlans?.['1_month']?.price ??
      rawPlans?.['1_month']?.base_monthly_price ??
      fallbackOneMonth
  );
  const monthlyBasePrice = Number.isFinite(rawBase) && rawBase > 0 ? roundMoney(rawBase) : 25;

  const resolveDiscountPct = (planId: '2_months' | '1_year', months: number, defaultPct: number): number => {
    const rawPlan = rawPlans?.[planId];
    if (rawPlan && rawPlan.discount_percent !== undefined && rawPlan.discount_percent !== null) {
      const parsed = Number(rawPlan.discount_percent);
      if (Number.isFinite(parsed)) return clampDiscount(parsed);
    }
    const rawLegacyPrice = Number(rawPlan?.price);
    const original = monthlyBasePrice * months;
    if (Number.isFinite(rawLegacyPrice) && rawLegacyPrice >= 0 && original > 0) {
      return clampDiscount(((1 - rawLegacyPrice / original) * 100));
    }
    return defaultPct;
  };

  const d2 = resolveDiscountPct('2_months', 2, 10);
  const d3 = resolveDiscountPct('1_year', 12, 20);

  const vipPurchasesEnabled =
    rawPurchasesEnabled !== undefined
      ? Boolean(rawPurchasesEnabled)
      : rawPlans?._meta?.vipPurchasesEnabled !== undefined
        ? Boolean(rawPlans._meta.vipPurchasesEnabled)
        : true;

  const vipRenewalsEnabled =
    rawRenewalsEnabled !== undefined
      ? Boolean(rawRenewalsEnabled)
      : rawPlans?._meta?.vipRenewalsEnabled !== undefined
        ? Boolean(rawPlans._meta.vipRenewalsEnabled)
        : true;

  return {
    monthlyBasePrice,
    vipPurchasesEnabled,
    vipRenewalsEnabled,
    plans: {
      '1_month': calculateVipPlanPricing('1_month', monthlyBasePrice, 0, rawPlans?.['1_month']?.enabled !== false),
      '2_months': calculateVipPlanPricing('2_months', monthlyBasePrice, d2, rawPlans?.['2_months']?.enabled !== false),
      '1_year': calculateVipPlanPricing('1_year', monthlyBasePrice, d3, rawPlans?.['1_year']?.enabled !== false),
    },
  };
}

/**
 * Calendar-exact VIP expiry computation matching server-side PostgreSQL _compute_vip_expiry.
 * Clamps end-of-month dates safely (e.g., Jan 31 + 1 month -> Feb 28/29).
 */
export function computeCalendarVipExpiry(
  nowMs: number,
  existingExpiresAtMs: number | null,
  isVipActive: boolean,
  planId: VipPlanId
): Date {
  const base =
    isVipActive && existingExpiresAtMs && existingExpiresAtMs > nowMs
      ? new Date(existingExpiresAtMs)
      : new Date(nowMs);
  const d = new Date(base.getTime());
  const origDate = d.getUTCDate();

  if (planId === '1_month' || planId === '2_months') {
    const addM = planId === '1_month' ? 1 : 2;
    d.setUTCMonth(d.getUTCMonth() + addM);
    if (d.getUTCDate() !== origDate) {
      d.setUTCDate(0);
    }
  } else {
    d.setUTCFullYear(d.getUTCFullYear() + 1);
    if (d.getUTCDate() !== origDate) {
      d.setUTCDate(0);
    }
  }

  return d;
}
