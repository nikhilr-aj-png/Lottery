-- ============================================================================
-- Migration: 20261206_vip_4_plans_calendar_and_ledger.sql
-- Purpose:
--   1. Standardize VIP Membership durations to exactly 4 calendar plans:
--      1_month (1 Month), 3_months (3 Months), 6_months (6 Months), 1_year (1 Year).
--   2. Update public._compute_vip_expiry to calculate exact calendar intervals
--      for all 4 plans in UTC.
--   3. Upgrade platform_settings ('vip_plans' & 'global') safely to 4 plans.
--   4. Update admin_update_platform_settings_secure to validate and calculate
--      4 plans using: Original = Base * Months; Discount = Original * % / 100; Final = Original - Discount.
--   5. Update purchase_vip_membership_secure to accept 4 plans, omit wallet balance
--      disclosure from insufficient balance errors, and record exact ledger
--      description ('VIP Membership Purchase - <Plan Label>').
-- ============================================================================

-- 1. Calendar-exact UTC VIP expiration helper for 4 durations
CREATE OR REPLACE FUNCTION public._compute_vip_expiry(p_start_at timestamptz, p_plan_id text)
RETURNS timestamptz
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE lower(trim(COALESCE(p_plan_id, '1_month')))
    WHEN '1_month'  THEN ((p_start_at AT TIME ZONE 'UTC') + interval '1 month')  AT TIME ZONE 'UTC'
    WHEN '3_months' THEN ((p_start_at AT TIME ZONE 'UTC') + interval '3 months') AT TIME ZONE 'UTC'
    WHEN '6_months' THEN ((p_start_at AT TIME ZONE 'UTC') + interval '6 months') AT TIME ZONE 'UTC'
    WHEN '1_year'   THEN ((p_start_at AT TIME ZONE 'UTC') + interval '1 year')   AT TIME ZONE 'UTC'
    ELSE ((p_start_at AT TIME ZONE 'UTC') + interval '1 month') AT TIME ZONE 'UTC'
  END;
$$;

