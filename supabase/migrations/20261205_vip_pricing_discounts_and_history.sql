-- ============================================================================
-- Migration: 20261205_vip_pricing_discounts_and_history.sql
-- Purpose:
--   1. Extend public.vip_membership_logs with authoritative original_price,
--      discount_percent, and discount_amount audit columns (preserving history).
--   2. Store base monthly price + percentage discounts + purchase/renewal master
--      toggles in platform_settings ('vip_plans' & 'global').
--   3. Update admin_update_platform_settings_secure to validate and compute
--      Original Price = Base * Months, Discount, Final Price server-side.
--   4. Update purchase_vip_membership_secure to enforce purchase/renewal toggles,
--      plan availability, server-side pricing/discounts, atomic deduction,
--      calendar validity, and ledger + membership history logging.
--   5. Add sync_my_vip_expiry_secure() so expired timed VIP accounts cleanly
--      revert to normal in DB while preserving all purchase & ledger records.
-- ============================================================================

-- 1. Additive audit columns on public.vip_membership_logs
ALTER TABLE public.vip_membership_logs
  ADD COLUMN IF NOT EXISTS original_price numeric,
  ADD COLUMN IF NOT EXISTS discount_percent numeric NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS discount_amount numeric NOT NULL DEFAULT 0;

UPDATE public.vip_membership_logs
SET original_price = COALESCE(original_price, paid_amount, 0),
    discount_percent = COALESCE(discount_percent, 0),
    discount_amount = COALESCE(discount_amount, 0)
WHERE original_price IS NULL;

-- 2. Upgrade existing vip_plans & global settings with base + discount_percent + toggles
DO $$
DECLARE
  v_global jsonb;
  v_plans jsonb;
  v_base numeric;
  v_p2_existing numeric;
  v_p3_existing numeric;
  v_d2 numeric;
  v_d3 numeric;
  v_orig2 numeric;
  v_orig3 numeric;
  v_disc2_amt numeric;
  v_disc3_amt numeric;
  v_final2 numeric;
  v_final3 numeric;
  v_next_plans jsonb;
  v_purchases_enabled boolean;
  v_renewals_enabled boolean;
