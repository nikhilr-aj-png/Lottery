import React, { useEffect, useMemo, useState } from 'react';
import {
  Crown,
  CheckCircle2,
  Calendar,
  Clock,
  ShieldCheck,
  Sparkles,
  Wallet,
  AlertCircle,
  Loader2,
  History,
  Tag,
  X,
  ArrowRight,
  Gift,
  Trophy,
} from 'lucide-react';
import { useLottery } from '../context/LotteryContext';
import {
  VipPlanId,
  computeCalendarVipExpiry,
  normalizeVipConfig,
} from '../utils/vipPricing';

function formatDiscountLabel(pct: number): string {
  if (!Number.isFinite(pct) || pct <= 0) return '0';
  const rounded2 = Math.round(pct * 100) / 100;
  return Number.isInteger(rounded2) ? String(rounded2) : rounded2.toFixed(2).replace(/\.?0+$/, '');
}

function formatRemaining(ms: number): string {
  const totalSecs = Math.max(0, Math.floor(ms / 1000));
  const days = Math.floor(totalSecs / 86400);
  const hrs = Math.floor((totalSecs % 86400) / 3600);
  const mins = Math.floor((totalSecs % 3600) / 60);
  const secs = totalSecs % 60;
  return `${days}d ${String(hrs).padStart(2, '0')}:${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
}

export default function VipMembershipPage() {
  const {
    user,
    profile,
    wallet,
    platformSettings,
    fetchPlatformSettings,
    isVipMember = false,
    vipMembershipPrice = 25,
    vipPlans,
    vipMembershipLogs = [],
    getServerNowMs,
    purchaseVipMembership,
    setActiveTab,
    setWalletModalTab,
    setIsAuthModalOpen,
  } = useLottery();

  const [nowTick, setNowTick] = useState<number>(() => (getServerNowMs ? getServerNowMs() : Date.now()));
  const [confirmPlanId, setConfirmPlanId] = useState<VipPlanId | null>(null);
  const [isValidatingPrice, setIsValidatingPrice] = useState(false);
  const [isProcessingPurchase, setIsProcessingPurchase] = useState(false);
  const [idempotencyKey, setIdempotencyKey] = useState('');
  const [purchaseError, setPurchaseError] = useState('');
  const [purchaseSuccessMsg, setPurchaseSuccessMsg] = useState('');

  useEffect(() => {
    const timer = setInterval(() => {
      setNowTick(getServerNowMs ? getServerNowMs() : Date.now());
    }, 1000);
    return () => clearInterval(timer);
  }, [getServerNowMs]);

  const vipConfig = useMemo(() => {
    return normalizeVipConfig(
      vipPlans || platformSettings?.vipPlans,
      Number(platformSettings?.vipMembershipPrice ?? vipMembershipPrice ?? 25),
      platformSettings?.vipPurchasesEnabled,
      platformSettings?.vipRenewalsEnabled
    );
  }, [vipPlans, platformSettings, vipMembershipPrice]);

  const planList = useMemo(
    () => [vipConfig.plans['1_month'], vipConfig.plans['2_months'], vipConfig.plans['1_year']],
    [vipConfig]
  );

  const vipExpiresAtMs = profile?.vip_expires_at ? new Date(profile.vip_expires_at).getTime() : null;
  const vipActivatedAtMs = profile?.vip_activated_at ? new Date(profile.vip_activated_at).getTime() : null;
  const remainingMs = vipExpiresAtMs ? Math.max(0, vipExpiresAtMs - nowTick) : 0;
  const isTimedVip = Boolean(vipExpiresAtMs);
  const isPermanentAdminVip = Boolean(isVipMember && !isTimedVip);
  const wasExpiredVip = Boolean(!isVipMember && (profile?.vip_status === 'expired' || (vipExpiresAtMs && vipExpiresAtMs <= nowTick)));
  const isActionAllowedByPolicy = isVipMember ? vipConfig.vipRenewalsEnabled : vipConfig.vipPurchasesEnabled;

  const currentPlanLabel =
    profile?.vip_plan_id === '1_month'
      ? '1 Month'
      : profile?.vip_plan_id === '2_months'
        ? '2 Months'
        : profile?.vip_plan_id === '1_year'
          ? '1 Year'
          : profile?.vip_source === 'admin_granted'
            ? 'Admin Granted'
            : 'VIP Access';

  const confirmPlan = confirmPlanId ? vipConfig.plans[confirmPlanId] : null;
  const walletBalance = Number(wallet?.balance || 0);

  const handleOpenConfirmation = async (planId: VipPlanId) => {
    if (!user?.id) {
      setIsAuthModalOpen?.(true);
      return;
    }
    setPurchaseError('');
    setPurchaseSuccessMsg('');
    setIsValidatingPrice(true);
    try {
      await fetchPlatformSettings?.();
    } catch {
      // Fall back cleanly to latest synchronized settings
    } finally {
      setIsValidatingPrice(false);
    }
    setIdempotencyKey(`vip-sub-${planId}-${user.id}-${Date.now()}`);
    setConfirmPlanId(planId);
  };

  const handleConfirmPurchase = async () => {
    if (!confirmPlan || isProcessingPurchase) return;
    setPurchaseError('');
    setPurchaseSuccessMsg('');
    setIsProcessingPurchase(true);
    try {
      const res: any = await purchaseVipMembership?.(confirmPlan.id, idempotencyKey);
      if (!res?.success) {
        setPurchaseError(res?.error || 'VIP Membership purchase failed.');
        return;
      }
      setPurchaseSuccessMsg(
        res?.is_renewal
          ? `VIP Membership extended cleanly (${confirmPlan.label})! New expiration is active.`
          : `Welcome to EarnFlow VIP (${confirmPlan.label})! All VIP Events & Rewards are now unlocked.`
      );
      setConfirmPlanId(null);
    } finally {
      setIsProcessingPurchase(false);
    }
  };

  return (
    <div
      data-testid="vip-membership-page"
      className="w-full max-w-6xl mx-auto px-2.5 xs:px-4 sm:px-6 lg:px-8 py-4 sm:py-6 space-y-5 sm:space-y-6 text-left animate-in fade-in duration-200"
    >
      {/* 1. Page Header & Authoritative Membership Status */}
      <section className="rounded-2xl p-4 sm:p-6 bg-gradient-to-br from-[#141A29] via-[#101522] to-[#0B0F19] border border-amber-500/30 shadow-xl space-y-4">
        <div className="flex flex-col md:flex-row md:items-start justify-between gap-4">
          <div className="flex items-start gap-3 min-w-0">
            <div className="w-11 h-11 sm:w-12 sm:h-12 rounded-2xl bg-amber-500/20 border border-amber-400/40 text-amber-300 flex items-center justify-center shrink-0 shadow-[0_0_20px_rgba(245,196,81,0.18)]">
              <Crown className="w-6 h-6" />
            </div>
            <div className="space-y-1 min-w-0">
              <div className="flex flex-wrap items-center gap-2">
                <h1 className="font-display font-black text-xl sm:text-2xl lg:text-3xl text-white tracking-tight">
                  VIP <span className="text-amber-400">Membership</span>
                </h1>
                <span
                  data-testid="vip-page-status-badge"
                  className={`px-2.5 py-0.5 rounded-full text-[10px] sm:text-[11px] font-mono-numbers font-black uppercase border ${
                    isVipMember
                      ? 'bg-amber-500/20 text-amber-300 border-amber-400/50'
                      : wasExpiredVip
                        ? 'bg-rose-500/15 text-rose-300 border-rose-500/35'
                        : 'bg-slate-800/90 text-slate-300 border-slate-700'
                  }`}
                >
                  {isVipMember ? 'ACTIVE VIP PLAYER' : wasExpiredVip ? 'VIP EXPIRED · NORMAL' : 'NORMAL PLAYER'}
                </span>
              </div>
              <p className="text-xs sm:text-sm text-[#94A3B8] leading-relaxed max-w-2xl">
                Unlock VIP-exclusive Four-Digit Lottery draws, enhanced VIP Daily Bonus &amp; Spin Wheel rewards, and VIP promotional perks with transparent USDT pricing.
              </p>
            </div>
          </div>

          <div className="p-3 rounded-xl bg-[#07090d]/85 border border-[#1F2737] flex items-center justify-between md:justify-start gap-3 shrink-0 min-w-0">
            <div className="min-w-0">
              <span className="text-[10px] uppercase font-bold tracking-wider text-[#94A3B8] block">
                Wallet Balance
              </span>
              <span className="font-mono-numbers font-black text-sm sm:text-base text-emerald-400 truncate block">
                {walletBalance.toFixed(2)} USDT
              </span>
            </div>
            <button
              type="button"
              onClick={() => {
                setWalletModalTab?.('deposit');
                setActiveTab?.('wallet');
              }}
              className="px-3 py-1.5 rounded-lg bg-emerald-500/15 hover:bg-emerald-500/25 border border-emerald-500/35 text-emerald-300 text-xs font-bold inline-flex items-center gap-1 cursor-pointer shrink-0 transition-colors"
            >
              <Wallet className="w-3.5 h-3.5" />
              <span>Wallet</span>
            </button>
          </div>
        </div>

        {/* Active / Expired Status Details */}
        {isVipMember && (
          <div
            data-testid="vip-active-summary"
            className="grid grid-cols-1 xs:grid-cols-2 lg:grid-cols-4 gap-2.5 pt-2 border-t border-amber-500/20 text-xs font-mono-numbers"
          >
            <div className="p-2.5 rounded-xl bg-[#07090d]/80 border border-[#1F2737] min-w-0">
              <span className="text-[10px] uppercase text-[#94A3B8] block">Current Plan</span>
              <strong className="text-amber-300 font-bold truncate block">{currentPlanLabel}</strong>
            </div>
            <div className="p-2.5 rounded-xl bg-[#07090d]/80 border border-[#1F2737] min-w-0">
              <span className="text-[10px] uppercase text-[#94A3B8] block">Activated</span>
              <strong className="text-white font-semibold truncate block">
                {vipActivatedAtMs ? new Date(vipActivatedAtMs).toLocaleDateString() : 'Active'}
              </strong>
            </div>
            <div className="p-2.5 rounded-xl bg-[#07090d]/80 border border-[#1F2737] min-w-0">
              <span className="text-[10px] uppercase text-[#94A3B8] block">Expiration Date</span>
              <strong data-testid="vip-page-expiry" className="text-white font-semibold truncate block">
                {vipExpiresAtMs ? new Date(vipExpiresAtMs).toLocaleString() : 'Lifetime / Admin Granted'}
              </strong>
            </div>
            <div className="p-2.5 rounded-xl bg-[#07090d]/80 border border-[#1F2737] min-w-0">
              <span className="text-[10px] uppercase text-[#94A3B8] block">Remaining Validity</span>
              <strong data-testid="vip-page-remaining" className="text-emerald-400 font-bold truncate block">
                {vipExpiresAtMs ? formatRemaining(remainingMs) : 'Active'}
              </strong>
            </div>
          </div>
        )}

        {/* VIP Benefits Strip */}
        <div className="grid grid-cols-1 xs:grid-cols-2 lg:grid-cols-4 gap-2 pt-1">
          {[
            { icon: Trophy, label: 'VIP-Only Lottery Pools', color: 'text-amber-300 bg-amber-500/10 border-amber-500/25' },
            { icon: Sparkles, label: 'VIP Spin Wheel Multiplier', color: 'text-emerald-300 bg-emerald-500/10 border-emerald-500/25' },
            { icon: Gift, label: 'VIP 7-Day Check-In Rewards', color: 'text-purple-300 bg-purple-500/10 border-purple-500/25' },
            { icon: ShieldCheck, label: 'Instant USDT TRC-20 Access', color: 'text-cyan-300 bg-cyan-500/10 border-cyan-500/25' },
          ].map((b) => {
            const Icon = b.icon;
            return (
              <div
                key={b.label}
                className={`px-3 py-2 rounded-xl border text-[11px] sm:text-xs font-semibold flex items-center gap-2 min-w-0 ${b.color}`}
              >
                <Icon className="w-3.5 h-3.5 shrink-0" />
                <span className="truncate">{b.label}</span>
              </div>
            );
          })}
        </div>
      </section>

      {/* Live Purchase Feedback */}
      {purchaseSuccessMsg && (
        <div
          data-testid="vip-purchase-success"
          className="p-3.5 sm:p-4 rounded-2xl bg-emerald-500/15 border border-emerald-500/40 text-emerald-200 text-xs sm:text-sm flex items-start gap-2.5"
        >
          <CheckCircle2 className="w-5 h-5 text-emerald-400 shrink-0 mt-0.5" />
          <div className="flex-1 min-w-0">
            <p className="font-bold text-white">VIP Membership Activated</p>
            <p className="text-xs text-emerald-200/90 mt-0.5">{purchaseSuccessMsg}</p>
          </div>
        </div>
      )}

      {purchaseError && (
        <div
          data-testid="vip-purchase-error"
          className="p-3.5 sm:p-4 rounded-2xl bg-red-950/40 border border-red-500/40 text-red-200 text-xs sm:text-sm flex items-start gap-2.5"
        >
          <AlertCircle className="w-5 h-5 text-red-400 shrink-0 mt-0.5" />
          <div className="flex-1 min-w-0">
            <p className="font-bold text-red-200">Unable to Complete Purchase</p>
            <p className="text-xs text-red-300/90 mt-0.5">{purchaseError}</p>
          </div>
        </div>
      )}

      {/* Administrator Policy Notice if purchases or renewals are paused */}
      {!isPermanentAdminVip && !isActionAllowedByPolicy && (
        <div className="p-3.5 rounded-2xl bg-amber-500/10 border border-amber-500/35 text-amber-200 text-xs sm:text-sm flex items-center gap-2.5">
          <AlertCircle className="w-4 h-4 text-amber-400 shrink-0" />
          <span>
            {isVipMember
              ? 'VIP Membership renewals are currently paused by the administrator.'
              : 'New VIP Membership purchases are currently paused by the administrator.'}
          </span>
        </div>
      )}

      {/* 2. Membership Plans Section */}
      {!isPermanentAdminVip ? (
        <section className="space-y-3">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
                <Calendar className="w-4 h-4 text-amber-400 shrink-0" />
                <span>{isVipMember ? 'Renew or Extend VIP Membership' : 'Choose Your VIP Plan'}</span>
              </h2>
              <p className="text-xs text-[#94A3B8] mt-0.5">
                {isVipMember
                  ? 'Early renewal extends validity seamlessly from your current expiration timestamp.'
                  : `Monthly Base Price: ${vipConfig.monthlyBasePrice.toFixed(2)} USDT · Longer plans include admin-configured savings.`}
              </p>
            </div>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-3 gap-3.5 sm:gap-4 lg:gap-5">
            {planList.map((plan) => {
              const hasDiscount = plan.discount_percent > 0 && plan.saved_amount > 0;
              const isBestValue = plan.id === '1_year';
              const isCanPurchase = plan.enabled && isActionAllowedByPolicy;
              const previewExpiry = computeCalendarVipExpiry(nowTick, vipExpiresAtMs, isVipMember, plan.id);

              return (
                <article
                  key={plan.id}
                  data-testid={`vip-plan-card-${plan.id}`}
                  className={`relative rounded-2xl p-4 sm:p-5 border flex flex-col justify-between gap-4 min-w-0 transition-all ${
                    !plan.enabled
                      ? 'bg-[#0B0F19]/80 border-[#1F2737] opacity-60'
                      : isBestValue
                        ? 'bg-gradient-to-b from-amber-500/15 via-[#111827] to-[#0B0F19] border-amber-400/60 shadow-[0_0_28px_rgba(245,196,81,0.14)]'
                        : 'bg-[#101624] border-[#252D3D] hover:border-amber-500/45'
                  }`}
                >
                  <div className="space-y-3 min-w-0">
                    {/* Plan Header Row */}
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <span className="font-display font-extrabold text-base sm:text-lg text-white">
                        {plan.label}
                      </span>

                      <div className="flex flex-wrap items-center gap-1.5">
                        {isBestValue && plan.enabled && (
                          <span className="px-2 py-0.5 rounded-full bg-amber-400 text-black text-[10px] font-black uppercase tracking-wider">
                            Best Value
                          </span>
                        )}
                        {hasDiscount && (
                          <span
                            data-testid={`vip-plan-discount-${plan.id}`}
                            className="px-2 py-0.5 rounded-full bg-emerald-500/20 text-emerald-300 border border-emerald-500/40 text-[10px] font-mono-numbers font-black"
                          >
                            {formatDiscountLabel(plan.discount_percent)}% OFF
                          </span>
                        )}
                        {!plan.enabled && (
                          <span className="px-2 py-0.5 rounded-full bg-rose-500/15 text-rose-300 border border-rose-500/35 text-[10px] font-bold">
                            Unavailable
                          </span>
                        )}
                      </div>
                    </div>

                    {/* Price & Savings Block */}
                    <div className="p-3 rounded-xl bg-[#07090d]/85 border border-[#1F2737] space-y-1.5">
                      {hasDiscount && (
                        <div className="flex flex-wrap items-center justify-between gap-1 text-xs font-mono-numbers">
                          <span className="text-[#94A3B8]">Original Price:</span>
                          <span
                            data-testid={`vip-plan-original-${plan.id}`}
                            className="text-slate-400 line-through"
                          >
                            {plan.original_price.toFixed(2)} USDT
                          </span>
                        </div>
                      )}

                      <div className="flex items-baseline justify-between gap-2 flex-wrap">
                        <span className="text-xs text-[#CBD5E1] font-semibold">Final Price</span>
                        <div className="font-mono-numbers font-black text-xl sm:text-2xl text-amber-300">
                          <span data-testid={`vip-plan-final-${plan.id}`}>{plan.price.toFixed(2)}</span>{' '}
                          <span className="text-xs font-bold text-amber-400">USDT</span>
                        </div>
                      </div>

                      {hasDiscount ? (
                        <div className="pt-1 border-t border-[#1F2737] flex items-center justify-between gap-1 text-[11px] font-mono-numbers text-emerald-400 font-bold">
                          <span className="inline-flex items-center gap-1">
                            <Tag className="w-3 h-3 shrink-0" />
                            <span>You Save</span>
                          </span>
                          <span data-testid={`vip-plan-saved-${plan.id}`}>
                            {plan.saved_amount.toFixed(2)} USDT
                          </span>
                        </div>
                      ) : (
                        <div className="pt-1 border-t border-[#1F2737] text-[11px] font-mono-numbers text-[#94A3B8]">
                          Standard monthly base rate ({plan.months} calendar month)
                        </div>
                      )}
                    </div>

                    {/* Validity Preview */}
                    <div className="text-[11px] text-[#94A3B8] flex items-center justify-between gap-2 font-mono-numbers">
                      <span className="inline-flex items-center gap-1">
                        <Clock className="w-3 h-3 text-amber-400 shrink-0" />
                        <span>{isVipMember ? 'New Expiry:' : 'Valid Until:'}</span>
                      </span>
                      <strong className="text-white">{previewExpiry.toLocaleDateString()}</strong>
                    </div>
                  </div>

                  {/* Purchase / Renewal Button */}
                  <button
                    type="button"
                    data-testid={`vip-buy-btn-${plan.id}`}
                    disabled={!isCanPurchase || isValidatingPrice || isProcessingPurchase}
                    onClick={() => handleOpenConfirmation(plan.id)}
                    className={`w-full min-h-[44px] py-2.5 px-4 rounded-xl text-xs sm:text-sm font-black uppercase tracking-wider flex items-center justify-center gap-2 transition-all ${
                      isCanPurchase
                        ? 'btn-gold cursor-pointer shadow-lg'
                        : 'bg-[#141924] text-[#64748B] border border-[#1F2737] cursor-not-allowed'
                    }`}
                  >
                    {isValidatingPrice ? (
                      <Loader2 className="w-4 h-4 animate-spin" />
                    ) : (
                      <Crown className="w-4 h-4 shrink-0" />
                    )}
                    <span>
                      {!plan.enabled
                        ? 'Plan Unavailable'
                        : isVipMember
                          ? 'Renew Membership'
                          : 'Buy Membership'}
                    </span>
                  </button>
                </article>
              );
            })}
          </div>
        </section>
      ) : (
        <div className="p-4 sm:p-5 rounded-2xl bg-emerald-500/10 border border-emerald-500/30 text-xs sm:text-sm text-emerald-200 flex items-center gap-2.5">
          <CheckCircle2 className="w-5 h-5 text-emerald-400 shrink-0" />
          <span>Your account currently holds permanent Admin-Granted VIP status. No subscription renewal is required.</span>
        </div>
      )}

      {/* 3. Purchase Confirmation Panel / Modal */}
      {confirmPlan && (
        <div
          data-testid="vip-purchase-confirm-modal"
          className="fixed inset-0 z-50 bg-black/80 backdrop-blur-sm flex items-center justify-center p-2.5 sm:p-4 overflow-y-auto"
          onClick={() => !isProcessingPurchase && setConfirmPlanId(null)}
        >
          <div
            className="w-full max-w-lg max-h-[94dvh] overflow-y-auto rounded-2xl bg-[#0F1420] border border-amber-500/45 shadow-2xl p-3.5 sm:p-6 space-y-3 sm:space-y-4 text-left animate-in zoom-in-95 duration-150 my-auto"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex items-start justify-between gap-3">
              <div className="flex items-center gap-2.5 min-w-0">
                <div className="w-10 h-10 rounded-xl bg-amber-500/20 border border-amber-400/40 text-amber-300 flex items-center justify-center shrink-0">
                  <Crown className="w-5 h-5" />
                </div>
                <div className="min-w-0">
                  <h3 className="font-display font-black text-base sm:text-lg text-white">
                    {isVipMember ? 'Confirm VIP Renewal' : 'Confirm VIP Purchase'}
                  </h3>
                  <p className="text-xs text-[#94A3B8]">
                    Prices verified directly from live backend configuration
                  </p>
                </div>
              </div>
              <button
                type="button"
                disabled={isProcessingPurchase}
                onClick={() => setConfirmPlanId(null)}
                aria-label="Close confirmation"
                className="w-8 h-8 rounded-lg bg-[#161D30] text-[#94A3B8] hover:text-white flex items-center justify-center cursor-pointer shrink-0"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="p-3.5 rounded-xl bg-[#07090d] border border-[#1F2737] space-y-2 text-xs font-mono-numbers">
              <div className="flex items-center justify-between gap-2">
                <span className="text-[#94A3B8]">Selected Duration</span>
                <strong className="text-white font-bold">{confirmPlan.label}</strong>
              </div>
              <div className="flex items-center justify-between gap-2">
                <span className="text-[#94A3B8]">Original Price</span>
                <span className="text-slate-300">{confirmPlan.original_price.toFixed(2)} USDT</span>
              </div>
              <div className="flex items-center justify-between gap-2">
                <span className="text-[#94A3B8]">Discount Applied</span>
                <span className="text-emerald-400 font-bold">
                  {formatDiscountLabel(confirmPlan.discount_percent)}% (−{confirmPlan.saved_amount.toFixed(2)} USDT)
                </span>
              </div>
              <div className="pt-2 border-t border-[#1F2737] flex items-center justify-between gap-2 text-sm">
                <span className="text-white font-bold">Amount to Deduct</span>
                <strong data-testid="vip-confirm-deduct-amount" className="text-amber-300 font-black">
                  {confirmPlan.price.toFixed(2)} USDT
                </strong>
              </div>
              <div className="flex items-center justify-between gap-2">
                <span className="text-[#94A3B8]">Current Wallet Balance</span>
                <strong className="text-emerald-400 font-bold">{walletBalance.toFixed(2)} USDT</strong>
              </div>
              <div className="flex items-center justify-between gap-2">
                <span className="text-[#94A3B8]">Balance After Purchase</span>
                <strong className={walletBalance >= confirmPlan.price ? 'text-white font-bold' : 'text-red-400 font-bold'}>
                  {walletBalance >= confirmPlan.price
                    ? `${(walletBalance - confirmPlan.price).toFixed(2)} USDT`
                    : 'Insufficient Funds'}
                </strong>
              </div>
              <div className="flex items-center justify-between gap-2">
                <span className="text-[#94A3B8]">{isVipMember ? 'Extended Expiry' : 'New Expiry Date'}</span>
                <strong className="text-white">
                  {computeCalendarVipExpiry(nowTick, vipExpiresAtMs, isVipMember, confirmPlan.id).toLocaleDateString()}
                </strong>
              </div>
            </div>

            {walletBalance < confirmPlan.price ? (
              <div
                data-testid="vip-insufficient-balance-box"
                className="p-3.5 rounded-xl bg-red-950/35 border border-red-500/40 space-y-3"
              >
                <p className="text-xs text-red-200 leading-relaxed">
                  Insufficient wallet balance ({walletBalance.toFixed(2)} USDT). This plan requires{' '}
                  <strong>{confirmPlan.price.toFixed(2)} USDT</strong>. No amount has been deducted.
                </p>
                <div className="flex flex-col xs:flex-row gap-2">
                  <button
                    type="button"
                    onClick={() => setConfirmPlanId(null)}
                    className="flex-1 py-2.5 px-3 rounded-xl bg-[#141924] text-[#94A3B8] hover:text-white border border-[#272a31] text-xs font-bold cursor-pointer"
                  >
                    Cancel
                  </button>
                  <button
                    type="button"
                    data-testid="vip-go-wallet-btn"
                    onClick={() => {
                      setConfirmPlanId(null);
                      setWalletModalTab?.('deposit');
                      setActiveTab?.('wallet');
                    }}
                    className="flex-1 py-2.5 px-3 rounded-xl bg-emerald-500 hover:bg-emerald-400 text-black text-xs font-black flex items-center justify-center gap-1.5 cursor-pointer"
                  >
                    <Wallet className="w-3.5 h-3.5" />
                    <span>Add Funds in Wallet</span>
                    <ArrowRight className="w-3.5 h-3.5" />
                  </button>
                </div>
              </div>
            ) : (
              <div className="flex flex-col-reverse xs:flex-row items-stretch xs:items-center justify-end gap-2.5">
                <button
                  type="button"
                  data-testid="vip-confirm-cancel-btn"
                  disabled={isProcessingPurchase}
                  onClick={() => setConfirmPlanId(null)}
                  className="xs:flex-1 py-2.5 px-4 rounded-xl bg-[#141924] text-[#94A3B8] hover:text-white border border-[#272a31] text-xs font-bold cursor-pointer"
                >
                  Cancel
                </button>
                <button
                  type="button"
                  data-testid="vip-upgrade-confirm-btn"
                  disabled={isProcessingPurchase}
                  onClick={handleConfirmPurchase}
                  className="xs:flex-[1.5] py-2.5 px-5 rounded-xl btn-gold text-xs font-black uppercase tracking-wider flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50"
                >
                  {isProcessingPurchase ? (
                    <>
                      <Loader2 className="w-4 h-4 animate-spin" />
                      <span>Processing...</span>
                    </>
                  ) : (
                    <span>
                      {isVipMember
                        ? `Confirm Renewal · ${confirmPlan.price.toFixed(2)} USDT`
                        : `Confirm Purchase · ${confirmPlan.price.toFixed(2)} USDT`}
                    </span>
                  )}
                </button>
              </div>
            )}
          </div>
        </div>
      )}

      {/* 4. Membership Purchase History */}
      <section
        data-testid="vip-purchase-history"
        className="rounded-2xl bg-[#0F1420] border border-[#1F2737] p-4 sm:p-5 space-y-3"
      >
        <div className="flex items-center justify-between gap-2">
          <h2 className="font-display font-bold text-sm sm:text-base text-white flex items-center gap-2">
            <History className="w-4 h-4 text-amber-400 shrink-0" />
            <span>Membership Purchase History</span>
          </h2>
          <span className="text-[11px] font-mono-numbers text-[#94A3B8]">
            {vipMembershipLogs.length} Record(s)
          </span>
        </div>

        {!Array.isArray(vipMembershipLogs) || vipMembershipLogs.length === 0 ? (
          <div className="p-6 rounded-xl bg-[#07090d]/70 border border-[#1F2737] text-center text-xs text-[#94A3B8]">
            No VIP membership purchases recorded yet.
          </div>
        ) : (
          <>
            {/* Mobile Compact Cards (< 768px) */}
            <div className="space-y-2.5 md:hidden">
              {vipMembershipLogs.map((log: any) => {
                const origPrice = Number(log.original_price ?? log.paid_amount ?? 0);
                const discPct = Number(log.discount_percent ?? 0);
                const paidAmt = Number(log.paid_amount ?? 0);
                const statusStr = String(log.status || log.action_type || 'active').toUpperCase();
                return (
                  <div
                    key={log.id}
                    className="p-3 rounded-xl bg-[#07090d] border border-[#1F2737] space-y-2 text-xs font-mono-numbers"
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className="font-bold text-white truncate">
                        {log.plan_label || log.action_type}
                      </span>
                      <span
                        className={`px-2 py-0.5 rounded-full text-[10px] font-bold uppercase ${
                          log.status === 'active'
                            ? 'bg-emerald-500/15 text-emerald-300 border border-emerald-500/30'
                            : log.status === 'expired'
                              ? 'bg-rose-500/15 text-rose-300 border border-rose-500/30'
                              : 'bg-slate-800 text-slate-300 border border-slate-700'
                        }`}
                      >
                        {statusStr}
                      </span>
                    </div>
                    <div className="grid grid-cols-2 gap-1.5 text-[11px] text-[#94A3B8]">
                      <div>Original: <span className="text-slate-200">{origPrice.toFixed(2)} USDT</span></div>
                      <div>Discount: <span className="text-emerald-400">{formatDiscountLabel(discPct)}%</span></div>
                      <div>Paid: <strong className="text-amber-300">{paidAmt.toFixed(2)} USDT</strong></div>
                      <div>Purchased: <span className="text-slate-200">{log.created_at ? new Date(log.created_at).toLocaleDateString() : '-'}</span></div>
                      <div>Start: <span className="text-slate-200">{log.starts_at ? new Date(log.starts_at).toLocaleDateString() : '-'}</span></div>
                      <div>Expires: <span className="text-slate-200">{log.expires_at ? new Date(log.expires_at).toLocaleDateString() : 'Permanent'}</span></div>
                    </div>
                  </div>
                );
              })}
            </div>

            {/* Desktop & Tablet Table (>= 768px) */}
            <div className="hidden md:block overflow-x-auto">
              <table className="w-full text-left border-collapse text-xs font-mono-numbers">
                <thead>
                  <tr className="border-b border-[#1F2737] text-[10px] uppercase tracking-wider text-[#94A3B8]">
                    <th className="py-2.5 pr-3">Plan</th>
                    <th className="py-2.5 pr-3">Purchased</th>
                    <th className="py-2.5 pr-3">Original</th>
                    <th className="py-2.5 pr-3">Discount</th>
                    <th className="py-2.5 pr-3">Amount Paid</th>
                    <th className="py-2.5 pr-3">Start Date</th>
                    <th className="py-2.5 pr-3">Expiration Date</th>
                    <th className="py-2.5">Status</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-[#1F2737]/70">
                  {vipMembershipLogs.map((log: any) => {
                    const origPrice = Number(log.original_price ?? log.paid_amount ?? 0);
                    const discPct = Number(log.discount_percent ?? 0);
                    const paidAmt = Number(log.paid_amount ?? 0);
                    const statusStr = String(log.status || log.action_type || 'active').toUpperCase();
                    return (
                      <tr key={log.id} className="hover:bg-white/[0.02]">
                        <td className="py-2.5 pr-3 font-bold text-white whitespace-nowrap">
                          {log.plan_label || log.action_type}
                        </td>
                        <td className="py-2.5 pr-3 text-[#94A3B8] whitespace-nowrap">
                          {log.created_at ? new Date(log.created_at).toLocaleDateString() : '-'}
                        </td>
                        <td className="py-2.5 pr-3 text-slate-300 whitespace-nowrap">
                          {origPrice.toFixed(2)} USDT
                        </td>
                        <td className="py-2.5 pr-3 text-emerald-400 whitespace-nowrap">
                          {formatDiscountLabel(discPct)}%
                        </td>
                        <td className="py-2.5 pr-3 font-bold text-amber-300 whitespace-nowrap">
                          {paidAmt.toFixed(2)} USDT
                        </td>
                        <td className="py-2.5 pr-3 text-slate-300 whitespace-nowrap">
                          {log.starts_at ? new Date(log.starts_at).toLocaleDateString() : '-'}
                        </td>
                        <td className="py-2.5 pr-3 text-slate-300 whitespace-nowrap">
                          {log.expires_at ? new Date(log.expires_at).toLocaleDateString() : 'Permanent'}
                        </td>
                        <td className="py-2.5 whitespace-nowrap">
                          <span
                            className={`px-2 py-0.5 rounded-full text-[10px] font-bold uppercase ${
                              log.status === 'active'
                                ? 'bg-emerald-500/15 text-emerald-300 border border-emerald-500/30'
                                : log.status === 'expired'
                                  ? 'bg-rose-500/15 text-rose-300 border border-rose-500/30'
                                  : 'bg-slate-800 text-slate-300 border border-slate-700'
                            }`}
                          >
                            {statusStr}
                          </span>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          </>
        )}
      </section>
    </div>
  );
}