-- 2. Upgrade live platform_settings ('vip_plans' & 'global') to 4 durations
DO $$
DECLARE
  v_global jsonb;
  v_plans jsonb;
  v_base numeric;
  v_d3m numeric;
  v_d6m numeric;
  v_d1y numeric;
  v_orig3m numeric;
  v_orig6m numeric;
  v_orig1y numeric;
  v_disc3m_amt numeric;
  v_disc6m_amt numeric;
  v_disc1y_amt numeric;
  v_final3m numeric;
  v_final6m numeric;
  v_final1y numeric;
  v_purchases_enabled boolean;
  v_renewals_enabled boolean;
  v_next_plans jsonb;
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
  IF v_base IS NULL OR v_base <= 0 THEN v_base := 25.00; END IF;

  v_d3m := LEAST(100, GREATEST(0, COALESCE(NULLIF(trim(COALESCE(v_plans->'3_months'->>'discount_percent', '')), '')::numeric, 10)));
  v_d6m := LEAST(100, GREATEST(0, COALESCE(NULLIF(trim(COALESCE(v_plans->'6_months'->>'discount_percent', '')), '')::numeric, 20)));
  v_d1y := LEAST(100, GREATEST(0, COALESCE(NULLIF(trim(COALESCE(v_plans->'1_year'->>'discount_percent', '')), '')::numeric, 30)));

  v_orig3m := ROUND(v_base * 3.0, 2);
  v_orig6m := ROUND(v_base * 6.0, 2);
  v_orig1y := ROUND(v_base * 12.0, 2);

  v_disc3m_amt := ROUND(v_orig3m * v_d3m / 100.0, 2);
  v_disc6m_amt := ROUND(v_orig6m * v_d6m / 100.0, 2);
  v_disc1y_amt := ROUND(v_orig1y * v_d1y / 100.0, 2);

  v_final3m := GREATEST(0, ROUND(v_orig3m - v_disc3m_amt, 2));
  v_final6m := GREATEST(0, ROUND(v_orig6m - v_disc6m_amt, 2));
  v_final1y := GREATEST(0, ROUND(v_orig1y - v_disc1y_amt, 2));

  v_purchases_enabled := COALESCE((v_plans->'_meta'->>'vipPurchasesEnabled')::boolean, (v_global->>'vipPurchasesEnabled')::boolean, true);
  v_renewals_enabled := COALESCE((v_plans->'_meta'->>'vipRenewalsEnabled')::boolean, (v_global->>'vipRenewalsEnabled')::boolean, true);

  v_next_plans := jsonb_build_object(
    '1_month', jsonb_build_object(
      'id', '1_month', 'label', '1 Month', 'months', 1, 'duration_months', 1, 'duration_years', 0,
      'base_monthly_price', v_base, 'original_price', v_base, 'discount_percent', 0, 'discount_amount', 0,
      'price', v_base, 'enabled', COALESCE((v_plans->'1_month'->>'enabled')::boolean, true)
    ),
    '3_months', jsonb_build_object(
      'id', '3_months', 'label', '3 Months', 'months', 3, 'duration_months', 3, 'duration_years', 0,
      'base_monthly_price', v_base, 'original_price', v_orig3m, 'discount_percent', ROUND(v_d3m, 4), 'discount_amount', v_disc3m_amt,
      'price', v_final3m, 'enabled', COALESCE((v_plans->'3_months'->>'enabled')::boolean, true)
    ),
    '6_months', jsonb_build_object(
      'id', '6_months', 'label', '6 Months', 'months', 6, 'duration_months', 6, 'duration_years', 0,
      'base_monthly_price', v_base, 'original_price', v_orig6m, 'discount_percent', ROUND(v_d6m, 4), 'discount_amount', v_disc6m_amt,
      'price', v_final6m, 'enabled', COALESCE((v_plans->'6_months'->>'enabled')::boolean, true)
    ),
    '1_year', jsonb_build_object(
      'id', '1_year', 'label', '1 Year', 'months', 12, 'duration_months', 0, 'duration_years', 1,
      'base_monthly_price', v_base, 'original_price', v_orig1y, 'discount_percent', ROUND(v_d1y, 4), 'discount_amount', v_disc1y_amt,
      'price', v_final1y, 'enabled', COALESCE((v_plans->'1_year'->>'enabled')::boolean, true)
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

-- 3. Update admin_update_platform_settings_secure for 4 VIP plans + discounts + validation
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
  v_in_plans jsonb;
  v_base numeric;
  v_d3m numeric;
  v_d6m numeric;
  v_d1y numeric;
  v_orig1 numeric;
  v_orig3m numeric;
  v_orig6m numeric;
  v_orig1y numeric;
  v_disc3m_amt numeric;
  v_disc6m_amt numeric;
  v_disc1y_amt numeric;
  v_p1 numeric;
  v_p3m numeric;
  v_p6m numeric;
  v_p1y numeric;
  v_e1 boolean;
  v_e3m boolean;
  v_e6m boolean;
  v_e1y boolean;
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

  -- Resolve authoritative 1-Month Base Price (must be strictly > 0)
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

  -- Resolve 3-Month, 6-Month, and 1-Year Discount Percentages (0% - 100%)
  IF (v_in_plans->'3_months') ? 'discount_percent' THEN
    v_d3m := NULLIF(trim(COALESCE(v_in_plans->'3_months'->>'discount_percent', '')), '')::numeric;
  ELSE
    v_d3m := COALESCE((v_prev_plans->'3_months'->>'discount_percent')::numeric, 10);
  END IF;

  IF (v_in_plans->'6_months') ? 'discount_percent' THEN
    v_d6m := NULLIF(trim(COALESCE(v_in_plans->'6_months'->>'discount_percent', '')), '')::numeric;
  ELSE
    v_d6m := COALESCE((v_prev_plans->'6_months'->>'discount_percent')::numeric, 20);
  END IF;

  IF (v_in_plans->'1_year') ? 'discount_percent' THEN
    v_d1y := NULLIF(trim(COALESCE(v_in_plans->'1_year'->>'discount_percent', '')), '')::numeric;
  ELSE
    v_d1y := COALESCE((v_prev_plans->'1_year'->>'discount_percent')::numeric, 30);
  END IF;

  IF v_d3m IS NULL OR v_d3m < 0 OR v_d3m > 100
     OR v_d6m IS NULL OR v_d6m < 0 OR v_d6m > 100
     OR v_d1y IS NULL OR v_d1y < 0 OR v_d1y > 100 THEN
    RETURN jsonb_build_object('success', false, 'error', 'VIP discount percentages must be between 0% and 100%.');
  END IF;

  v_orig1  := v_base;
  v_orig3m := ROUND(v_base * 3.0, 2);
  v_orig6m := ROUND(v_base * 6.0, 2);
  v_orig1y := ROUND(v_base * 12.0, 2);

  v_disc3m_amt := ROUND(v_orig3m * v_d3m / 100.0, 2);
  v_disc6m_amt := ROUND(v_orig6m * v_d6m / 100.0, 2);
  v_disc1y_amt := ROUND(v_orig1y * v_d1y / 100.0, 2);

  v_p1  := v_orig1;
  v_p3m := ROUND(v_orig3m - v_disc3m_amt, 2);
  v_p6m := ROUND(v_orig6m - v_disc6m_amt, 2);
  v_p1y := ROUND(v_orig1y - v_disc1y_amt, 2);

  IF v_p1 <= 0 OR v_p3m < 0 OR v_p6m < 0 OR v_p1y < 0 OR v_p3m > 1000000 OR v_p6m > 1000000 OR v_p1y > 1000000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Calculated VIP plan final prices cannot be negative or invalid.');
  END IF;

  v_e1  := COALESCE((v_in_plans->'1_month'->>'enabled')::boolean,  (v_prev_plans->'1_month'->>'enabled')::boolean,  true);
  v_e3m := COALESCE((v_in_plans->'3_months'->>'enabled')::boolean, (v_prev_plans->'3_months'->>'enabled')::boolean, true);
  v_e6m := COALESCE((v_in_plans->'6_months'->>'enabled')::boolean, (v_prev_plans->'6_months'->>'enabled')::boolean, true);
  v_e1y := COALESCE((v_in_plans->'1_year'->>'enabled')::boolean,   (v_prev_plans->'1_year'->>'enabled')::boolean,   true);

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
    '3_months', jsonb_build_object(
      'id', '3_months', 'label', '3 Months', 'months', 3, 'duration_months', 3, 'duration_years', 0,
      'base_monthly_price', v_base, 'original_price', v_orig3m, 'discount_percent', ROUND(v_d3m, 4), 'discount_amount', v_disc3m_amt,
      'price', v_p3m, 'enabled', v_e3m
    ),
    '6_months', jsonb_build_object(
      'id', '6_months', 'label', '6 Months', 'months', 6, 'duration_months', 6, 'duration_years', 0,
      'base_monthly_price', v_base, 'original_price', v_orig6m, 'discount_percent', ROUND(v_d6m, 4), 'discount_amount', v_disc6m_amt,
      'price', v_p6m, 'enabled', v_e6m
    ),
    '1_year', jsonb_build_object(
      'id', '1_year', 'label', '1 Year', 'months', 12, 'duration_months', 0, 'duration_years', 1,
      'base_monthly_price', v_base, 'original_price', v_orig1y, 'discount_percent', ROUND(v_d1y, 4), 'discount_amount', v_disc1y_amt,
      'price', v_p1y, 'enabled', v_e1y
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

-- 4. Update purchase_vip_membership_secure: 4 calendar plans, no balance leak on insufficient, exact ledger description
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

  IF v_plan_id NOT IN ('1_month', '3_months', '6_months', '1_year') THEN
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

  -- Active timed VIP extends from existing vip_expires_at; expired/normal starts from v_now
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
    WHEN '1_month'  THEN 1
    WHEN '3_months' THEN 3
    WHEN '6_months' THEN 6
    WHEN '1_year'   THEN 12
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
  ELSE
    v_discount_pct := CASE v_plan_id WHEN '3_months' THEN 10 WHEN '6_months' THEN 20 ELSE 30 END;
  END IF;

  v_discount_amount := ROUND(v_original_price * v_discount_pct / 100.0, 2);
  v_vip_price := GREATEST(0, ROUND(v_original_price - v_discount_amount, 2));

  IF v_vip_price < 0 OR v_vip_price > 1000000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Calculated VIP price is invalid.');
  END IF;

  v_plan_label := COALESCE(
    NULLIF(trim(COALESCE(v_plan_obj->>'label', '')), ''),
    CASE v_plan_id
      WHEN '1_month'  THEN '1 Month'
      WHEN '3_months' THEN '3 Months'
      WHEN '6_months' THEN '6 Months'
      WHEN '1_year'   THEN '1 Year'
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
      'discount_percent', ROUND(v_discount_pct, 4),
      'discount_amount', v_discount_amount,
      'required_amount', v_vip_price,
      'error', 'Insufficient wallet balance to purchase ' || v_plan_label || ' VIP Membership (' || to_char(v_vip_price, 'FM999999990.00') || ' USDT required). Please add funds in your Wallet.'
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
    'VIP Membership Purchase - ' || v_plan_label,
    jsonb_build_object(
      'membership_tier', 'vip',
      'plan_id', v_plan_id,
      'plan_label', v_plan_label,
      'original_price', v_original_price,
      'discount_percent', ROUND(v_discount_pct, 4),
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
    ROUND(v_discount_pct, 4),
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
    'discount_percent', ROUND(v_discount_pct, 4),
    'discount_amount', v_discount_amount,
    'vip_paid_amount', v_vip_price,
    'vip_payment_reference', v_ref_id,
    'vip_source', 'purchased',
    'new_balance', v_new_balance,
    'transaction_id', v_tx_id
  );
END;
$$;