BEGIN
  SELECT value INTO v_global FROM public.platform_settings WHERE key = 'global';
  SELECT value INTO v_plans FROM public.platform_settings WHERE key = 'vip_plans';
  v_global := COALESCE(v_global, '{}'::jsonb);
  v_plans := COALESCE(v_plans, v_global->'vipPlans', '{}'::jsonb);

  v_base := ROUND(COALESCE(
    NULLIF(trim(COALESCE(v_plans->'1_month'->>'price', '')), '')::numeric,
    NULLIF(trim(COALESCE(v_global->>'vipMembershipPrice', '')), '')::numeric,
    25.00
  ), 2);
  IF v_base <= 0 THEN v_base := 25.00; END IF;

  v_p2_existing := COALESCE(NULLIF(trim(COALESCE(v_plans->'2_months'->>'price', '')), '')::numeric, ROUND(v_base * 2 * 0.9, 2));
  v_p3_existing := COALESCE(NULLIF(trim(COALESCE(v_plans->'1_year'->>'price', '')), '')::numeric, ROUND(v_base * 12 * 0.6667, 2));

  v_orig2 := ROUND(v_base * 2, 2);
  v_orig3 := ROUND(v_base * 12, 2);

  v_d2 := COALESCE(
    NULLIF(trim(COALESCE(v_plans->'2_months'->>'discount_percent', '')), '')::numeric,
    CASE WHEN v_orig2 > 0 AND v_p2_existing <= v_orig2 THEN ROUND((1.0 - (v_p2_existing / v_orig2)) * 100.0, 2) ELSE 10 END
  );
  v_d3 := COALESCE(
    NULLIF(trim(COALESCE(v_plans->'1_year'->>'discount_percent', '')), '')::numeric,
    CASE WHEN v_orig3 > 0 AND v_p3_existing <= v_orig3 THEN ROUND((1.0 - (v_p3_existing / v_orig3)) * 100.0, 4) ELSE 33.3333 END
  );

  v_d2 := LEAST(100, GREATEST(0, v_d2));
  v_d3 := LEAST(100, GREATEST(0, v_d3));

  v_disc2_amt := ROUND(v_orig2 * v_d2 / 100.0, 2);
  v_disc3_amt := ROUND(v_orig3 * v_d3 / 100.0, 2);
  v_final2 := GREATEST(0, ROUND(v_orig2 - v_disc2_amt, 2));
  v_final3 := GREATEST(0, ROUND(v_orig3 - v_disc3_amt, 2));

  v_purchases_enabled := COALESCE(
    (v_plans->'_meta'->>'vipPurchasesEnabled')::boolean,
    (v_global->>'vipPurchasesEnabled')::boolean,
    true
  );
  v_renewals_enabled := COALESCE(
    (v_plans->'_meta'->>'vipRenewalsEnabled')::boolean,
    (v_global->>'vipRenewalsEnabled')::boolean,
    true
  );

  v_next_plans := jsonb_build_object(
    '1_month', jsonb_build_object(
      'id', '1_month',
      'label', '1 Month',
      'months', 1,
      'duration_months', 1,
      'duration_years', 0,
      'base_monthly_price', v_base,
      'original_price', v_base,
      'discount_percent', 0,
      'discount_amount', 0,
      'price', v_base,
      'enabled', COALESCE((v_plans->'1_month'->>'enabled')::boolean, true)
    ),
    '2_months', jsonb_build_object(
      'id', '2_months',
      'label', '2 Months',
      'months', 2,
      'duration_months', 2,
      'duration_years', 0,
      'base_monthly_price', v_base,
      'original_price', v_orig2,
      'discount_percent', ROUND(v_d2, 2),
      'discount_amount', v_disc2_amt,
      'price', v_final2,
      'enabled', COALESCE((v_plans->'2_months'->>'enabled')::boolean, true)
    ),
    '1_year', jsonb_build_object(
      'id', '1_year',
      'label', '1 Year',
      'months', 12,
      'duration_months', 0,
      'duration_years', 1,
      'base_monthly_price', v_base,
      'original_price', v_orig3,
      'discount_percent', ROUND(v_d3, 4),
      'discount_amount', v_disc3_amt,
      'price', v_final3,
      'enabled', COALESCE((v_plans->'1_year'->>'enabled')::boolean, true)
    ),
    '_meta', jsonb_build_object(
      'vipPurchasesEnabled', v_purchases_enabled,
      'vipRenewalsEnabled', v_renewals_enabled
    )
  );

  INSERT INTO public.platform_settings (key, value, updated_at)
  VALUES ('vip_plans', v_next_plans, now())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

  UPDATE public.platform_settings
  SET value = v_global || jsonb_build_object(
    'vipMembershipPrice', v_base,
    'vipPurchasesEnabled', v_purchases_enabled,
    'vipRenewalsEnabled', v_renewals_enabled,
    'vipPlans', v_next_plans
  ),
  updated_at = now()
  WHERE key = 'global';
END $$;

-- 3. Update admin_update_platform_settings_secure with Base Monthly Price + Discount % Validation
CREATE OR REPLACE FUNCTION public.admin_update_platform_settings_secure(p_payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_admin_uid uuid := auth.uid();
  v_admin_email text;
  v_prev_global jsonb := '{}'::jsonb;
  v_prev_plans jsonb := '{}'::jsonb;
  v_next_global jsonb;
  v_min_wd numeric;
  v_max_wd numeric;
  v_house_fee numeric;
  v_vip_price numeric;
  v_username_fee numeric;
  v_retention numeric;
  v_support_email text;
  v_apk_url text;
  v_clean_wheel jsonb;
  v_in_plans jsonb;
  v_base numeric;
  v_d2 numeric;
  v_d3 numeric;
  v_orig1 numeric;
  v_orig2 numeric;
  v_orig3 numeric;
  v_disc2_amt numeric;
  v_disc3_amt numeric;
  v_p1 numeric;
  v_p2 numeric;
  v_p3 numeric;
  v_e1 boolean;
  v_e2 boolean;
  v_e3 boolean;
  v_purchases_enabled boolean;
  v_renewals_enabled boolean;
  v_clean_plans jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Admin privileges required.');
  END IF;

  SELECT value INTO v_prev_global FROM public.platform_settings WHERE key = 'global';
  SELECT value INTO v_prev_plans FROM public.platform_settings WHERE key = 'vip_plans';
  v_prev_global := (COALESCE(v_prev_global, '{}'::jsonb) - 'treasuryTrc20' - 'defaultWinnerSharePercent') #- '{spinWheelSettings,require_kyc}';
  v_prev_plans := COALESCE(v_prev_plans, v_prev_global->'vipPlans', '{}'::jsonb);

  v_min_wd := ROUND(COALESCE(NULLIF(trim(COALESCE(p_payload->>'minWithdrawal', '')), '')::numeric, (v_prev_global->>'minWithdrawal')::numeric, 5), 2);
  v_max_wd := ROUND(COALESCE(NULLIF(trim(COALESCE(p_payload->>'maxWithdrawal', '')), '')::numeric, (v_prev_global->>'maxWithdrawal')::numeric, 10000), 2);
  v_house_fee := ROUND(COALESCE(NULLIF(trim(COALESCE(p_payload->>'houseFeePercent', '')), '')::numeric, (v_prev_global->>'houseFeePercent')::numeric, 5), 2);
  v_username_fee := ROUND(COALESCE(NULLIF(trim(COALESCE(p_payload->>'usernameChangeFee', '')), '')::numeric, (v_prev_global->>'usernameChangeFee')::numeric, 5), 2);
  v_retention := COALESCE(NULLIF(trim(COALESCE(p_payload->>'resultsRetentionHours', '')), '')::numeric, (v_prev_global->>'resultsRetentionHours')::numeric, 1);
  v_support_email := COALESCE(NULLIF(trim(COALESCE(p_payload->>'supportEmail', '')), ''), v_prev_global->>'supportEmail', 'earnflow.user@gmail.com');
  v_apk_url := COALESCE(NULLIF(trim(COALESCE(p_payload->>'apkDownloadUrl', '')), ''), v_prev_global->>'apkDownloadUrl', '/download/earnflow.apk');

  v_in_plans := COALESCE(p_payload->'vipPlans', v_prev_plans);

  -- Resolve authoritative 1-Month Base Price
  v_base := ROUND(COALESCE(
    NULLIF(trim(COALESCE(v_in_plans->'1_month'->>'price', '')), '')::numeric,
    NULLIF(trim(COALESCE(v_in_plans->'1_month'->>'base_monthly_price', '')), '')::numeric,
    NULLIF(trim(COALESCE(p_payload->>'vipMembershipPrice', '')), '')::numeric,
    (v_prev_plans->'1_month'->>'price')::numeric,
    (v_prev_global->>'vipMembershipPrice')::numeric,
    25.00
  ), 2);

  IF v_base IS NULL OR v_base <= 0 OR v_base > 100000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'One-month VIP base price must be greater than 0 and up to 100,000 USDT.');
  END IF;

  -- Resolve 2-Month & 1-Year Discount Percentages (0% - 100%)
  IF (v_in_plans->'2_months') ? 'discount_percent' THEN
    v_d2 := NULLIF(trim(COALESCE(v_in_plans->'2_months'->>'discount_percent', '')), '')::numeric;
  ELSIF (v_in_plans->'2_months') ? 'price' AND v_base > 0 THEN
    v_d2 := ROUND((1.0 - (NULLIF(trim(COALESCE(v_in_plans->'2_months'->>'price', '')), '')::numeric / (v_base * 2.0))) * 100.0, 2);
  ELSE
    v_d2 := COALESCE((v_prev_plans->'2_months'->>'discount_percent')::numeric, 10);
  END IF;

  IF (v_in_plans->'1_year') ? 'discount_percent' THEN
    v_d3 := NULLIF(trim(COALESCE(v_in_plans->'1_year'->>'discount_percent', '')), '')::numeric;
  ELSIF (v_in_plans->'1_year') ? 'price' AND v_base > 0 THEN
    v_d3 := ROUND((1.0 - (NULLIF(trim(COALESCE(v_in_plans->'1_year'->>'price', '')), '')::numeric / (v_base * 12.0))) * 100.0, 4);
  ELSE
    v_d3 := COALESCE((v_prev_plans->'1_year'->>'discount_percent')::numeric, 20);
  END IF;

  IF v_d2 IS NULL OR v_d2 < 0 OR v_d2 > 100 OR v_d3 IS NULL OR v_d3 < 0 OR v_d3 > 100 THEN
    RETURN jsonb_build_object('success', false, 'error', 'VIP discount percentages must be between 0% and 100%.');
  END IF;

  -- Authoritative Pricing Formula: Original = Base * Months; Discount = Original * pct / 100; Final = Original - Discount
  v_orig1 := v_base;
  v_orig2 := ROUND(v_base * 2.0, 2);
  v_orig3 := ROUND(v_base * 12.0, 2);
  v_disc2_amt := ROUND(v_orig2 * v_d2 / 100.0, 2);
  v_disc3_amt := ROUND(v_orig3 * v_d3 / 100.0, 2);
  v_p1 := v_orig1;
  v_p2 := ROUND(v_orig2 - v_disc2_amt, 2);
  v_p3 := ROUND(v_orig3 - v_disc3_amt, 2);

  IF v_p1 <= 0 OR v_p2 < 0 OR v_p3 < 0 OR v_p2 > 1000000 OR v_p3 > 1000000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Calculated VIP plan final prices cannot be negative or invalid.');
  END IF;

  v_e1 := COALESCE((v_in_plans->'1_month'->>'enabled')::boolean, (v_prev_plans->'1_month'->>'enabled')::boolean, true);
  v_e2 := COALESCE((v_in_plans->'2_months'->>'enabled')::boolean, (v_prev_plans->'2_months'->>'enabled')::boolean, true);
  v_e3 := COALESCE((v_in_plans->'1_year'->>'enabled')::boolean, (v_prev_plans->'1_year'->>'enabled')::boolean, true);

  v_purchases_enabled := COALESCE(
    (p_payload->>'vipPurchasesEnabled')::boolean,
    (v_in_plans->'_meta'->>'vipPurchasesEnabled')::boolean,
    (v_prev_global->>'vipPurchasesEnabled')::boolean,
    true
  );
  v_renewals_enabled := COALESCE(
    (p_payload->>'vipRenewalsEnabled')::boolean,
    (v_in_plans->'_meta'->>'vipRenewalsEnabled')::boolean,
    (v_prev_global->>'vipRenewalsEnabled')::boolean,
    true
  );

  IF v_house_fee < 0 OR v_house_fee > 30 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Platform House Charge must be between 0% and 30%.');
  END IF;
  IF v_min_wd < 1 OR v_max_wd < v_min_wd THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid withdrawal limits.');
  END IF;
  IF v_retention < 0.1 OR v_retention > 168 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Results retention hours must be between 0.1 and 168.');
  END IF;

  v_vip_price := v_p1;

  v_clean_plans := jsonb_build_object(
    '1_month', jsonb_build_object(
      'id', '1_month', 'label', '1 Month', 'months', 1, 'duration_months', 1, 'duration_years', 0,
      'base_monthly_price', v_base, 'original_price', v_orig1, 'discount_percent', 0, 'discount_amount', 0,
      'price', v_p1, 'enabled', v_e1
    ),
    '2_months', jsonb_build_object(
      'id', '2_months', 'label', '2 Months', 'months', 2, 'duration_months', 2, 'duration_years', 0,
      'base_monthly_price', v_base, 'original_price', v_orig2, 'discount_percent', ROUND(v_d2, 2), 'discount_amount', v_disc2_amt,
      'price', v_p2, 'enabled', v_e2
    ),
    '1_year', jsonb_build_object(
      'id', '1_year', 'label', '1 Year', 'months', 12, 'duration_months', 0, 'duration_years', 1,
      'base_monthly_price', v_base, 'original_price', v_orig3, 'discount_percent', ROUND(v_d3, 4), 'discount_amount', v_disc3_amt,
      'price', v_p3, 'enabled', v_e3
    ),
    '_meta', jsonb_build_object(
      'vipPurchasesEnabled', v_purchases_enabled,
      'vipRenewalsEnabled', v_renewals_enabled
    )
  );

  v_next_global := v_prev_global || (p_payload - 'treasuryTrc20' - 'defaultWinnerSharePercent' - 'vipPlans');
  v_next_global := v_next_global || jsonb_build_object(
    'supportedNetwork', 'TRC-20',
    'supportedCurrency', 'USDT',
    'minWithdrawal', v_min_wd,
    'maxWithdrawal', v_max_wd,
    'houseFeePercent', v_house_fee,
    'vipMembershipPrice', v_vip_price,
    'vipPurchasesEnabled', v_purchases_enabled,
    'vipRenewalsEnabled', v_renewals_enabled,
    'vipPlans', v_clean_plans,
    'usernameChangeFee', v_username_fee,
    'resultsRetentionHours', v_retention,
    'supportEmail', v_support_email,
    'apkDownloadUrl', v_apk_url
  );

  IF v_next_global ? 'spinWheelSettings' THEN
    v_next_global := jsonb_set(v_next_global, '{spinWheelSettings}', (v_next_global->'spinWheelSettings') - 'require_kyc', true);
  END IF;

  INSERT INTO public.platform_settings (key, value, updated_at)
  VALUES ('global', v_next_global, now())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

  INSERT INTO public.platform_settings (key, value, updated_at)
  VALUES ('vip_plans', v_clean_plans, now())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

  IF v_next_global ? 'resultsRetention' OR (p_payload ? 'resultsRetentionHours') THEN
    INSERT INTO public.platform_settings (key, value, updated_at)
    VALUES (
      'results_retention',
      jsonb_build_object(
        'duration_hours', v_retention,
        'retention_duration_hours', v_retention,
        'label', v_retention || ' hour(s)'
      ),
      now()
    )
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();
  END IF;

  IF v_next_global ? 'spinWheelSettings' THEN
    INSERT INTO public.platform_settings (key, value, updated_at)
    VALUES ('spin_wheel_settings', (v_next_global->'spinWheelSettings') - 'require_kyc', now())
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();
  END IF;

  SELECT email INTO v_admin_email FROM public.profiles WHERE id = v_admin_uid;
  INSERT INTO public.admin_audit_logs (
    admin_id, admin_email, action_type, target_type, target_id, changes
  ) VALUES (
    v_admin_uid,
    COALESCE(v_admin_email, 'super_admin'),
    'UPDATE_PLATFORM_SETTINGS',
    'platform_settings',
    'global',
    jsonb_build_object(
      'houseFeePercent', v_house_fee,
      'vipMembershipPrice', v_vip_price,
      'vipPurchasesEnabled', v_purchases_enabled,
      'vipRenewalsEnabled', v_renewals_enabled,
      'vipPlans', v_clean_plans,
      'minWithdrawal', v_min_wd,
      'maxWithdrawal', v_max_wd,
      'usernameChangeFee', v_username_fee,
      'resultsRetentionHours', v_retention
    )
  );

  RETURN jsonb_build_object('success', true, 'settings', v_next_global);
END;
$$;

-- 4. Update purchase_vip_membership_secure to compute authoritative base * months - discount%
CREATE OR REPLACE FUNCTION public.purchase_vip_membership_secure(
  p_plan_id text DEFAULT '1_month',
  p_idempotency_key text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_plan_id text := lower(trim(COALESCE(NULLIF(p_plan_id, ''), '1_month')));
  v_profile record;
  v_wallet record;
  v_plans_cfg jsonb;
  v_global_cfg jsonb;
  v_plan_obj jsonb;
  v_plan_label text;
  v_plan_enabled boolean;
  v_purchases_enabled boolean;
  v_renewals_enabled boolean;
  v_months integer;
  v_base_monthly numeric;
  v_discount_pct numeric;
  v_original_price numeric;
  v_discount_amount numeric;
  v_vip_price numeric;
  v_prev_balance numeric;
  v_new_balance numeric;
  v_ref_id text;
  v_tx_id text;
  v_log_id text;
  v_now timestamptz := clock_timestamp();
  v_is_early_renewal boolean := false;
  v_start_at timestamptz;
  v_expires_at timestamptz;
  v_action_type text := 'purchased';
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required to purchase VIP Membership.');
  END IF;

  IF v_plan_id NOT IN ('1_month', '2_months', '1_year') THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid VIP membership plan selected.');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('vip_upgrade_' || v_uid::text));
  PERFORM set_config('earnflow.internal_profile_update', 'true', true);

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Player profile not found.');
  END IF;

  -- Legacy / Permanent Active VIP without expiry date cannot be double-charged
  IF COALESCE(v_profile.player_type, 'normal') = 'vip'
     AND COALESCE(v_profile.vip_status, 'inactive') = 'active'
     AND v_profile.vip_expires_at IS NULL THEN
    RETURN jsonb_build_object(
      'success', true,
      'already_vip', true,
      'player_type', 'vip',
      'vip_status', 'active',
      'vip_activated_at', v_profile.vip_activated_at,
      'vip_expires_at', NULL,
      'vip_plan_id', COALESCE(v_profile.vip_plan_id, 'legacy'),
      'vip_paid_amount', v_profile.vip_paid_amount,
      'vip_payment_reference', v_profile.vip_payment_reference,
      'message', 'Your VIP Membership is already active.'
    );
  END IF;

  v_ref_id := COALESCE(
    NULLIF(trim(COALESCE(p_idempotency_key, '')), ''),
    'vip-sub-' || v_plan_id || '-' || to_char(v_now, 'YYYYMMDDHH24MISS') || '-' || v_uid::text
  );

  -- Strict Idempotency: Never charge twice for the same request key
  IF EXISTS (SELECT 1 FROM public.wallet_ledger WHERE reference_id = v_ref_id)
     OR EXISTS (SELECT 1 FROM public.vip_membership_logs WHERE payment_reference = v_ref_id) THEN
    RETURN jsonb_build_object(
      'success', true,
      'already_processed', true,
      'player_type', v_profile.player_type,
      'vip_status', v_profile.vip_status,
      'vip_plan_id', v_profile.vip_plan_id,
      'vip_activated_at', v_profile.vip_activated_at,
      'vip_expires_at', v_profile.vip_expires_at,
      'vip_paid_amount', v_profile.vip_paid_amount,
      'vip_payment_reference', v_ref_id,
      'message', 'Membership payment already processed.'
    );
  END IF;

  -- Authoritative Server-Side Configuration
  SELECT value INTO v_plans_cfg FROM public.platform_settings WHERE key = 'vip_plans';
  SELECT value INTO v_global_cfg FROM public.platform_settings WHERE key = 'global';
  IF v_plans_cfg IS NULL THEN
    v_plans_cfg := v_global_cfg->'vipPlans';
  END IF;

  v_purchases_enabled := COALESCE(
    (v_plans_cfg->'_meta'->>'vipPurchasesEnabled')::boolean,
    (v_global_cfg->>'vipPurchasesEnabled')::boolean,
    true
  );
  v_renewals_enabled := COALESCE(
    (v_plans_cfg->'_meta'->>'vipRenewalsEnabled')::boolean,
    (v_global_cfg->>'vipRenewalsEnabled')::boolean,
    true
  );

  -- Determine purchase vs early renewal BEFORE checking toggles
  IF COALESCE(v_profile.player_type, 'normal') = 'vip'
     AND COALESCE(v_profile.vip_status, 'inactive') = 'active'
     AND v_profile.vip_expires_at IS NOT NULL
     AND v_profile.vip_expires_at > v_now THEN
    v_is_early_renewal := true;
    v_action_type := 'renewed';
    v_start_at := v_profile.vip_expires_at;
    IF NOT v_renewals_enabled THEN
      RETURN jsonb_build_object('success', false, 'error', 'VIP Membership renewals are currently disabled by administrator.');
    END IF;
  ELSE
    v_is_early_renewal := false;
    v_action_type := 'purchased';
    v_start_at := v_now;
    IF NOT v_purchases_enabled THEN
      RETURN jsonb_build_object('success', false, 'error', 'New VIP Membership purchases are currently disabled by administrator.');
    END IF;
  END IF;

  v_plan_obj := COALESCE(v_plans_cfg->v_plan_id, '{}'::jsonb);
  v_plan_enabled := COALESCE((v_plan_obj->>'enabled')::boolean, true);
  IF NOT v_plan_enabled THEN
    RETURN jsonb_build_object('success', false, 'error', 'This VIP membership plan is currently disabled by administrator.');
  END IF;

  v_months := CASE v_plan_id
    WHEN '1_month' THEN 1
    WHEN '2_months' THEN 2
    WHEN '1_year' THEN 12
    ELSE 1
  END;

  v_base_monthly := ROUND(COALESCE(
    NULLIF(trim(COALESCE(v_plans_cfg->'1_month'->>'price', '')), '')::numeric,
    NULLIF(trim(COALESCE(v_global_cfg->>'vipMembershipPrice', '')), '')::numeric,
    25.00
  ), 2);

  IF v_base_monthly IS NULL OR v_base_monthly <= 0 OR v_base_monthly > 100000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'VIP membership base pricing is invalid or unavailable.');
  END IF;

  v_original_price := ROUND(v_base_monthly * v_months, 2);

  IF v_plan_id = '1_month' THEN
    v_discount_pct := 0;
  ELSIF v_plan_obj ? 'discount_percent' THEN
    v_discount_pct := LEAST(100, GREATEST(0, COALESCE(NULLIF(trim(COALESCE(v_plan_obj->>'discount_percent', '')), '')::numeric, 0)));
  ELSIF v_plan_obj ? 'price' AND v_original_price > 0 THEN
    v_discount_pct := LEAST(100, GREATEST(0, ROUND((1.0 - (NULLIF(trim(COALESCE(v_plan_obj->>'price', '')), '')::numeric / v_original_price)) * 100.0, 4)));
  ELSE
    v_discount_pct := CASE v_plan_id WHEN '2_months' THEN 10 ELSE 20 END;
  END IF;

  v_discount_amount := ROUND(v_original_price * v_discount_pct / 100.0, 2);
  v_vip_price := GREATEST(0, ROUND(v_original_price - v_discount_amount, 2));

  IF v_vip_price < 0 OR v_vip_price > 1000000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Calculated VIP price is invalid.');
  END IF;

  v_plan_label := COALESCE(
    NULLIF(trim(COALESCE(v_plan_obj->>'label', '')), ''),
    CASE v_plan_id
      WHEN '1_month' THEN '1 Month'
      WHEN '2_months' THEN '2 Months'
      WHEN '1_year' THEN '1 Year'
      ELSE '1 Month'
    END
  );

  SELECT * INTO v_wallet
  FROM public.lottery_wallets
  WHERE user_id = v_uid
  ORDER BY updated_at DESC NULLS LAST
  LIMIT 1
  FOR UPDATE;

  v_prev_balance := ROUND(COALESCE(v_wallet.balance, 0), 2);
  IF NOT FOUND OR v_prev_balance < v_vip_price THEN
    RETURN jsonb_build_object(
      'success', false,
      'insufficient_balance', true,
      'plan_id', v_plan_id,
      'plan_label', v_plan_label,
      'original_price', v_original_price,
      'discount_percent', ROUND(v_discount_pct, 2),
      'discount_amount', v_discount_amount,
      'required_amount', v_vip_price,
      'available_balance', v_prev_balance,
      'error', 'Insufficient wallet balance (' || to_char(v_prev_balance, 'FM999999990.00') || ' USDT). ' || v_plan_label || ' VIP requires ' || to_char(v_vip_price, 'FM999999990.00') || ' USDT.'
    );
  END IF;

  v_expires_at := public._compute_vip_expiry(v_start_at, v_plan_id);
  v_new_balance := ROUND(v_prev_balance - v_vip_price, 2);

  IF v_vip_price > 0 THEN
    UPDATE public.lottery_wallets
    SET balance = v_new_balance,
        updated_at = v_now
    WHERE address = v_wallet.address;
  END IF;

  v_tx_id := 'tx_' || to_char(v_now, 'YYYYMMDDHH24MISS') || '_' || substr(md5(v_ref_id || random()::text), 1, 8);
  v_log_id := 'viplog_' || to_char(v_now, 'YYYYMMDDHH24MISS') || '_' || substr(md5(v_uid::text || v_ref_id || random()::text), 1, 8);

  INSERT INTO public.wallet_ledger (
    id, user_id, wallet_address, transaction_type, amount, balance_before, balance_after,
    currency, reference_id, description, metadata, created_at
  ) VALUES (
    v_tx_id,
    v_uid,
    v_wallet.address,
    'vip_membership',
    -v_vip_price,
    v_prev_balance,
    v_new_balance,
    'USDT',
    v_ref_id,
    'VIP Membership Purchase (' || v_plan_label || ') — ' || to_char(v_vip_price, 'FM999999990.00') || ' USDT',
    jsonb_build_object(
      'membership_tier', 'vip',
      'plan_id', v_plan_id,
      'plan_label', v_plan_label,
      'original_price', v_original_price,
      'discount_percent', ROUND(v_discount_pct, 2),
      'discount_amount', v_discount_amount,
      'paid_amount', v_vip_price,
      'payment_reference', v_ref_id,
      'currency', 'USDT',
      'starts_at', v_start_at,
      'expires_at', v_expires_at,
      'is_renewal', v_is_early_renewal
    ),
    v_now
  );

  INSERT INTO public.vip_membership_logs (
    id, user_id, action_type, previous_player_type, new_player_type,
    plan_id, plan_label, starts_at, expires_at, status,
    original_price, discount_percent, discount_amount,
    paid_amount, payment_reference, ledger_tx_id, reason, created_at
  ) VALUES (
    v_log_id,
    v_uid,
    v_action_type,
    COALESCE(v_profile.player_type, 'normal'),
    'vip',
    v_plan_id,
    v_plan_label,
    v_start_at,
    v_expires_at,
    'active',
    v_original_price,
    ROUND(v_discount_pct, 2),
    v_discount_amount,
    v_vip_price,
    v_ref_id,
    v_tx_id,
    CASE WHEN v_is_early_renewal THEN 'User renewed VIP (' || v_plan_label || ')' ELSE 'User purchased VIP (' || v_plan_label || ')' END,
    v_now
  );

  UPDATE public.profiles
  SET player_type = 'vip',
      vip_status = 'active',
      vip_plan_id = v_plan_id,
      vip_activated_at = CASE WHEN v_is_early_renewal AND v_profile.vip_activated_at IS NOT NULL THEN v_profile.vip_activated_at ELSE v_now END,
      vip_expires_at = v_expires_at,
      vip_paid_amount = v_vip_price,
      vip_payment_reference = v_ref_id,
      vip_source = 'purchased',
      vip_granted_by = NULL,
      updated_at = v_now
  WHERE id = v_uid;

  RETURN jsonb_build_object(
    'success', true,
    'already_vip', false,
    'is_renewal', v_is_early_renewal,
    'player_type', 'vip',
    'vip_status', 'active',
    'vip_plan_id', v_plan_id,
    'plan_label', v_plan_label,
    'vip_activated_at', CASE WHEN v_is_early_renewal AND v_profile.vip_activated_at IS NOT NULL THEN v_profile.vip_activated_at ELSE v_now END,
    'starts_at', v_start_at,
    'vip_expires_at', v_expires_at,
    'original_price', v_original_price,
    'discount_percent', ROUND(v_discount_pct, 2),
    'discount_amount', v_discount_amount,
    'vip_paid_amount', v_vip_price,
    'vip_payment_reference', v_ref_id,
    'vip_source', 'purchased',
    'new_balance', v_new_balance,
    'transaction_id', v_tx_id
  );
END;
$$;

-- 5. Safe User Expiry Synchronization (Marks expired VIP profiles/logs without erasing history)
CREATE OR REPLACE FUNCTION public.sync_my_vip_expiry_secure()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_now timestamptz := clock_timestamp();
  v_profile record;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required.');
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Profile not found.');
  END IF;

  IF v_profile.vip_expires_at IS NOT NULL
     AND v_profile.vip_expires_at <= v_now
     AND (COALESCE(v_profile.player_type, 'normal') = 'vip' OR COALESCE(v_profile.vip_status, 'inactive') = 'active') THEN
    PERFORM set_config('earnflow.internal_profile_update', 'true', true);

    UPDATE public.profiles
    SET player_type = 'normal',
        vip_status = 'expired',
        updated_at = v_now
    WHERE id = v_uid;

    UPDATE public.vip_membership_logs
    SET status = 'expired'
    WHERE user_id = v_uid
      AND status = 'active'
      AND expires_at IS NOT NULL
      AND expires_at <= v_now;

    RETURN jsonb_build_object(
      'success', true,
      'expired', true,
      'player_type', 'normal',
      'vip_status', 'expired'
    );
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'expired', false,
    'player_type', COALESCE(v_profile.player_type, 'normal'),
    'vip_status', COALESCE(v_profile.vip_status, 'inactive')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.sync_my_vip_expiry_secure() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_my_vip_expiry_secure() TO authenticated, service_role;
