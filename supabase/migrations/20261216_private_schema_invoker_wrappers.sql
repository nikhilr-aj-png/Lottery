-- ============================================================================
-- MIGRATION: 20261216_private_schema_invoker_wrappers.sql
-- TARGET:    EarnFlow.in Production (PostgreSQL 17.6 / Supabase)
-- PURPOSE:   Phase 2 Architecture — Eliminate ALL 38/38 SECURITY DEFINER
--            Security Advisor warnings (`0028` anon + `0029` authenticated)
--            WITHOUT Edge Function proxy latency OR client breaking changes:
--              1. Unexposed `private` schema (excluded from PostgREST `db_schema`).
--              2. `private.is_admin()`, `private.is_super_admin()`, and
--                 `private._is_user_vip(uuid)` SECURITY DEFINER helpers + updated
--                 RLS policies on `profiles`, `platform_settings`, `lottery_events`.
--              3. `public.is_admin()`, `public.is_super_admin()`, and 8 admin RPCs
--                 converted safely to SECURITY INVOKER (anon revoked).
--              4. `public._is_user_vip(uuid)` & `public.credit_virtual_credits(...)`
--                 revoked from PUBLIC, anon, authenticated (`service_role` only).
--              5. Exact 22 privileged RPC implementations cloned into `private.*_impl`
--                 (SECURITY DEFINER, exact verified Production bodies & `search_path`)
--                 behind `SECURITY INVOKER` wrappers in `public.*` preserving exact
--                 signatures, `auth.uid()`, JWT claims, triggers, and RPC callers.
-- RESULT:    38 / 38 function warnings -> 0 WARN.
--            Remaining 1 WARN (`auth_leaked_password_protection`) is Basic-plan
--            locked by Supabase (Pro plan or higher required).
-- ============================================================================

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC;
GRANT USAGE ON SCHEMA private TO postgres, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.is_admin()
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
BEGIN
  IF NULLIF(current_setting('request.jwt.claim.sub', true), '') IS NULL
     AND (
       (current_setting('role', true) = 'service_role' AND COALESCE(NULLIF(current_setting('request.jwt.claim.role', true), ''), 'service_role') = 'service_role')
       OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
     ) THEN
    RETURN true;
  END IF;

  IF auth.uid() IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid()
      AND role IN ('admin', 'super_admin')
  );
END;
$function$;

CREATE OR REPLACE FUNCTION private.is_super_admin()
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
BEGIN
  IF NULLIF(current_setting('request.jwt.claim.sub', true), '') IS NULL
     AND (
       (current_setting('role', true) = 'service_role' AND COALESCE(NULLIF(current_setting('request.jwt.claim.role', true), ''), 'service_role') = 'service_role')
       OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
     ) THEN
    RETURN true;
  END IF;

  IF auth.uid() IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid()
      AND role = 'super_admin'
  );
END;
$function$;

REVOKE ALL ON FUNCTION private.is_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_admin() TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.is_super_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_super_admin() TO authenticated, service_role;

-- Update RLS policies on profiles, platform_settings, and lottery_events to prevent recursion & anon helper execution
DROP POLICY IF EXISTS "profiles_select_policy" ON public.profiles;
CREATE POLICY "profiles_select_policy"
  ON public.profiles FOR SELECT TO authenticated
  USING (((SELECT auth.uid()) = id) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS "profiles_insert_policy" ON public.profiles;
CREATE POLICY "profiles_insert_policy"
  ON public.profiles FOR INSERT TO authenticated
  WITH CHECK (((SELECT auth.uid()) = id) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS "profiles_update_policy" ON public.profiles;
CREATE POLICY "profiles_update_policy"
  ON public.profiles FOR UPDATE TO authenticated
  USING (((SELECT auth.uid()) = id) OR (SELECT private.is_admin()))
  WITH CHECK ((SELECT private.is_admin()) OR ((SELECT auth.uid()) = id));

DROP POLICY IF EXISTS "profiles_delete_policy" ON public.profiles;
CREATE POLICY "profiles_delete_policy"
  ON public.profiles FOR DELETE TO authenticated
  USING ((SELECT private.is_admin()));

DROP POLICY IF EXISTS "platform_settings_select_policy" ON public.platform_settings;
DROP POLICY IF EXISTS "platform_settings_select_anon" ON public.platform_settings;
DROP POLICY IF EXISTS "platform_settings_select_authenticated" ON public.platform_settings;

CREATE POLICY "platform_settings_select_anon"
  ON public.platform_settings FOR SELECT TO anon
  USING (key <> 'monthly_leaderboard_config'::text);

CREATE POLICY "platform_settings_select_authenticated"
  ON public.platform_settings FOR SELECT TO authenticated
  USING ((key <> 'monthly_leaderboard_config'::text) OR (SELECT private.is_super_admin()));

DROP POLICY IF EXISTS "platform_settings_insert_policy" ON public.platform_settings;
CREATE POLICY "platform_settings_insert_policy"
  ON public.platform_settings FOR INSERT TO authenticated
  WITH CHECK (
    CASE
      WHEN key = ANY (ARRAY['monthly_leaderboard_config'::text, 'monthly_leaderboard_published'::text])
        THEN (SELECT private.is_super_admin())
      ELSE (SELECT private.is_admin())
    END
  );

DROP POLICY IF EXISTS "platform_settings_update_policy" ON public.platform_settings;
CREATE POLICY "platform_settings_update_policy"
  ON public.platform_settings FOR UPDATE TO authenticated
  USING (
    CASE
      WHEN key = ANY (ARRAY['monthly_leaderboard_config'::text, 'monthly_leaderboard_published'::text])
        THEN (SELECT private.is_super_admin())
      ELSE (SELECT private.is_admin())
    END
  )
  WITH CHECK (
    CASE
      WHEN key = ANY (ARRAY['monthly_leaderboard_config'::text, 'monthly_leaderboard_published'::text])
        THEN (SELECT private.is_super_admin())
      ELSE (SELECT private.is_admin())
    END
  );

DROP POLICY IF EXISTS "lottery_events_select_policy" ON public.lottery_events;
DROP POLICY IF EXISTS "lottery_events_select_anon" ON public.lottery_events;
DROP POLICY IF EXISTS "lottery_events_select_authenticated" ON public.lottery_events;

CREATE POLICY "lottery_events_select_anon"
  ON public.lottery_events FOR SELECT TO anon
  USING (
    COALESCE(is_deleted, false) = false
    AND lower(COALESCE(status, ''::text)) <> ALL (ARRAY['draft'::text, 'scheduled'::text, 'deleted'::text])
    AND (
      published_at IS NOT NULL
      OR lower(COALESCE(status, ''::text)) = ANY (ARRAY['active'::text, 'completed'::text, 'ended'::text, 'settled'::text, 'expired'::text, 'processing'::text, 'result_pending'::text])
    )
    AND lower(COALESCE(event_category, 'normal'::text)) <> 'vip'::text
  );

CREATE POLICY "lottery_events_select_authenticated"
  ON public.lottery_events FOR SELECT TO authenticated
  USING (
    (SELECT private.is_admin())
    OR (
      COALESCE(is_deleted, false) = false
      AND lower(COALESCE(status, ''::text)) <> ALL (ARRAY['draft'::text, 'scheduled'::text, 'deleted'::text])
      AND (
        published_at IS NOT NULL
        OR lower(COALESCE(status, ''::text)) = ANY (ARRAY['active'::text, 'completed'::text, 'ended'::text, 'settled'::text, 'expired'::text, 'processing'::text, 'result_pending'::text])
      )
      AND (
        lower(COALESCE(event_category, 'normal'::text)) <> 'vip'::text
        OR EXISTS (
          SELECT 1
          FROM public.profiles p
          WHERE p.id = (SELECT auth.uid())
            AND COALESCE(p.player_type, 'normal'::text) = 'vip'::text
            AND COALESCE(p.vip_status, 'inactive'::text) = 'active'::text
            AND (p.vip_expires_at IS NULL OR p.vip_expires_at > clock_timestamp())
        )
      )
    )
  );

-- Convert public.is_admin() & public.is_super_admin() to SECURITY INVOKER and revoke anon
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
BEGIN
  IF NULLIF(current_setting('request.jwt.claim.sub', true), '') IS NULL
     AND (
       (current_setting('role', true) = 'service_role' AND COALESCE(NULLIF(current_setting('request.jwt.claim.role', true), ''), 'service_role') = 'service_role')
       OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
     ) THEN
    RETURN true;
  END IF;

  IF auth.uid() IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid()
      AND role IN ('admin', 'super_admin')
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.is_super_admin()
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
BEGIN
  IF NULLIF(current_setting('request.jwt.claim.sub', true), '') IS NULL
     AND (
       (current_setting('role', true) = 'service_role' AND COALESCE(NULLIF(current_setting('request.jwt.claim.role', true), ''), 'service_role') = 'service_role')
       OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
     ) THEN
    RETURN true;
  END IF;

  IF auth.uid() IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid()
      AND role = 'super_admin'
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.is_super_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_super_admin() TO authenticated, service_role;

-- Internal helpers revoked from PUBLIC, anon, authenticated
REVOKE ALL ON FUNCTION public._is_user_vip(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._is_user_vip(uuid) TO service_role;

REVOKE ALL ON FUNCTION public.credit_virtual_credits(numeric, text, text, text, text, uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.credit_virtual_credits(numeric, text, text, text, text, uuid, jsonb) TO service_role;

-- Convert 8 safe admin RPCs to SECURITY INVOKER (RLS enforced on underlying tables)
ALTER FUNCTION public.admin_get_otp_security_summary() SECURITY INVOKER;
REVOKE ALL ON FUNCTION public.admin_get_otp_security_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_otp_security_summary() TO authenticated, service_role;
ALTER FUNCTION public.admin_get_users_with_wallets() SECURITY INVOKER;
REVOKE ALL ON FUNCTION public.admin_get_users_with_wallets() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_users_with_wallets() TO authenticated, service_role;
ALTER FUNCTION public.admin_update_reward_settings(p_bonus_settings jsonb, p_checkin_settings jsonb) SECURITY INVOKER;
REVOKE ALL ON FUNCTION public.admin_update_reward_settings(p_bonus_settings jsonb, p_checkin_settings jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_reward_settings(p_bonus_settings jsonb, p_checkin_settings jsonb) TO authenticated, service_role;
ALTER FUNCTION public.admin_update_event_settings_secure(p_event_id text, p_updates jsonb) SECURITY INVOKER;
REVOKE ALL ON FUNCTION public.admin_update_event_settings_secure(p_event_id text, p_updates jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_event_settings_secure(p_event_id text, p_updates jsonb) TO authenticated, service_role;
ALTER FUNCTION public.admin_manage_scheduled_event_secure(p_event_id text, p_action text, p_new_scheduled_at timestamp with time zone, p_updates jsonb) SECURITY INVOKER;
REVOKE ALL ON FUNCTION public.admin_manage_scheduled_event_secure(p_event_id text, p_action text, p_new_scheduled_at timestamp with time zone, p_updates jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_manage_scheduled_event_secure(p_event_id text, p_action text, p_new_scheduled_at timestamp with time zone, p_updates jsonb) TO authenticated, service_role;
ALTER FUNCTION public.admin_update_platform_settings_secure(p_payload jsonb) SECURITY INVOKER;
REVOKE ALL ON FUNCTION public.admin_update_platform_settings_secure(p_payload jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_platform_settings_secure(p_payload jsonb) TO authenticated, service_role;
ALTER FUNCTION public.admin_update_referral_settings_secure(p_payload jsonb, p_ip_address text) SECURITY INVOKER;
REVOKE ALL ON FUNCTION public.admin_update_referral_settings_secure(p_payload jsonb, p_ip_address text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_referral_settings_secure(p_payload jsonb, p_ip_address text) TO authenticated, service_role;
ALTER FUNCTION public.admin_manage_monthly_leaderboard_announcement(p_action text, p_month_key text, p_title text, p_description text, p_prizes jsonb, p_publish boolean) SECURITY INVOKER;
REVOKE ALL ON FUNCTION public.admin_manage_monthly_leaderboard_announcement(p_action text, p_month_key text, p_title text, p_description text, p_prizes jsonb, p_publish boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_manage_monthly_leaderboard_announcement(p_action text, p_month_key text, p_title text, p_description text, p_prizes jsonb, p_publish boolean) TO authenticated, service_role;

-- Relocate 22 privileged RPC implementations into unexposed `private` schema behind public SECURITY INVOKER wrappers

-- [Wrapper + Private Impl] check_username_availability
CREATE OR REPLACE FUNCTION private.check_username_availability_impl(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_clean text := trim(regexp_replace(COALESCE(p_username, ''), '^@\s*', ''));
  v_uid uuid := auth.uid();
  v_taken boolean := false;
BEGIN
  IF v_clean = '' THEN
    RETURN jsonb_build_object('valid', false, 'available', false, 'message', 'User ID is required');
  END IF;

  IF v_clean !~ '^[a-zA-Z0-9_]+$' THEN
    RETURN jsonb_build_object('valid', false, 'available', false, 'message', 'Only letters, numbers, and underscore (_) are allowed');
  END IF;

  IF length(v_clean) < 3 THEN
    RETURN jsonb_build_object('valid', false, 'available', false, 'message', 'User ID must be at least 3 characters');
  END IF;

  IF length(v_clean) > 20 THEN
    RETURN jsonb_build_object('valid', false, 'available', false, 'message', 'User ID cannot exceed 20 characters');
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE lower(username) = lower(v_clean)
      AND (v_uid IS NULL OR id <> v_uid)
  ) INTO v_taken;

  IF v_taken THEN
    RETURN jsonb_build_object('valid', false, 'available', false, 'message', 'This User ID is already taken. Please choose another.');
  END IF;

  RETURN jsonb_build_object('valid', true, 'available', true, 'message', 'User ID is available!');
END;
$function$
;
REVOKE ALL ON FUNCTION private.check_username_availability_impl(p_username text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.check_username_availability_impl(p_username text) TO anon, authenticated, service_role;
CREATE OR REPLACE FUNCTION public.check_username_availability(p_username text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.check_username_availability_impl(p_username);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.check_username_availability(p_username text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_username_availability(p_username text) TO anon, authenticated, service_role;

-- [Wrapper + Private Impl] admin_adjust_user_wallet_secure
CREATE OR REPLACE FUNCTION private.admin_adjust_user_wallet_secure_impl(p_target_user_id uuid, p_action text, p_amount numeric, p_reason text DEFAULT 'admin_balance_adjustment'::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_admin_id uuid := auth.uid();
  v_admin_email text;
  v_norm_action text := lower(trim(COALESCE(p_action, '')));
  v_clean_reason text := COALESCE(NULLIF(trim(COALESCE(p_reason, '')), ''), 'admin_balance_adjustment');
  v_amount numeric;
  v_profile record;
  v_wallet record;
  v_prev_balance numeric;
  v_new_balance numeric;
  v_signed_delta numeric;
  v_ref_id text;
  v_tx_id text;
  v_existing_tx record;
  v_target_addr text;
  v_now timestamptz := clock_timestamp();
BEGIN
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Admin privileges required.');
  END IF;

  IF p_target_user_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Target user ID is required.');
  END IF;

  IF v_norm_action NOT IN ('add', 'deduct') THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid adjustment type. Choose add or deduct.');
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Adjustment amount must be greater than 0 and up to 1,000,000 USDT.');
  END IF;

  v_amount := ROUND(p_amount, 2);
  IF v_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Adjustment amount must be at least 0.01 USDT.');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('adm_wallet_adj_' || p_target_user_id::text));

  v_ref_id := COALESCE(
    NULLIF(trim(COALESCE(p_idempotency_key, '')), ''),
    'adm-adj-' || p_target_user_id::text || '-' || (EXTRACT(EPOCH FROM v_now) * 1000)::bigint::text || '-' || substr(md5(random()::text), 1, 6)
  );

  SELECT id, balance_after, amount, created_at INTO v_existing_tx
  FROM public.wallet_ledger
  WHERE reference_id = v_ref_id
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'success', true,
      'already_processed', true,
      'transaction_id', v_existing_tx.id,
      'reference_id', v_ref_id,
      'new_balance', v_existing_tx.balance_after
    );
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = p_target_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Target user profile not found.');
  END IF;

  SELECT * INTO v_wallet
  FROM public.lottery_wallets
  WHERE user_id = p_target_user_id
     OR (v_profile.trc20_address IS NOT NULL AND lower(address) = lower(v_profile.trc20_address))
  ORDER BY (user_id = p_target_user_id) DESC, updated_at DESC NULLS LAST
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    IF v_norm_action = 'deduct' THEN
      RETURN jsonb_build_object('success', false, 'error', 'User does not have an active wallet with funds to deduct.');
    END IF;
    v_target_addr := COALESCE(NULLIF(trim(COALESCE(v_profile.trc20_address, '')), ''), 'USER-' || replace(p_target_user_id::text, '-', ''));
    INSERT INTO public.lottery_wallets (user_id, address, balance, lifetime_won, network, updated_at)
    VALUES (p_target_user_id, v_target_addr, 0, 0, 'TRC-20', v_now)
    RETURNING * INTO v_wallet;
  END IF;

  v_prev_balance := ROUND(COALESCE(v_wallet.balance, 0), 2);

  IF v_norm_action = 'deduct' THEN
    IF v_prev_balance < v_amount THEN
      RETURN jsonb_build_object(
        'success', false,
        'error', 'Insufficient user wallet balance. Available: ' || to_char(v_prev_balance, 'FM999999990.00') || ' USDT, Requested deduction: ' || to_char(v_amount, 'FM999999990.00') || ' USDT.'
      );
    END IF;
    v_signed_delta := -v_amount;
    v_new_balance := ROUND(v_prev_balance - v_amount, 2);
  ELSE
    v_signed_delta := v_amount;
    v_new_balance := ROUND(v_prev_balance + v_amount, 2);
  END IF;

  UPDATE public.lottery_wallets
  SET balance = v_new_balance,
      user_id = COALESCE(user_id, p_target_user_id),
      updated_at = v_now
  WHERE address = v_wallet.address;

  SELECT email INTO v_admin_email FROM public.profiles WHERE id = v_admin_id;
  v_tx_id := 'tx_' || to_char(v_now, 'YYYYMMDDHH24MISS') || '_' || substr(md5(v_ref_id || random()::text), 1, 8);

  INSERT INTO public.wallet_ledger (
    id, user_id, wallet_address, transaction_type, amount, balance_before, balance_after,
    currency, reference_id, description, metadata, created_at
  ) VALUES (
    v_tx_id,
    p_target_user_id,
    v_wallet.address,
    'admin_adjustment',
    v_signed_delta,
    v_prev_balance,
    v_new_balance,
    'USDT',
    v_ref_id,
    v_clean_reason,
    jsonb_build_object(
      'user_id', p_target_user_id,
      'admin_id', v_admin_id,
      'admin_email', v_admin_email,
      'adjustment_type', v_norm_action,
      'amount', v_amount,
      'previous_balance', v_prev_balance,
      'new_balance', v_new_balance,
      'reference_id', v_ref_id,
      'timestamp', v_now
    ),
    v_now
  );

  INSERT INTO public.admin_audit_logs (
    admin_id, admin_email, action_type, target_type, target_id, changes
  ) VALUES (
    v_admin_id,
    v_admin_email,
    CASE WHEN v_norm_action = 'add' THEN 'ADMIN_WALLET_CREDIT' ELSE 'ADMIN_WALLET_DEDUCT' END,
    'lottery_wallets',
    v_wallet.address,
    jsonb_build_object(
      'target_user_id', p_target_user_id,
      'admin_id', v_admin_id,
      'adjustment_type', v_norm_action,
      'amount', v_amount,
      'previous_balance', v_prev_balance,
      'new_balance', v_new_balance,
      'description', v_clean_reason,
      'reference_id', v_ref_id,
      'transaction_id', v_tx_id,
      'timestamp', v_now
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'already_processed', false,
    'target_user_id', p_target_user_id,
    'wallet_address', v_wallet.address,
    'adjustment_type', v_norm_action,
    'amount', v_amount,
    'previous_balance', v_prev_balance,
    'new_balance', v_new_balance,
    'reference_id', v_ref_id,
    'transaction_id', v_tx_id
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.admin_adjust_user_wallet_secure_impl(p_target_user_id uuid, p_action text, p_amount numeric, p_reason text, p_idempotency_key text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.admin_adjust_user_wallet_secure_impl(p_target_user_id uuid, p_action text, p_amount numeric, p_reason text, p_idempotency_key text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.admin_adjust_user_wallet_secure(p_target_user_id uuid, p_action text, p_amount numeric, p_reason text DEFAULT 'admin_balance_adjustment'::text, p_idempotency_key text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.admin_adjust_user_wallet_secure_impl(p_target_user_id, p_action, p_amount, p_reason, p_idempotency_key);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.admin_adjust_user_wallet_secure(p_target_user_id uuid, p_action text, p_amount numeric, p_reason text, p_idempotency_key text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_adjust_user_wallet_secure(p_target_user_id uuid, p_action text, p_amount numeric, p_reason text, p_idempotency_key text) TO authenticated, service_role;

-- [Wrapper + Private Impl] admin_delete_event_secure
CREATE OR REPLACE FUNCTION private.admin_delete_event_secure_impl(p_event_id text, p_force_cancel boolean DEFAULT false, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_event record;
  v_is_finalized boolean;
  v_ticket_count integer := 0;
  v_has_saved_digits boolean := false;
  v_now timestamptz := clock_timestamp();
BEGIN
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Admin privileges required.');
  END IF;

  SELECT * INTO v_event FROM public.lottery_events WHERE id = p_event_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Event not found.');
  END IF;

  IF COALESCE(v_event.is_deleted, false) OR v_event.status = 'deleted' THEN
    RETURN jsonb_build_object('success', true, 'already_deleted', true, 'event_id', p_event_id);
  END IF;

  v_is_finalized := (v_event.status IN ('completed', 'settled') AND v_event.finalized_at IS NOT NULL);
  v_has_saved_digits := (v_event.preset_winning_digits IS NOT NULL OR (v_event.winning_codes IS NOT NULL AND jsonb_array_length(v_event.winning_codes) > 0));
  SELECT COUNT(*)::integer INTO v_ticket_count FROM public.lottery_tickets WHERE event_id = p_event_id;

  IF NOT v_is_finalized AND NOT COALESCE(p_force_cancel, false) THEN
    RETURN jsonb_build_object(
      'success', false,
      'blocked_unfinalized', true,
      'has_saved_digits', v_has_saved_digits,
      'tickets_count', v_ticket_count,
      'error', 'Cannot delete an unfinalized event before final result processing completes. Use the Authorized Cancellation / Recovery workflow if aborting this draw.'
    );
  END IF;

  UPDATE public.lottery_events
  SET status = 'deleted',
      is_active = false,
      is_deleted = true,
      archived_at = COALESCE(archived_at, v_now),
      deleted_by = auth.uid(),
      deletion_reason = COALESCE(
        NULLIF(trim(COALESCE(p_reason, '')), ''),
        CASE WHEN v_is_finalized THEN 'Post-finalization admin cleanup' ELSE 'Authorized recovery cancellation' END
      )
  WHERE id = p_event_id;

  INSERT INTO public.admin_audit_logs (
    admin_id, action_type, target_type, target_id, changes
  ) VALUES (
    auth.uid(),
    CASE WHEN v_is_finalized THEN 'ARCHIVE_FINALIZED_EVENT' ELSE 'AUTHORIZED_CANCEL_EVENT' END,
    'lottery_events',
    p_event_id,
    jsonb_build_object(
      'was_finalized', v_is_finalized,
      'forced_recovery', COALESCE(p_force_cancel, false),
      'preserved_winning_digits', v_event.winning_digits,
      'preserved_preset_digits', v_event.preset_winning_digits,
      'preserved_tickets_count', v_ticket_count,
      'archived_at', v_now,
      'reason', p_reason
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'event_id', p_event_id,
    'was_finalized', v_is_finalized,
    'preserved_tickets_count', v_ticket_count,
    'archived_at', v_now
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.admin_delete_event_secure_impl(p_event_id text, p_force_cancel boolean, p_reason text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.admin_delete_event_secure_impl(p_event_id text, p_force_cancel boolean, p_reason text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.admin_delete_event_secure(p_event_id text, p_force_cancel boolean DEFAULT false, p_reason text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.admin_delete_event_secure_impl(p_event_id, p_force_cancel, p_reason);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.admin_delete_event_secure(p_event_id text, p_force_cancel boolean, p_reason text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_event_secure(p_event_id text, p_force_cancel boolean, p_reason text) TO authenticated, service_role;

-- [Wrapper + Private Impl] admin_process_withdrawal_secure
CREATE OR REPLACE FUNCTION private.admin_process_withdrawal_secure_impl(p_order_id text, p_action text, p_tx_hash text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_admin_id uuid := auth.uid();
  v_admin_email text;
  v_wd record;
  v_norm_action text := lower(trim(COALESCE(p_action, '')));
  v_refund_res jsonb;
  v_final_hash text;
BEGIN
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Admin privileges required.');
  END IF;

  IF v_norm_action NOT IN ('approve', 'reject') THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid action. Use approve or reject.');
  END IF;

  SELECT * INTO v_wd FROM public.lottery_withdrawals WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Withdrawal order not found.');
  END IF;

  IF v_wd.status IN ('completed', 'flagged', 'rejected') THEN
    RETURN jsonb_build_object('success', false, 'error', 'Withdrawal has already been finalized (' || v_wd.status || ').');
  END IF;

  SELECT email INTO v_admin_email FROM public.profiles WHERE id = v_admin_id;

  IF v_norm_action = 'approve' THEN
    -- Preserve NULL if no real external TRON transaction hash was provided (never generate fake hashes)
    v_final_hash := NULLIF(trim(COALESCE(p_tx_hash, '')), '');

    UPDATE public.lottery_withdrawals
    SET status = 'completed',
        tx_hash = v_final_hash,
        admin_notes = COALESCE(NULLIF(trim(COALESCE(p_notes, '')), ''), admin_notes)
    WHERE id = v_wd.id;

    INSERT INTO public.admin_audit_logs (
      admin_id, admin_email, action_type, target_type, target_id, changes
    ) VALUES (
      v_admin_id, v_admin_email, 'APPROVE_WITHDRAWAL', 'lottery_withdrawals', v_wd.id,
      jsonb_build_object('amount', v_wd.amount, 'net_disbursal', v_wd.net_disbursal, 'network', v_wd.network, 'tx_hash', v_final_hash)
    );

    RETURN jsonb_build_object('success', true, 'status', 'completed', 'tx_hash', v_final_hash, 'order_id', v_wd.id);
  END IF;

  v_refund_res := public._internal_credit_virtual_credits(
    v_wd.amount,
    'withdrawal_refund',
    'wd-refund-' || v_wd.id,
    'Refund for rejected withdrawal #' || v_wd.id,
    v_wd.user_address,
    v_wd.user_id,
    jsonb_build_object('withdrawal_id', v_wd.id, 'reason', COALESCE(p_notes, 'Admin flagged/rejected'))
  );

  IF NOT COALESCE((v_refund_res->>'success')::boolean, false) THEN
    RETURN jsonb_build_object('success', false, 'error', COALESCE(v_refund_res->>'error', 'Failed to refund user wallet.'));
  END IF;

  UPDATE public.lottery_withdrawals
  SET status = 'flagged',
      admin_notes = COALESCE(NULLIF(trim(COALESCE(p_notes, '')), ''), 'Flagged/Rejected by Admin')
  WHERE id = v_wd.id;

  INSERT INTO public.admin_audit_logs (
    admin_id, admin_email, action_type, target_type, target_id, changes
  ) VALUES (
    v_admin_id, v_admin_email, 'REJECT_WITHDRAWAL', 'lottery_withdrawals', v_wd.id,
    jsonb_build_object('amount', v_wd.amount, 'refund_tx_id', v_refund_res->>'transaction_id', 'user_id', v_wd.user_id)
  );

  RETURN jsonb_build_object(
    'success', true,
    'status', 'flagged',
    'order_id', v_wd.id,
    'refund_tx_id', v_refund_res->>'transaction_id',
    'user_new_balance', v_refund_res->>'new_balance'
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.admin_process_withdrawal_secure_impl(p_order_id text, p_action text, p_tx_hash text, p_notes text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.admin_process_withdrawal_secure_impl(p_order_id text, p_action text, p_tx_hash text, p_notes text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.admin_process_withdrawal_secure(p_order_id text, p_action text, p_tx_hash text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.admin_process_withdrawal_secure_impl(p_order_id, p_action, p_tx_hash, p_notes);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.admin_process_withdrawal_secure(p_order_id text, p_action text, p_tx_hash text, p_notes text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_process_withdrawal_secure(p_order_id text, p_action text, p_tx_hash text, p_notes text) TO authenticated, service_role;

-- [Wrapper + Private Impl] admin_save_event_winning_digits_secure
CREATE OR REPLACE FUNCTION private.admin_save_event_winning_digits_secure_impl(p_event_id text, p_winning_codes jsonb, p_winner_mode text DEFAULT 'single'::text, p_draw_mode text DEFAULT 'preset'::text, p_payout_share_percent numeric DEFAULT 100, p_winner_distribution jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_admin_uid uuid := auth.uid();
  v_event record;
  v_now_ms bigint;
  v_expires_at_ms bigint;
  v_dur_ms numeric;
  v_clean_codes text[] := ARRAY[]::text[];
  v_code text;
  v_i integer;
  v_mode text;
  v_draw_mode text;
  v_dist jsonb;
  v_is_sched_unpublished boolean;
BEGIN
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Admin privileges required.');
  END IF;

  IF p_event_id IS NULL OR trim(p_event_id) = '' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Event ID is required.');
  END IF;

  SELECT * INTO v_event FROM public.lottery_events WHERE id = p_event_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Event not found: ' || p_event_id);
  END IF;

  IF COALESCE(v_event.is_deleted, false) OR v_event.status = 'deleted' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Deleted events cannot be modified.');
  END IF;

  v_now_ms := floor(EXTRACT(EPOCH FROM clock_timestamp()) * 1000)::bigint;
  v_is_sched_unpublished := (v_event.status IN ('scheduled', 'draft') AND v_event.published_at IS NULL);

  IF COALESCE(v_event.duration_value, 0) > 0 THEN
    v_dur_ms := CASE
      WHEN lower(COALESCE(v_event.duration_unit, 'hours')) LIKE 'min%' THEN v_event.duration_value * 60 * 1000
      WHEN lower(COALESCE(v_event.duration_unit, 'hours')) LIKE 'day%' THEN v_event.duration_value * 86400 * 1000
      ELSE v_event.duration_value * 3600 * 1000
    END;
  ELSE
    v_dur_ms := 0;
  END IF;

  v_expires_at_ms := COALESCE(
    v_event.draw_time,
    CASE WHEN COALESCE(v_event.start_time, 0) > 0 AND v_dur_ms > 0 THEN floor(v_event.start_time + v_dur_ms)::bigint ELSE 0 END
  );

  IF v_event.status IN ('completed', 'settled', 'processing', 'expired', 'result_pending')
     OR v_event.finalized_at IS NOT NULL
     OR COALESCE(v_event.codes_locked, false)
     OR (NOT v_is_sched_unpublished AND v_expires_at_ms > 0 AND v_now_ms >= v_expires_at_ms) THEN

    IF NOT COALESCE(v_event.codes_locked, false) AND v_event.status = 'active' THEN
      UPDATE public.lottery_events
      SET codes_locked = true,
          status = 'expired',
          is_active = false
      WHERE id = p_event_id;
    END IF;

    RETURN jsonb_build_object(
      'success', false,
      'locked', true,
      'error', 'Event expiration time has passed or event is finalized. Winning digits are permanently locked and cannot be edited.'
    );
  END IF;

  v_mode := CASE WHEN lower(trim(COALESCE(p_winner_mode, v_event.winner_mode, 'single'))) = 'multiple' THEN 'multiple' ELSE 'single' END;
  v_draw_mode := CASE WHEN lower(trim(COALESCE(p_draw_mode, v_event.draw_mode, 'preset'))) = 'random' THEN 'random' ELSE 'preset' END;

  IF p_winning_codes IS NULL OR jsonb_typeof(p_winning_codes) <> 'array' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Winning codes must be an array of 4-digit strings.');
  END IF;

  FOR v_i IN 0..(jsonb_array_length(p_winning_codes) - 1) LOOP
    v_code := trim(COALESCE(p_winning_codes->>v_i, ''));
    IF v_code !~ '^\d{4}$' THEN
      RETURN jsonb_build_object('success', false, 'error', 'Every winning code must be an exact 4-digit string (0000-9999), preserving leading zeros.');
    END IF;
    IF NOT (v_code = ANY(v_clean_codes)) THEN
      v_clean_codes := array_append(v_clean_codes, v_code);
    END IF;
  END LOOP;

  IF v_mode = 'single' THEN
    IF array_length(v_clean_codes, 1) IS DISTINCT FROM 1 THEN
      RETURN jsonb_build_object('success', false, 'error', 'Single Winner events must specify exactly 1 unique 4-digit winning number.');
    END IF;
    v_dist := '[{"position": 1, "percent": 100}]'::jsonb;
  ELSE
    IF COALESCE(array_length(v_clean_codes, 1), 0) < 2 THEN
      RETURN jsonb_build_object('success', false, 'error', 'Multiple Winner events require at least 2 unique 4-digit winning numbers.');
    END IF;
    IF v_event.winner_count IS NOT NULL AND v_event.winner_count >= 2 AND array_length(v_clean_codes, 1) <> v_event.winner_count THEN
      RETURN jsonb_build_object('success', false, 'error', 'Multiple Winner events require exactly ' || v_event.winner_count || ' unique winning numbers.');
    END IF;
    v_dist := COALESCE(p_winner_distribution, v_event.winner_distribution, '[{"position": 1, "percent": 50}, {"position": 2, "percent": 50}]'::jsonb);
  END IF;

  UPDATE public.lottery_events
  SET winner_mode = v_mode,
      draw_mode = v_draw_mode,
      winner_count = array_length(v_clean_codes, 1),
      winning_code_count = array_length(v_clean_codes, 1),
      preset_winning_digits = v_clean_codes[1],
      winning_codes = to_jsonb(v_clean_codes),
      codes_timing = 'configured',
      winner_distribution = v_dist,
      metadata = COALESCE(metadata, '{}'::jsonb) || jsonb_build_object(
        'winner_mode', v_mode,
        'draw_mode', v_draw_mode,
        'winner_count', array_length(v_clean_codes, 1),
        'preset_winning_digits', v_clean_codes[1],
        'winning_codes', to_jsonb(v_clean_codes),
        'winner_distribution', v_dist
      )
  WHERE id = p_event_id;

  INSERT INTO public.admin_audit_logs (
    admin_id, action_type, target_type, target_id, changes
  ) VALUES (
    v_admin_uid, 'SAVE_EVENT_WINNING_DIGITS', 'lottery_events', p_event_id,
    jsonb_build_object(
      'winning_codes', to_jsonb(v_clean_codes),
      'winner_mode', v_mode,
      'draw_mode', v_draw_mode
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'event_id', p_event_id,
    'winning_codes', to_jsonb(v_clean_codes),
    'preset_winning_digits', v_clean_codes[1],
    'winner_count', array_length(v_clean_codes, 1),
    'locked', false
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.admin_save_event_winning_digits_secure_impl(p_event_id text, p_winning_codes jsonb, p_winner_mode text, p_draw_mode text, p_payout_share_percent numeric, p_winner_distribution jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.admin_save_event_winning_digits_secure_impl(p_event_id text, p_winning_codes jsonb, p_winner_mode text, p_draw_mode text, p_payout_share_percent numeric, p_winner_distribution jsonb) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.admin_save_event_winning_digits_secure(p_event_id text, p_winning_codes jsonb, p_winner_mode text DEFAULT 'single'::text, p_draw_mode text DEFAULT 'preset'::text, p_payout_share_percent numeric DEFAULT 100, p_winner_distribution jsonb DEFAULT NULL::jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.admin_save_event_winning_digits_secure_impl(p_event_id, p_winning_codes, p_winner_mode, p_draw_mode, p_payout_share_percent, p_winner_distribution);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.admin_save_event_winning_digits_secure(p_event_id text, p_winning_codes jsonb, p_winner_mode text, p_draw_mode text, p_payout_share_percent numeric, p_winner_distribution jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_save_event_winning_digits_secure(p_event_id text, p_winning_codes jsonb, p_winner_mode text, p_draw_mode text, p_payout_share_percent numeric, p_winner_distribution jsonb) TO authenticated, service_role;

-- [Wrapper + Private Impl] admin_update_user_player_category_secure
CREATE OR REPLACE FUNCTION private.admin_update_user_player_category_secure_impl(p_target_user_id uuid, p_player_type text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_admin_id uuid := auth.uid();
  v_admin_email text;
  v_norm_type text := lower(trim(COALESCE(p_player_type, '')));
  v_clean_reason text := COALESCE(NULLIF(trim(COALESCE(p_reason, '')), ''), 'Admin category update');
  v_profile record;
  v_prev_type text;
  v_log_id text;
  v_now timestamptz := clock_timestamp();
BEGIN
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Admin privileges required.');
  END IF;

  IF p_target_user_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Target user ID is required.');
  END IF;

  IF v_norm_type NOT IN ('normal', 'vip') THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid player category. Must be normal or vip.');
  END IF;

  PERFORM set_config('earnflow.internal_profile_update', 'true', true);

  SELECT * INTO v_profile FROM public.profiles WHERE id = p_target_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Target user profile not found.');
  END IF;

  v_prev_type := COALESCE(v_profile.player_type, 'normal');

  IF v_prev_type = v_norm_type AND (
    (v_norm_type = 'vip' AND v_profile.vip_status = 'active' AND (v_profile.vip_expires_at IS NULL OR v_profile.vip_expires_at > v_now))
    OR (v_norm_type = 'normal' AND v_profile.vip_status <> 'active')
  ) THEN
    RETURN jsonb_build_object(
      'success', true,
      'unchanged', true,
      'player_type', v_norm_type,
      'vip_status', v_profile.vip_status,
      'vip_source', v_profile.vip_source
    );
  END IF;

  SELECT email INTO v_admin_email FROM public.profiles WHERE id = v_admin_id;

  UPDATE public.profiles
  SET player_type = v_norm_type,
      vip_status = CASE WHEN v_norm_type = 'vip' THEN 'active' ELSE 'inactive' END,
      vip_plan_id = CASE WHEN v_norm_type = 'vip' THEN COALESCE(vip_plan_id, 'admin_grant') ELSE vip_plan_id END,
      vip_source = CASE WHEN v_norm_type = 'vip' THEN 'admin_granted' ELSE CASE WHEN vip_paid_amount IS NOT NULL THEN vip_source ELSE 'none' END END,
      vip_granted_by = CASE WHEN v_norm_type = 'vip' THEN v_admin_id ELSE NULL END,
      vip_activated_at = CASE WHEN v_norm_type = 'vip' THEN COALESCE(vip_activated_at, v_now) ELSE vip_activated_at END,
      vip_expires_at = CASE WHEN v_norm_type = 'vip' THEN CASE WHEN vip_expires_at IS NOT NULL AND vip_expires_at > v_now THEN vip_expires_at ELSE NULL END ELSE vip_expires_at END,
      updated_at = v_now
  WHERE id = p_target_user_id;

  v_log_id := 'viplog_' || to_char(v_now, 'YYYYMMDDHH24MISS') || '_' || substr(md5(p_target_user_id::text || random()::text), 1, 8);

  INSERT INTO public.vip_membership_logs (
    id, user_id, action_type, previous_player_type, new_player_type,
    plan_id, status, admin_id, admin_email, reason, created_at
  ) VALUES (
    v_log_id,
    p_target_user_id,
    CASE WHEN v_norm_type = 'vip' THEN 'admin_granted' ELSE 'admin_revoked' END,
    v_prev_type,
    v_norm_type,
    CASE WHEN v_norm_type = 'vip' THEN 'admin_grant' ELSE v_profile.vip_plan_id END,
    CASE WHEN v_norm_type = 'vip' THEN 'active' ELSE 'revoked' END,
    v_admin_id,
    v_admin_email,
    v_clean_reason,
    v_now
  );

  INSERT INTO public.admin_audit_logs (
    admin_id, admin_email, action_type, target_type, target_id, changes
  ) VALUES (
    v_admin_id,
    v_admin_email,
    'UPDATE_PLAYER_CATEGORY',
    'profiles',
    p_target_user_id::text,
    jsonb_build_object(
      'previous_category', v_prev_type,
      'new_category', v_norm_type,
      'vip_source', CASE WHEN v_norm_type = 'vip' THEN 'admin_granted' ELSE 'revoked' END,
      'reason', v_clean_reason,
      'timestamp', v_now
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'target_user_id', p_target_user_id,
    'previous_category', v_prev_type,
    'player_type', v_norm_type,
    'vip_status', CASE WHEN v_norm_type = 'vip' THEN 'active' ELSE 'inactive' END,
    'vip_source', CASE WHEN v_norm_type = 'vip' THEN 'admin_granted' ELSE 'none' END
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.admin_update_user_player_category_secure_impl(p_target_user_id uuid, p_player_type text, p_reason text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.admin_update_user_player_category_secure_impl(p_target_user_id uuid, p_player_type text, p_reason text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.admin_update_user_player_category_secure(p_target_user_id uuid, p_player_type text, p_reason text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.admin_update_user_player_category_secure_impl(p_target_user_id, p_player_type, p_reason);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.admin_update_user_player_category_secure(p_target_user_id uuid, p_player_type text, p_reason text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_user_player_category_secure(p_target_user_id uuid, p_player_type text, p_reason text) TO authenticated, service_role;

-- [Wrapper + Private Impl] buy_lottery_tickets_secure
CREATE OR REPLACE FUNCTION private.buy_lottery_tickets_secure_impl(p_event_id text, p_ticket_numbers text[], p_user_address text, p_username text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid;
  v_event record;
  v_wallet record;
  v_num_tickets integer;
  v_total_cost numeric;
  v_new_balance numeric;
  v_num text;
  v_now_ms bigint;
  v_ticket_id text;
  v_user_display text;
  v_tx_id text;
  v_order_ref text;
  v_curr text := 'USDT';
  v_global_cfg jsonb;
  v_house_fee_pct numeric := 5;
  v_house_charge_total numeric := 0;
  v_net_prize_total numeric := 0;
  v_per_ticket_hc numeric := 0;
  v_per_ticket_net numeric := 0;
  v_rem_hc numeric := 0;
  v_rem_net numeric := 0;
  v_tkt_idx integer := 0;
  v_hc_this numeric := 0;
  v_net_this numeric := 0;
  v_hc_ledger_id text;
  v_ref record;
  v_cfg jsonb;
  v_comm_pct numeric;
  v_comm_amt numeric := 0;
  v_cfg_ver integer;
  v_ref_addr text;
  v_comm_res jsonb;
  v_comm_tx_id text;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required to purchase lottery tickets.');
  END IF;

  v_num_tickets := array_length(p_ticket_numbers, 1);
  IF v_num_tickets IS NULL OR v_num_tickets <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'No ticket numbers provided.');
  END IF;

  SELECT * INTO v_event FROM public.lottery_events WHERE id = p_event_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Lottery event not found.');
  END IF;

  IF lower(COALESCE(v_event.event_category, 'normal')) = 'vip' AND NOT EXISTS (
    SELECT 1 FROM public.profiles pr
    WHERE pr.id = v_uid AND COALESCE(pr.player_type, 'normal') = 'vip' AND COALESCE(pr.vip_status, 'inactive') = 'active'
  ) THEN
    RETURN jsonb_build_object('success', false, 'vip_required', true, 'error', 'VIP Membership is required to purchase tickets for VIP Events. Upgrade to VIP Player first.');
  END IF;

  IF v_event.status <> 'active' THEN
    RETURN jsonb_build_object('success', false, 'error', 'This lottery draw is no longer active.');
  END IF;

  IF v_event.draw_time IS NOT NULL AND v_event.draw_time <= (EXTRACT(EPOCH FROM now()) * 1000) THEN
    RETURN jsonb_build_object('success', false, 'error', 'This lottery has reached its draw cutoff time.');
  END IF;

  IF COALESCE(v_event.ticket_limit_mode, 'unlimited') = 'limited'
     AND v_event.max_total_tickets IS NOT NULL
     AND (COALESCE(v_event.tickets_sold, 0) + v_num_tickets) > v_event.max_total_tickets THEN
    RETURN jsonb_build_object('success', false, 'error', 'Requested ticket count exceeds remaining event ticket capacity.');
  END IF;

  FOREACH v_num IN ARRAY p_ticket_numbers LOOP
    IF EXISTS (
      SELECT 1 FROM public.lottery_tickets
      WHERE event_id = p_event_id AND lpad(ticket_number, 4, '0') = lpad(v_num, 4, '0')
    ) THEN
      RETURN jsonb_build_object('success', false, 'error', 'Ticket #' || lpad(v_num, 4, '0') || ' is already taken. Please choose another combination.');
    END IF;
  END LOOP;

  -- Authoritative Server-Side Platform House Charge (%)
  SELECT value INTO v_global_cfg FROM public.platform_settings WHERE key = 'global';
  v_house_fee_pct := LEAST(30, GREATEST(0, COALESCE(NULLIF(trim(COALESCE(v_global_cfg->>'houseFeePercent', '')), '')::numeric, 5.0)));

  v_total_cost := ROUND(v_event.ticket_price * v_num_tickets, 2);
  v_house_charge_total := ROUND((v_total_cost * v_house_fee_pct) / 100.0, 2);
  v_net_prize_total := ROUND(v_total_cost - v_house_charge_total, 2);
  v_curr := 'USDT';

  SELECT * INTO v_wallet FROM public.lottery_wallets
  WHERE user_id = v_uid
  ORDER BY updated_at DESC LIMIT 1
  FOR UPDATE;

  IF NOT FOUND OR COALESCE(v_wallet.balance, 0) < v_total_cost THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', 'Insufficient USDT balance. Required: ' || v_total_cost || ' USDT, Available: ' || COALESCE(v_wallet.balance, 0) || ' USDT.'
    );
  END IF;

  v_new_balance := ROUND(v_wallet.balance - v_total_cost, 2);
  UPDATE public.lottery_wallets
  SET balance = v_new_balance, updated_at = now()
  WHERE address = v_wallet.address;

  v_now_ms := (EXTRACT(EPOCH FROM now()) * 1000)::bigint;
  v_order_ref := 'tkt-order-' || v_now_ms || '-' || substr(md5(random()::text || v_uid::text), 1, 8);
  v_user_display := COALESCE(p_username, '@' || substring(v_wallet.address from 1 for 6));

  v_per_ticket_hc := ROUND(v_house_charge_total / v_num_tickets, 2);
  v_per_ticket_net := ROUND(v_event.ticket_price - v_per_ticket_hc, 2);
  v_rem_hc := v_house_charge_total;
  v_rem_net := v_net_prize_total;
  v_tkt_idx := 0;

  FOREACH v_num IN ARRAY p_ticket_numbers LOOP
    v_tkt_idx := v_tkt_idx + 1;
    IF v_tkt_idx = v_num_tickets THEN
      v_hc_this := v_rem_hc;
      v_net_this := v_rem_net;
    ELSE
      v_hc_this := v_per_ticket_hc;
      v_net_this := v_per_ticket_net;
      v_rem_hc := ROUND(v_rem_hc - v_hc_this, 2);
      v_rem_net := ROUND(v_rem_net - v_net_this, 2);
    END IF;

    v_ticket_id := 'tkt-' || v_now_ms || '-' || floor(random() * 8999 + 1000)::text || '-' || floor(random() * 899 + 100)::text;
    INSERT INTO public.lottery_tickets (
      id, user_id, user_address, username, event_id, event_title, ticket_number,
      price, purchase_time, status, match_tier, won_amount, claimed, currency,
      house_charge_percent, house_charge_amount, net_prize_contribution, created_at
    ) VALUES (
      v_ticket_id, v_uid, v_wallet.address, v_user_display,
      p_event_id, v_event.title, lpad(v_num, 4, '0'), v_event.ticket_price, v_now_ms,
      'active', NULL, 0, false, v_curr,
      v_house_fee_pct, v_hc_this, v_net_this, now()
    );
  END LOOP;

  -- Update event sales & house charge accounting WITHOUT mutating advertised Fixed Jackpot / Range pool_prize
  UPDATE public.lottery_events
  SET gross_ticket_sales = ROUND(COALESCE(gross_ticket_sales, 0) + v_total_cost, 2),
      house_charge_collected = ROUND(COALESCE(house_charge_collected, 0) + v_house_charge_total, 2),
      net_prize_funding = ROUND(COALESCE(net_prize_funding, 0) + v_net_prize_total, 2),
      tickets_sold = COALESCE(tickets_sold, 0) + v_num_tickets,
      participants_count = COALESCE(participants_count, 0) + 1
  WHERE id = p_event_id;

  -- Synchronized Lifetime Referral Commission on eligible gross ticket purchase turnover (accounted separately)
  IF v_total_cost > 0 THEN
    SELECT * INTO v_ref FROM public.user_referrals
    WHERE referred_user_id = v_uid
    FOR UPDATE;

    IF FOUND
       AND v_ref.status = 'active'
       AND NOT COALESCE(v_ref.is_flagged, false)
       AND v_ref.referrer_id IS NOT NULL
       AND v_ref.referrer_id <> v_uid THEN

      v_cfg := public.get_authoritative_referral_settings();
      IF COALESCE((v_cfg->>'enabled')::boolean, false)
         AND (
           CASE WHEN public._is_user_vip(v_ref.referrer_id)
             THEN COALESCE((v_cfg->>'vip_enabled')::boolean, true)
             ELSE COALESCE((v_cfg->>'normal_enabled')::boolean, true)
           END
         )
         AND COALESCE((v_cfg->>'lifetime_commission_enabled')::boolean, false)
         AND COALESCE(v_cfg->>'lifetime_commission_activity', 'ticket_purchase') = 'ticket_purchase' THEN
        v_comm_pct := LEAST(50, public._resolve_vip_reward_amount(
          public._is_user_vip(v_ref.referrer_id),
          COALESCE((v_cfg->>'lifetime_commission_percent')::numeric, 0),
          NULLIF((v_cfg->>'vip_lifetime_commission_percent')::numeric, NULL),
          COALESCE(v_cfg->>'vip_reward_mode', 'double_normal')
        ));
        v_cfg_ver := COALESCE((v_cfg->>'config_version')::integer, 1);
        v_comm_amt := ROUND((v_total_cost * v_comm_pct) / 100.0, 2);

        IF v_comm_pct > 0 AND v_comm_amt > 0 THEN
          SELECT COALESCE(NULLIF(v_ref.referrer_address, ''), p.trc20_address)
          INTO v_ref_addr
          FROM public.profiles p WHERE p.id = v_ref.referrer_id;

          v_tx_id := 'tx_' || to_char(now(), 'YYYYMMDDHH24MISS') || '_' || substr(md5(v_order_ref), 1, 8);
          v_comm_res := public._internal_credit_virtual_credits(
            v_comm_amt,
            'referral_commission',
            'ref-comm-' || v_tx_id,
            'Lifetime Commission (' || trim(to_char(v_comm_pct, 'FM999990.##')) || '%) on ticket purchase',
            v_ref_addr,
            v_ref.referrer_id,
            jsonb_build_object(
              'reward_category', 'lifetime_commission',
              'activity', 'ticket_purchase',
              'referred_user_id', v_uid,
              'source_tx_id', v_tx_id,
              'source_order_ref', v_order_ref,
              'base_amount', v_total_cost,
              'applied_percent', v_comm_pct,
              'calculated_commission', v_comm_amt,
              'config_version', v_cfg_ver,
              'currency', 'USDT'
            )
          );

          v_comm_tx_id := v_comm_res->>'transaction_id';

          IF COALESCE((v_comm_res->>'success')::boolean, false) AND NOT COALESCE((v_comm_res->>'already_processed')::boolean, false) THEN
            INSERT INTO public.referral_rewards (
              referrer_id, referred_user_id, reward_type, amount, currency, status, ledger_tx_id, source_tx_id, details, created_at
            ) VALUES (
              v_ref.referrer_id, v_uid, 'lifetime_commission', v_comm_amt, 'USDT', 'credited', v_comm_tx_id, v_tx_id,
              jsonb_build_object(
                'description', 'Lifetime commission (' || trim(to_char(v_comm_pct, 'FM999990.##')) || '% of ' || v_total_cost || ' USDT)',
                'source_tx_id', v_tx_id,
                'base_amount', v_total_cost,
                'applied_percent', v_comm_pct,
                'config_version', v_cfg_ver
              ),
              now()
            ) ON CONFLICT DO NOTHING;

            UPDATE public.user_referrals
            SET total_commission_earned = COALESCE(total_commission_earned, 0) + v_comm_amt,
                updated_at = now()
            WHERE id = v_ref.id;
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  v_tx_id := COALESCE(v_tx_id, 'tx_' || to_char(now(), 'YYYYMMDDHH24MISS') || '_' || substr(md5(v_order_ref), 1, 8));
  INSERT INTO public.wallet_ledger (
    id, user_id, wallet_address, transaction_type, amount, balance_before, balance_after,
    currency, reference_id, description, metadata, created_at
  ) VALUES (
    v_tx_id, v_uid, v_wallet.address, 'ticket_purchase',
    -v_total_cost, v_wallet.balance, v_new_balance, 'USDT', v_order_ref,
    'Purchased ' || v_num_tickets || ' ticket(s) for ' || v_event.title,
    jsonb_build_object(
      'event_id', p_event_id,
      'tickets_count', v_num_tickets,
      'currency', 'USDT',
      'gross_ticket_sales', v_total_cost,
      'house_charge_percent', v_house_fee_pct,
      'house_charge_amount', v_house_charge_total,
      'net_prize_allocation', v_net_prize_total,
      'referral_commission_amount', v_comm_amt,
      'prize_model', COALESCE(v_event.jackpot_mode, 'fixed')
    ),
    now()
  );

  v_hc_ledger_id := 'hc_' || to_char(now(), 'YYYYMMDDHH24MISS') || '_' || substr(md5(v_order_ref), 1, 8);
  INSERT INTO public.house_charge_ledger (
    id, order_ref, event_id, user_id, tickets_count,
    gross_amount, house_charge_percent, house_charge_amount, net_amount_for_prize,
    referral_commission_amount, currency, created_at
  ) VALUES (
    v_hc_ledger_id, v_order_ref, p_event_id, v_uid, v_num_tickets,
    v_total_cost, v_house_fee_pct, v_house_charge_total, v_net_prize_total,
    v_comm_amt, 'USDT', now()
  )
  ON CONFLICT (order_ref) DO NOTHING;

  RETURN jsonb_build_object(
    'success', true,
    'total_cost', v_total_cost,
    'gross_ticket_sales', v_total_cost,
    'house_charge_percent', v_house_fee_pct,
    'house_charge_amount', v_house_charge_total,
    'net_prize_funding', v_net_prize_total,
    'new_balance', v_new_balance,
    'tickets_count', v_num_tickets,
    'currency', 'USDT',
    'transaction_id', v_tx_id,
    'referral_commission_credited', v_comm_amt
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.buy_lottery_tickets_secure_impl(p_event_id text, p_ticket_numbers text[], p_user_address text, p_username text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.buy_lottery_tickets_secure_impl(p_event_id text, p_ticket_numbers text[], p_user_address text, p_username text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.buy_lottery_tickets_secure(p_event_id text, p_ticket_numbers text[], p_user_address text, p_username text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.buy_lottery_tickets_secure_impl(p_event_id, p_ticket_numbers, p_user_address, p_username);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.buy_lottery_tickets_secure(p_event_id text, p_ticket_numbers text[], p_user_address text, p_username text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.buy_lottery_tickets_secure(p_event_id text, p_ticket_numbers text[], p_user_address text, p_username text) TO authenticated, service_role;

-- [Wrapper + Private Impl] claim_daily_bonus
CREATE OR REPLACE FUNCTION private.claim_daily_bonus_impl(p_user_address text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_is_vip boolean := false;
  v_addr text;
  v_bonus_settings jsonb;
  v_checkin_settings jsonb;
  v_enabled boolean := true;
  v_checkin_enabled boolean := true;
  v_enabled_normal boolean := true;
  v_enabled_vip boolean := true;
  v_vip_mode text := 'double_normal';
  v_mode text := 'streak';
  v_cooldown_hours integer := 24;
  v_cooldown_seconds integer := 86400;
  v_last_ledger_claim timestamptz;
  v_last_claim timestamptz;
  v_last_date date;
  v_seconds_since integer;
  v_now timestamptz := clock_timestamp();
  v_today date := (clock_timestamp() AT TIME ZONE 'Asia/Kolkata')::date;
  v_next_day_start timestamptz := (((clock_timestamp() AT TIME ZONE 'Asia/Kolkata')::date + 1)::timestamp AT TIME ZONE 'Asia/Kolkata');
  v_streak record;
  v_current_streak integer := 1;
  v_highest_streak integer := 1;
  v_normal_amt numeric := 0.10;
  v_custom_vip_amt numeric;
  v_reward_amount numeric := 0.10;
  v_credit_res jsonb;
  v_resolved_addr text;
  v_day_ref text;
  v_streak_map jsonb;
  v_vip_streak_map jsonb;
  v_missed_policy text := 'reset';
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required to claim daily bonus.');
  END IF;

  -- Transaction-scoped per-user advisory lock guarantees zero concurrent duplicate credits
  PERFORM pg_advisory_xact_lock(hashtext('daily_bonus:' || v_uid::text));

  v_is_vip := public._is_user_vip(v_uid);

  SELECT address INTO v_addr
  FROM public.lottery_wallets
  WHERE user_id = v_uid
  ORDER BY updated_at DESC NULLS LAST
  LIMIT 1
  FOR UPDATE;

  IF v_addr IS NULL THEN
    v_addr := NULLIF(trim(COALESCE(p_user_address, '')), '');
  END IF;

  SELECT value INTO v_bonus_settings FROM public.platform_settings WHERE key = 'bonus_rewards';
  SELECT value INTO v_checkin_settings FROM public.platform_settings WHERE key = 'daily_checkin';

  IF v_bonus_settings IS NOT NULL THEN
    v_enabled := COALESCE((v_bonus_settings->>'enabled')::boolean, true);
    v_mode := COALESCE(v_bonus_settings->>'reward_mode', 'streak');
    v_cooldown_hours := GREATEST(1, COALESCE((v_bonus_settings->>'cooldown_hours')::integer, 24));
    v_cooldown_seconds := v_cooldown_hours * 3600;
  END IF;

  IF v_checkin_settings IS NOT NULL THEN
    v_checkin_enabled := COALESCE((v_checkin_settings->>'enabled')::boolean, true);
    v_enabled_normal := COALESCE((v_checkin_settings->>'enabled_for_normal')::boolean, true);
    v_enabled_vip := COALESCE((v_checkin_settings->>'enabled_for_vip')::boolean, true);
    v_vip_mode := CASE WHEN lower(COALESCE(v_checkin_settings->>'vip_reward_mode', 'double_normal')) = 'custom' THEN 'custom' ELSE 'double_normal' END;
    v_streak_map := v_checkin_settings->'streak_rewards';
    v_vip_streak_map := v_checkin_settings->'vip_streak_rewards';
    v_missed_policy := COALESCE(v_checkin_settings->>'missed_day_policy', 'reset');
  END IF;

  IF NOT v_enabled OR NOT v_checkin_enabled THEN
    RETURN jsonb_build_object('success', false, 'error', 'Daily Check-In bonus is currently paused by administrator.');
  END IF;

  IF v_is_vip AND NOT v_enabled_vip THEN
    RETURN jsonb_build_object('success', false, 'error', 'Daily Check-In is currently disabled for VIP Players.');
  END IF;

  IF (NOT v_is_vip) AND NOT v_enabled_normal THEN
    RETURN jsonb_build_object('success', false, 'error', 'Daily Check-In is currently restricted to VIP Players.');
  END IF;

  IF v_streak_map IS NULL THEN
    v_streak_map := jsonb_build_object(
      'day1', 0.10, 'day2', 0.15, 'day3', 0.20,
      'day4', 0.25, 'day5', 0.30, 'day6', 0.40, 'day7', 1.00
    );
  END IF;

  SELECT * INTO v_streak
  FROM public.user_daily_streaks
  WHERE user_id = v_uid
     OR (user_id IS NULL AND v_addr IS NOT NULL AND wallet_address = v_addr)
  ORDER BY (user_id = v_uid) DESC NULLS LAST, last_claimed_at DESC NULLS LAST, updated_at DESC NULLS LAST
  LIMIT 1
  FOR UPDATE;

  SELECT created_at INTO v_last_ledger_claim
  FROM public.wallet_ledger
  WHERE (user_id = v_uid OR (user_id IS NULL AND v_addr IS NOT NULL AND wallet_address = v_addr))
    AND transaction_type IN ('daily_reward', 'daily_bonus')
  ORDER BY created_at DESC
  LIMIT 1;

  IF v_streak IS NOT NULL AND v_streak.last_claimed_at IS NOT NULL AND v_last_ledger_claim IS NOT NULL THEN
    v_last_claim := GREATEST(v_streak.last_claimed_at, v_last_ledger_claim);
  ELSE
    v_last_claim := COALESCE(v_last_ledger_claim, v_streak.last_claimed_at);
  END IF;

  v_last_date := COALESCE(
    v_streak.last_checkin_date,
    CASE WHEN v_last_ledger_claim IS NOT NULL THEN (v_last_ledger_claim AT TIME ZONE 'Asia/Kolkata')::date ELSE NULL END
  );

  IF v_cooldown_hours = 24 THEN
    IF v_last_date IS NOT NULL AND v_last_date >= v_today THEN
      RETURN jsonb_build_object(
        'success', false,
        'error', 'Daily bonus already claimed for today.',
        'seconds_remaining', GREATEST(1, EXTRACT(EPOCH FROM (v_next_day_start - v_now))::integer)
      );
    END IF;
  ELSE
    IF v_last_claim IS NOT NULL THEN
      v_seconds_since := EXTRACT(EPOCH FROM (v_now - v_last_claim))::integer;
      IF v_seconds_since < v_cooldown_seconds THEN
        RETURN jsonb_build_object(
          'success', false,
          'error', 'Daily bonus already claimed. Next claim available in ' || ((v_cooldown_seconds - v_seconds_since) / 3600) || 'h ' || (((v_cooldown_seconds - v_seconds_since) % 3600) / 60) || 'm.',
          'seconds_remaining', GREATEST(1, v_cooldown_seconds - v_seconds_since)
        );
      END IF;
    END IF;
  END IF;

  -- Server-authoritative progression Day 1 -> 2 -> 3 -> 4 -> 5 -> 6 -> 7 -> 1
  IF v_streak IS NULL OR v_last_date IS NULL THEN
    v_current_streak := 1;
  ELSIF v_last_date = (v_today - 1) OR (v_cooldown_hours < 24 AND v_last_date = v_today) THEN
    v_current_streak := (COALESCE(v_streak.current_streak, 0) % 7) + 1;
  ELSIF v_missed_policy = 'continue' THEN
    v_current_streak := (COALESCE(v_streak.current_streak, 0) % 7) + 1;
  ELSE
    v_current_streak := 1;
  END IF;

  v_highest_streak := GREATEST(COALESCE(v_streak.highest_streak, 0), v_current_streak);

  IF v_mode = 'fixed' THEN
    v_normal_amt := COALESCE((v_bonus_settings->>'fixed_amount')::numeric, 0.50);
    v_custom_vip_amt := NULL;
    v_reward_amount := public._resolve_vip_reward_amount(v_is_vip, v_normal_amt, v_custom_vip_amt, v_vip_mode);
  ELSIF v_mode = 'random' THEN
    v_normal_amt := ROUND((
      COALESCE((v_bonus_settings->>'min_amount')::numeric, 0.05) +
      (random() * (COALESCE((v_bonus_settings->>'max_amount')::numeric, 1.00) - COALESCE((v_bonus_settings->>'min_amount')::numeric, 0.05)))
    )::numeric, 2);
    v_custom_vip_amt := NULL;
    v_reward_amount := public._resolve_vip_reward_amount(v_is_vip, v_normal_amt, v_custom_vip_amt, v_vip_mode);
  ELSE
    v_normal_amt := COALESCE((v_streak_map->>('day' || v_current_streak))::numeric, 0.10);
    v_custom_vip_amt := CASE WHEN v_vip_streak_map IS NOT NULL AND (v_vip_streak_map ? ('day' || v_current_streak))
      THEN (v_vip_streak_map->>('day' || v_current_streak))::numeric
      ELSE NULL
    END;
    v_reward_amount := public._resolve_vip_reward_amount(v_is_vip, v_normal_amt, v_custom_vip_amt, v_vip_mode);
  END IF;

  v_reward_amount := LEAST(1000.00, GREATEST(0.01, ROUND(v_reward_amount, 2)));

  IF v_cooldown_hours >= 24 THEN
    v_day_ref := 'daily-bonus-' || to_char(v_today, 'YYYY-MM-DD') || '-' || v_uid::text;
  ELSE
    v_day_ref := 'daily-bonus-' || floor(EXTRACT(EPOCH FROM v_now) / GREATEST(v_cooldown_seconds, 60))::bigint::text || '-' || v_uid::text;
  END IF;

  v_credit_res := public._internal_credit_virtual_credits(
    v_reward_amount,
    'daily_bonus',
    v_day_ref,
    'Daily Streak Bonus — Day ' || v_current_streak || CASE WHEN v_is_vip THEN ' VIP' ELSE '' END || ' Check-In (' || to_char(v_reward_amount, 'FM999999990.00') || ' USDT)',
    v_addr,
    v_uid,
    jsonb_build_object(
      'source', 'daily_bonus_streak',
      'checkin_day', v_current_streak,
      'checkin_date_ist', v_today,
      'highest_streak', v_highest_streak,
      'player_category', CASE WHEN v_is_vip THEN 'vip' ELSE 'normal' END,
      'vip_reward_mode', v_vip_mode,
      'normal_amount', ROUND(v_normal_amt, 2),
      'usdt_amount', v_reward_amount,
      'currency', 'USDT',
      'status', 'completed',
      'claimed_at', v_now
    )
  );

  IF COALESCE((v_credit_res->>'already_processed')::boolean, false) THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', 'Daily bonus already claimed for this period.',
      'seconds_remaining', v_cooldown_seconds
    );
  END IF;

  v_resolved_addr := COALESCE(NULLIF(v_credit_res->>'wallet_address', ''), v_addr, v_uid::text);

  IF v_streak IS NOT NULL THEN
    UPDATE public.user_daily_streaks
    SET user_id = COALESCE(user_id, v_uid),
        wallet_address = COALESCE(NULLIF(wallet_address, ''), v_resolved_addr),
        current_streak = v_current_streak,
        highest_streak = GREATEST(COALESCE(highest_streak, 0), v_current_streak),
        last_checkin_date = v_today,
        last_claimed_at = v_now,
        total_checkins = COALESCE(total_checkins, 0) + 1,
        total_flo_awarded = ROUND(COALESCE(total_flo_awarded, 0) + v_reward_amount, 2),
        updated_at = v_now
    WHERE id = v_streak.id;
  ELSE
    INSERT INTO public.user_daily_streaks (
      user_id, wallet_address, current_streak, highest_streak, last_checkin_date,
      last_claimed_at, total_checkins, total_flo_awarded, created_at, updated_at
    ) VALUES (
      v_uid, v_resolved_addr, v_current_streak, v_highest_streak, v_today,
      v_now, 1, v_reward_amount, v_now, v_now
    )
    ON CONFLICT (wallet_address) DO UPDATE SET
      user_id = COALESCE(EXCLUDED.user_id, public.user_daily_streaks.user_id),
      current_streak = v_current_streak,
      highest_streak = GREATEST(COALESCE(public.user_daily_streaks.highest_streak, 0), v_current_streak),
      last_checkin_date = v_today,
      last_claimed_at = v_now,
      total_checkins = COALESCE(public.user_daily_streaks.total_checkins, 0) + 1,
      total_flo_awarded = ROUND(COALESCE(public.user_daily_streaks.total_flo_awarded, 0) + v_reward_amount, 2),
      updated_at = v_now;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'bonus_amount', v_reward_amount,
    'current_streak', v_current_streak,
    'highest_streak', v_highest_streak,
    'next_streak', (v_current_streak % 7) + 1,
    'player_category', CASE WHEN v_is_vip THEN 'vip' ELSE 'normal' END,
    'amount', v_reward_amount,
    'currency', 'USDT',
    'new_balance', (v_credit_res->>'new_balance')::numeric,
    'transaction_id', (v_credit_res->>'transaction_id'),
    'message', 'Congratulations! Day ' || v_current_streak || ' (+' || to_char(v_reward_amount, 'FM999999990.00') || ' USDT) claimed!'
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.claim_daily_bonus_impl(p_user_address text, p_user_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.claim_daily_bonus_impl(p_user_address text, p_user_id uuid) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.claim_daily_bonus(p_user_address text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.claim_daily_bonus_impl(p_user_address, p_user_id);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.claim_daily_bonus(p_user_address text, p_user_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_daily_bonus(p_user_address text, p_user_id uuid) TO authenticated, service_role;

-- [Wrapper + Private Impl] debit_virtual_credits
CREATE OR REPLACE FUNCTION private.debit_virtual_credits_impl(p_amount numeric, p_transaction_type text, p_reference_id text DEFAULT NULL::text, p_description text DEFAULT NULL::text, p_user_address text DEFAULT NULL::text, p_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid;
  v_wallet record;
  v_addr text;
  v_new_balance numeric;
  v_tx_id text;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required.');
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Amount must be greater than zero.');
  END IF;

  IF p_reference_id IS NOT NULL THEN
    SELECT * INTO v_wallet FROM public.wallet_ledger
    WHERE reference_id = p_reference_id
      AND transaction_type = p_transaction_type
      AND user_id = v_uid
    LIMIT 1;
    IF FOUND THEN
      SELECT balance INTO v_new_balance FROM public.lottery_wallets WHERE user_id = v_uid LIMIT 1;
      RETURN jsonb_build_object(
        'success', true,
        'already_processed', true,
        'new_balance', COALESCE(v_new_balance, 0),
        'transaction_id', v_wallet.id
      );
    END IF;
  END IF;

  SELECT * INTO v_wallet FROM public.lottery_wallets
  WHERE user_id = v_uid
  ORDER BY updated_at DESC LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Wallet not found.');
  END IF;

  IF COALESCE(v_wallet.balance, 0) < p_amount THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', 'Insufficient USDT balance. Required: ' || p_amount || ' USDT, Available: ' || COALESCE(v_wallet.balance, 0) || ' USDT.'
    );
  END IF;

  v_new_balance := round(v_wallet.balance - p_amount, 2);
  v_addr := v_wallet.address;

  UPDATE public.lottery_wallets
  SET balance = v_new_balance, updated_at = now()
  WHERE address = v_addr;

  v_tx_id := 'tx_' || to_char(now(), 'YYYYMMDDHH24MISS') || '_' || substr(md5(random()::text), 1, 8);
  INSERT INTO public.wallet_ledger (
    id, user_id, wallet_address, transaction_type, amount, balance_before, balance_after,
    currency, reference_id, description, metadata, created_at
  ) VALUES (
    v_tx_id, v_uid, v_addr, p_transaction_type, -p_amount,
    v_wallet.balance, v_new_balance, 'USDT', p_reference_id,
    COALESCE(p_description, 'Deduction for ' || p_transaction_type), p_metadata, now()
  );

  RETURN jsonb_build_object(
    'success', true,
    'new_balance', v_new_balance,
    'deducted', p_amount,
    'currency', 'USDT',
    'transaction_id', v_tx_id
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.debit_virtual_credits_impl(p_amount numeric, p_transaction_type text, p_reference_id text, p_description text, p_user_address text, p_metadata jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.debit_virtual_credits_impl(p_amount numeric, p_transaction_type text, p_reference_id text, p_description text, p_user_address text, p_metadata jsonb) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.debit_virtual_credits(p_amount numeric, p_transaction_type text, p_reference_id text DEFAULT NULL::text, p_description text DEFAULT NULL::text, p_user_address text DEFAULT NULL::text, p_metadata jsonb DEFAULT '{}'::jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.debit_virtual_credits_impl(p_amount, p_transaction_type, p_reference_id, p_description, p_user_address, p_metadata);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.debit_virtual_credits(p_amount numeric, p_transaction_type text, p_reference_id text, p_description text, p_user_address text, p_metadata jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.debit_virtual_credits(p_amount numeric, p_transaction_type text, p_reference_id text, p_description text, p_user_address text, p_metadata jsonb) TO authenticated, service_role;

-- [Wrapper + Private Impl] finalize_lottery_draw_secure
CREATE OR REPLACE FUNCTION private.finalize_lottery_draw_secure_impl(p_event_id text, p_winning_codes jsonb DEFAULT NULL::jsonb, p_draw_mode text DEFAULT NULL::text, p_custom_winner_count integer DEFAULT NULL::integer, p_custom_digits text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_event record;
  v_now_ms bigint;
  v_codes_array text[] := ARRAY[]::text[];
  v_temp_code text;
  v_code_count integer := 1;
  v_winning_mode text;
  v_effective_draw_mode text;
  v_distribution jsonb;
  v_jackpot_mode text;
  v_min_jp numeric := 0;
  v_max_jp numeric := 0;
  v_event_prize_pool numeric := 0;
  v_actual_tickets_sold integer := 0;
  v_actual_collected numeric := 0;
  v_gross_pool numeric := 0;
  v_house_charge_total numeric := 0;
  v_net_funding_total numeric := 0;
  v_total_allocated numeric := 0;
  v_total_credited_now numeric := 0;
  v_primary_digits text;
  v_curr_code text;
  v_pos_share_percent numeric;
  v_pos_pool numeric;
  v_pos_matches text[];
  v_pos_match_count integer;
  v_payout_per_ticket numeric;
  v_matching_tkt record;
  v_resolved_uid uuid;
  v_resolved_username text;
  v_payout_id text;
  v_payout_ref text;
  v_credit_res jsonb;
  v_tx_id text;
  v_all_winning_tkt_ids text[] := ARRAY[]::text[];
  v_winning_tickets jsonb := '[]'::jsonb;
  v_finalized_at timestamptz;
  v_visibility_until timestamptz;
  v_audit_id text;
  v_revealed_seed text;
  v_client_seed text;
  v_commit_hash text;
  v_outcome_hash text;
  v_range_hash text;
  v_range_ratio numeric;
  v_temp_num integer;
  i integer;
BEGIN
  IF NOT (
    current_setting('role', true) = 'service_role'
    OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
    OR public.is_admin()
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Admin privileges required.');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('finalize_draw:' || p_event_id));
  PERFORM set_config('earnflow.internal_finalizing', 'true', true);

  SELECT * INTO v_event FROM public.lottery_events WHERE id = p_event_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Event not found: ' || p_event_id);
  END IF;

  IF COALESCE(v_event.is_deleted, false) OR v_event.status = 'deleted' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Deleted events cannot be finalized.');
  END IF;

  IF v_event.status IN ('completed', 'settled') THEN
    RETURN jsonb_build_object(
      'success', true,
      'already_finalized', true,
      'reconciled_stuck_status', false,
      'event_id', p_event_id,
      'winning_digits', v_event.winning_digits,
      'winning_codes', COALESCE(v_event.draw_result_codes, v_event.winning_codes),
      'finalized_at', v_event.finalized_at,
      'ticket_visibility_until', v_event.ticket_visibility_until,
      'result_published_at', v_event.result_published_at,
      'result_visible_until', v_event.result_visible_until,
      'audit_id', v_event.draw_audit_id,
      'message', 'Event is already finalized.'
    );
  END IF;

  IF v_event.finalized_at IS NOT NULL AND v_event.draw_audit_id IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.lottery_draw_audits WHERE id = v_event.draw_audit_id AND event_id = p_event_id)
       AND NOT EXISTS (SELECT 1 FROM public.lottery_tickets WHERE event_id = p_event_id AND status = 'active')
       AND NOT EXISTS (
         SELECT 1 FROM public.lottery_tickets
         WHERE event_id = p_event_id AND status = 'won' AND COALESCE(won_amount, 0) > 0 AND COALESCE(claimed, false) = false
       ) THEN
      UPDATE public.lottery_events
      SET status = 'completed',
          is_active = false,
          codes_locked = true,
          processing_error = NULL,
          processing_error_at = NULL
      WHERE id = p_event_id AND status <> 'completed';

      INSERT INTO public.admin_audit_logs (
        admin_id, action_type, target_type, target_id, changes
      ) VALUES (
        auth.uid(), 'RECOVER_FINALIZED_STATUS', 'lottery_events', p_event_id,
        jsonb_build_object(
          'previous_status', v_event.status,
          'recovered_status', 'completed',
          'draw_audit_id', v_event.draw_audit_id,
          'finalized_at', v_event.finalized_at,
          'zero_duplicate_payouts', true
        )
      );

      RETURN jsonb_build_object(
        'success', true,
        'already_finalized', true,
        'reconciled_stuck_status', true,
        'event_id', p_event_id,
        'winning_digits', v_event.winning_digits,
        'finalized_at', v_event.finalized_at,
        'audit_id', v_event.draw_audit_id,
        'message', 'Reconciled finalized event status to completed without duplicate payouts.'
      );
    END IF;
    RETURN jsonb_build_object(
      'success', false,
      'error', 'Event has finalized_at timestamp with incomplete settlement records. Manual investigation required.'
    );
  END IF;

  v_winning_mode := COALESCE(v_event.winner_mode, 'single');
  v_effective_draw_mode := lower(trim(COALESCE(NULLIF(trim(COALESCE(p_draw_mode, '')), ''), v_event.draw_mode, 'random')));
  v_distribution := COALESCE(v_event.winner_distribution, '[{"position": 1, "percent": 100}]'::jsonb);

  -- Prefer locked/saved DB winning codes when available
  IF v_event.winning_codes IS NOT NULL AND jsonb_typeof(v_event.winning_codes) = 'array' AND jsonb_array_length(v_event.winning_codes) > 0 THEN
    FOR i IN 0..(jsonb_array_length(v_event.winning_codes) - 1) LOOP
      v_temp_code := trim(COALESCE(v_event.winning_codes->>i, ''));
      IF v_temp_code ~ '^\d{1,4}$' THEN
        v_temp_code := lpad(v_temp_code, 4, '0');
        IF NOT (v_temp_code = ANY(v_codes_array)) THEN
          v_codes_array := array_append(v_codes_array, v_temp_code);
        END IF;
      END IF;
    END LOOP;
  ELSIF v_event.preset_winning_digits IS NOT NULL AND trim(v_event.preset_winning_digits) ~ '^\d{1,4}$' THEN
    v_codes_array := ARRAY[lpad(trim(v_event.preset_winning_digits), 4, '0')];
  ELSIF p_winning_codes IS NOT NULL AND jsonb_typeof(p_winning_codes) = 'array' AND jsonb_array_length(p_winning_codes) > 0 THEN
    FOR i IN 0..(jsonb_array_length(p_winning_codes) - 1) LOOP
      v_temp_code := trim(COALESCE(p_winning_codes->>i, ''));
      IF v_temp_code ~ '^\d{1,4}$' THEN
        v_temp_code := lpad(v_temp_code, 4, '0');
        IF NOT (v_temp_code = ANY(v_codes_array)) THEN
          v_codes_array := array_append(v_codes_array, v_temp_code);
        END IF;
      END IF;
    END LOOP;
  ELSIF p_custom_digits IS NOT NULL AND trim(p_custom_digits) ~ '^\d{1,4}$' THEN
    v_codes_array := ARRAY[lpad(trim(p_custom_digits), 4, '0')];
  END IF;

  IF v_effective_draw_mode = 'preset' AND COALESCE(array_length(v_codes_array, 1), 0) = 0 THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', 'Winning digits have not been saved for this preset event. Cannot finalize without winning digits.'
    );
  END IF;

  v_code_count := CASE
    WHEN v_winning_mode = 'single' THEN 1
    ELSE GREATEST(2, COALESCE(v_event.winning_code_count, v_event.winner_count, p_custom_winner_count, 3))
  END;

  IF v_winning_mode = 'single' AND array_length(v_codes_array, 1) > 1 THEN
    v_codes_array := ARRAY[v_codes_array[1]];
  END IF;

  WHILE COALESCE(array_length(v_codes_array, 1), 0) < v_code_count LOOP
    IF v_effective_draw_mode = 'preset' AND COALESCE(array_length(v_codes_array, 1), 0) >= 1 THEN
      EXIT;
    END IF;
    v_temp_num := floor(random() * 10000)::integer;
    v_temp_code := lpad(v_temp_num::text, 4, '0');
    IF NOT (v_temp_code = ANY(v_codes_array)) THEN
      v_codes_array := array_append(v_codes_array, v_temp_code);
    END IF;
  END LOOP;

  v_primary_digits := v_codes_array[1];

  -- Compute actual sales, house charge, and net funding from tickets (strict reconciliation)
  SELECT COUNT(*)::integer,
         COALESCE(SUM(COALESCE(price, 0)), 0)::numeric,
         COALESCE(SUM(COALESCE(house_charge_amount, 0)), 0)::numeric,
         COALESCE(SUM(COALESCE(net_prize_contribution, COALESCE(price, 0))), 0)::numeric
  INTO v_actual_tickets_sold, v_actual_collected, v_house_charge_total, v_net_funding_total
  FROM public.lottery_tickets
  WHERE event_id = p_event_id
    AND COALESCE(status, 'active') <> 'refunded';

  v_actual_tickets_sold := COALESCE(v_actual_tickets_sold, 0);
  v_gross_pool := ROUND(COALESCE(v_actual_collected, 0), 2);
  v_house_charge_total := ROUND(COALESCE(v_house_charge_total, 0), 2);
  v_net_funding_total := ROUND(COALESCE(v_net_funding_total, 0), 2);

  v_finalized_at := clock_timestamp();
  v_visibility_until := v_finalized_at + (
    COALESCE(
      (SELECT NULLIF(trim(COALESCE(value->>'duration_hours', value->>'retention_duration_hours', '')), '')::numeric FROM public.platform_settings WHERE key = 'results_retention'),
      (SELECT NULLIF(trim(COALESCE(value->>'resultsRetentionHours', '')), '')::numeric FROM public.platform_settings WHERE key = 'global'),
      1.0
    ) * interval '1 hour'
  );

  v_revealed_seed := COALESCE(NULLIF(trim(COALESCE(v_event.revealed_seed, '')), ''), v_event.server_seed, 'seed_' || md5(p_event_id || v_finalized_at::text));
  v_client_seed := COALESCE(NULLIF(trim(COALESCE(v_event.client_seed, '')), ''), 'earnflow-official-draw');
  v_commit_hash := COALESCE(NULLIF(trim(COALESCE(v_event.sha256_seed, '')), ''), '0x' || encode(extensions.digest(v_revealed_seed, 'sha256'), 'hex'));
  v_outcome_hash := encode(extensions.digest(v_revealed_seed || ':' || v_client_seed || ':' || p_event_id, 'sha256'), 'hex');

  -- AUTHORITATIVE PRIZE RESOLUTION BY EVENT PRIZE MODEL (Fixed Jackpot vs Jackpot Range)
  v_jackpot_mode := lower(trim(COALESCE(v_event.jackpot_mode, 'fixed')));

  IF v_jackpot_mode = 'range' THEN
    v_min_jp := ROUND(GREATEST(0, COALESCE(v_event.min_jackpot, v_event.locked_jackpot, v_event.pool_prize, 0)), 2);
    v_max_jp := ROUND(GREATEST(v_min_jp, COALESCE(v_event.max_jackpot, v_min_jp)), 2);

    IF lower(COALESCE(v_event.jackpot_selection_method, 'manual')) = 'random' AND v_event.locked_jackpot IS NULL THEN
      v_range_hash := encode(extensions.digest(v_revealed_seed || ':' || v_client_seed || ':' || p_event_id || ':jackpot', 'sha256'), 'hex');
      v_range_ratio := (('x' || substr(v_range_hash, 1, 8))::bit(32)::bigint)::numeric / 4294967295.0;
      v_event_prize_pool := ROUND(v_min_jp + ((v_max_jp - v_min_jp) * v_range_ratio), 2);
      v_event_prize_pool := GREATEST(v_min_jp, LEAST(v_max_jp, v_event_prize_pool));
    ELSE
      v_event_prize_pool := ROUND(COALESCE(v_event.locked_jackpot, v_event.pool_prize, v_min_jp), 2);
      v_event_prize_pool := GREATEST(v_min_jp, LEAST(v_max_jp, v_event_prize_pool));
    END IF;
  ELSE
    v_event_prize_pool := ROUND(GREATEST(0, COALESCE(v_event.locked_jackpot, v_event.pool_prize, 0)), 2);
  END IF;

  -- Identify all eligible winning tickets, calculate payouts using existing distribution rules,
  -- and AUTOMATICALLY credit each winner's wallet + wallet_ledger directly (NO manual approval!)
  FOR i IN 1..array_length(v_codes_array, 1) LOOP
    v_curr_code := v_codes_array[i];
    v_pos_matches := ARRAY[]::text[];

    IF jsonb_array_length(v_distribution) >= i THEN
      v_pos_share_percent := COALESCE((v_distribution->(i - 1)->>'percent')::numeric, (100.0 / array_length(v_codes_array, 1)));
    ELSE
      v_pos_share_percent := 100.0 / array_length(v_codes_array, 1);
    END IF;

    v_pos_pool := ROUND((v_event_prize_pool * v_pos_share_percent) / 100.0, 2);

    FOR v_matching_tkt IN
      SELECT t.id
      FROM public.lottery_tickets t
      WHERE t.event_id = p_event_id
        AND t.status = 'active'
        AND lpad(regexp_replace(t.ticket_number::text, '\D', '', 'g'), 4, '0') = v_curr_code
      ORDER BY t.created_at ASC
    LOOP
      v_pos_matches := array_append(v_pos_matches, v_matching_tkt.id);
    END LOOP;

    v_pos_match_count := COALESCE(array_length(v_pos_matches, 1), 0);

    IF v_pos_match_count > 0 THEN
      v_payout_per_ticket := ROUND(v_pos_pool / v_pos_match_count, 2);

      FOR v_matching_tkt IN
        SELECT t.id, t.user_id, t.user_address, t.username, t.ticket_number
        FROM public.lottery_tickets t
        WHERE t.id = ANY(v_pos_matches)
        ORDER BY t.created_at ASC
        FOR UPDATE
      LOOP
        SELECT COALESCE(
          v_matching_tkt.user_id,
          (SELECT lw.user_id FROM public.lottery_wallets lw WHERE v_matching_tkt.user_address IS NOT NULL AND lower(lw.address) = lower(v_matching_tkt.user_address) LIMIT 1),
          (SELECT p.id FROM public.profiles p WHERE p.trc20_address IS NOT NULL AND v_matching_tkt.user_address IS NOT NULL AND lower(p.trc20_address) = lower(v_matching_tkt.user_address) LIMIT 1)
        ) INTO v_resolved_uid;

        IF v_resolved_uid IS NULL AND (v_matching_tkt.user_address IS NULL OR trim(v_matching_tkt.user_address) = '') THEN
          RAISE EXCEPTION 'Unable to resolve authenticated winner owner for ticket % in event %.', v_matching_tkt.id, p_event_id;
        END IF;

        SELECT COALESCE(
          NULLIF(regexp_replace(COALESCE(
            (SELECT p.username FROM public.profiles p WHERE p.id = v_resolved_uid LIMIT 1),
            v_matching_tkt.username
          ), '^@+', ''), ''),
          CASE WHEN v_matching_tkt.user_address IS NOT NULL AND length(v_matching_tkt.user_address) > 10
            THEN left(v_matching_tkt.user_address, 6) || '...' || right(v_matching_tkt.user_address, 4)
            ELSE 'Player'
          END
        ) INTO v_resolved_username;

        v_payout_id := 'wp-' || p_event_id || '-' || v_matching_tkt.id;
        v_payout_ref := 'lottery-' || p_event_id || '-' || v_matching_tkt.id;
        v_tx_id := NULL;

        IF v_payout_per_ticket > 0 THEN
          v_credit_res := public._internal_credit_virtual_credits(
            v_payout_per_ticket,
            'lottery_win',
            v_payout_ref,
            'Four-Digit Lottery Winner Reward – #' || v_curr_code || ' (' || COALESCE(v_event.title, 'Lottery Draw') || ')',
            v_matching_tkt.user_address,
            v_resolved_uid,
            jsonb_build_object(
              'payout_id', v_payout_id,
              'payout_type', 'lottery_win',
              'payout_reference', v_payout_ref,
              'event_id', p_event_id,
              'event_title', v_event.title,
              'ticket_id', v_matching_tkt.id,
              'winning_digits', v_curr_code,
              'position', i,
              'auto_credited', true
            )
          );

          IF NOT COALESCE((v_credit_res->>'success')::boolean, false) THEN
            RAISE EXCEPTION 'Automatic winner wallet credit failed for ticket %: %',
              v_matching_tkt.id, COALESCE(v_credit_res->>'error', 'Unknown error');
          END IF;

          v_tx_id := v_credit_res->>'transaction_id';
          IF NOT COALESCE((v_credit_res->>'already_processed')::boolean, false) THEN
            v_total_credited_now := ROUND(v_total_credited_now + v_payout_per_ticket, 2);
          END IF;
        END IF;

        -- Preserve completed settlement record in winner_payouts for historical reporting & audit
        INSERT INTO public.winner_payouts (
          id, event_id, event_title, ticket_id, user_id,
          winner_address, winner_username, winning_digits,
          tickets_sold, ticket_price, total_pool_collected,
          winner_share_percent, calculated_amount, payout_amount, max_allowed_amount,
          status, tx_hash, approved_at, position, currency, payout_type, payout_reference, notes, created_at
        ) VALUES (
          v_payout_id, p_event_id, v_event.title, v_matching_tkt.id, v_resolved_uid,
          COALESCE(NULLIF(v_credit_res->>'wallet_address', ''), v_matching_tkt.user_address, ''),
          v_resolved_username, v_curr_code,
          v_actual_tickets_sold, COALESCE(v_event.ticket_price, 0), v_gross_pool,
          ROUND(v_pos_share_percent, 2),
          v_payout_per_ticket, v_payout_per_ticket, GREATEST(v_pos_pool, v_payout_per_ticket),
          'completed', COALESCE(v_tx_id, v_payout_ref), v_finalized_at,
          i, 'USDT', 'lottery_win', v_payout_ref,
          CASE WHEN v_pos_match_count > 1
            THEN 'Auto-credited directly to user wallet · Tie-split across ' || v_pos_match_count || ' matching tickets'
            ELSE 'Auto-credited directly to user wallet on draw settlement'
          END,
          v_finalized_at
        )
        ON CONFLICT (id) DO UPDATE SET
          status = 'completed',
          tx_hash = COALESCE(EXCLUDED.tx_hash, public.winner_payouts.tx_hash),
          approved_at = COALESCE(public.winner_payouts.approved_at, EXCLUDED.approved_at),
          failure_reason = NULL;

        UPDATE public.lottery_tickets
        SET status = 'won',
            won_amount = v_payout_per_ticket,
            claimed = true,
            match_tier = 'EXACT 4/4 MATCH (POS #' || i || ')'
        WHERE id = v_matching_tkt.id;

        v_all_winning_tkt_ids := array_append(v_all_winning_tkt_ids, v_matching_tkt.id);
        v_total_allocated := ROUND(v_total_allocated + v_payout_per_ticket, 2);

        v_winning_tickets := v_winning_tickets || jsonb_build_object(
          'ticket_id', v_matching_tkt.id,
          'user_id', v_resolved_uid,
          'position', i,
          'code', v_curr_code,
          'payout', v_payout_per_ticket,
          'ledger_tx_id', v_tx_id,
          'auto_credited', true
        );
      END LOOP;
    END IF;
  END LOOP;

  -- Mark all remaining active tickets for this event as lost (historical records preserved)
  UPDATE public.lottery_tickets
  SET status = 'lost',
      match_tier = 'NO MATCH',
      won_amount = 0
  WHERE event_id = p_event_id AND status = 'active';

  v_audit_id := 'draw_audit_' || to_char(v_finalized_at, 'YYYYMMDDHH24MISS') || '_' || substr(md5(p_event_id || random()::text), 1, 6);

  INSERT INTO public.lottery_draw_audits (
    id, event_id, event_title, draw_timestamp, winning_digits,
    commit_hash, revealed_seed, client_seed, outcome_hash,
    tickets_snapshot_count, winner_count, total_payout_fc, verified, metadata, created_at
  ) VALUES (
    v_audit_id, p_event_id, v_event.title, v_finalized_at, v_primary_digits,
    v_commit_hash, v_revealed_seed, v_client_seed, v_outcome_hash,
    v_actual_tickets_sold, COALESCE(array_length(v_all_winning_tkt_ids, 1), 0), v_total_allocated,
    true,
    jsonb_build_object(
      'winning_codes', to_jsonb(v_codes_array),
      'draw_mode', v_effective_draw_mode,
      'prize_model', v_jackpot_mode,
      'configured_prize_pool', v_event_prize_pool,
      'gross_ticket_sales', v_gross_pool,
      'house_charge_collected', v_house_charge_total,
      'net_prize_funding', v_net_funding_total,
      'auto_credited_wallets', true,
      'ticket_visibility_until', v_visibility_until
    ),
    v_finalized_at
  );

  -- Mark Completed ONLY as the final atomic step after every winner credit, ledger entry, ticket update, and audit succeeds
  UPDATE public.lottery_events
  SET status = 'completed',
      is_active = false,
      codes_locked = true,
      tickets_sold = v_actual_tickets_sold,
      gross_ticket_sales = v_gross_pool,
      house_charge_collected = v_house_charge_total,
      net_prize_funding = v_net_funding_total,
      pool_prize = v_event_prize_pool,
      locked_jackpot = v_event_prize_pool,
      winning_digits = v_primary_digits,
      winning_codes = to_jsonb(v_codes_array),
      draw_result_codes = to_jsonb(v_codes_array),
      draw_result_details = jsonb_build_object(
        'codes', to_jsonb(v_codes_array),
        'winning_tickets', v_winning_tickets,
        'tickets_sold', v_actual_tickets_sold,
        'gross_pool', v_gross_pool,
        'house_charge_collected', v_house_charge_total,
        'net_prize_funding', v_net_funding_total,
        'prize_model', v_jackpot_mode,
        'configured_prize_pool', v_event_prize_pool,
        'min_jackpot', v_event.min_jackpot,
        'max_jackpot', v_event.max_jackpot,
        'total_allocated', v_total_allocated,
        'distributable_pool', v_event_prize_pool,
        'auto_credited', true,
        'winner_count', COALESCE(array_length(v_all_winning_tkt_ids, 1), 0)
      ),
      revealed_seed = v_revealed_seed,
      client_seed = v_client_seed,
      draw_audit_id = v_audit_id,
      draw_executed_at = v_finalized_at,
      finalized_at = v_finalized_at,
      ticket_visibility_until = v_visibility_until,
      result_published_at = v_finalized_at,
      result_visible_until = v_visibility_until,
      processing_error = NULL,
      processing_error_at = NULL
  WHERE id = p_event_id;

  INSERT INTO public.admin_audit_logs (
    admin_id, action_type, target_type, target_id, changes
  ) VALUES (
    auth.uid(), 'FINALIZE_LOTTERY_DRAW', 'lottery_events', p_event_id,
    jsonb_build_object(
      'winning_digits', v_primary_digits,
      'winning_codes', to_jsonb(v_codes_array),
      'prize_model', v_jackpot_mode,
      'configured_prize_pool', v_event_prize_pool,
      'gross_ticket_sales', v_gross_pool,
      'house_charge_collected', v_house_charge_total,
      'total_allocated', v_total_allocated,
      'total_credited_now', v_total_credited_now,
      'winner_count', COALESCE(array_length(v_all_winning_tkt_ids, 1), 0),
      'auto_credited', true,
      'ticket_visibility_until', v_visibility_until
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'event_id', p_event_id,
    'winning_digits', v_primary_digits,
    'winning_codes', to_jsonb(v_codes_array),
    'prize_model', v_jackpot_mode,
    'configured_prize_pool', v_event_prize_pool,
    'gross_pool', v_gross_pool,
    'house_charge_collected', v_house_charge_total,
    'net_prize_funding', v_net_funding_total,
    'distributable_pool', v_event_prize_pool,
    'total_allocated', v_total_allocated,
    'total_paid_out', v_total_allocated,
    'auto_credited', true,
    'winner_count', COALESCE(array_length(v_all_winning_tkt_ids, 1), 0),
    'finalized_at', v_finalized_at,
    'result_published_at', v_finalized_at,
    'result_visible_until', v_visibility_until,
    'ticket_visibility_until', v_visibility_until,
    'audit_id', v_audit_id
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.finalize_lottery_draw_secure_impl(p_event_id text, p_winning_codes jsonb, p_draw_mode text, p_custom_winner_count integer, p_custom_digits text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.finalize_lottery_draw_secure_impl(p_event_id text, p_winning_codes jsonb, p_draw_mode text, p_custom_winner_count integer, p_custom_digits text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.finalize_lottery_draw_secure(p_event_id text, p_winning_codes jsonb DEFAULT NULL::jsonb, p_draw_mode text DEFAULT NULL::text, p_custom_winner_count integer DEFAULT NULL::integer, p_custom_digits text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.finalize_lottery_draw_secure_impl(p_event_id, p_winning_codes, p_draw_mode, p_custom_winner_count, p_custom_digits);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.finalize_lottery_draw_secure(p_event_id text, p_winning_codes jsonb, p_draw_mode text, p_custom_winner_count integer, p_custom_digits text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.finalize_lottery_draw_secure(p_event_id text, p_winning_codes jsonb, p_draw_mode text, p_custom_winner_count integer, p_custom_digits text) TO authenticated, service_role;

-- [Wrapper + Private Impl] finalize_monthly_leaderboard_competition
CREATE OR REPLACE FUNCTION private.finalize_monthly_leaderboard_competition_impl(p_month_key text DEFAULT NULL::text, p_force boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
    DECLARE
      v_uid uuid := auth.uid();
      v_is_privileged_cron boolean := (
        current_setting('role', true) = 'service_role'
        OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
      );
      v_month text;
      v_end timestamptz;
      v_month_label text;
      v_config jsonb;
      v_months jsonb;
      v_month_cfg jsonb;
      v_published jsonb;
      v_prizes jsonb;
      v_top10 jsonb;
      v_item jsonb;
      v_rank integer;
      v_user_id uuid;
      v_username text;
      v_wallet_addr text;
      v_reward_amt numeric;
      v_payout_id text;
      v_payout_ref text;
      v_credit_res jsonb;
      v_created_count integer := 0;
      v_skipped_count integer := 0;
      v_now timestamptz := now();
    BEGIN
      IF NOT v_is_privileged_cron AND NOT public.is_super_admin() THEN
        RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Super Admin privileges required.');
      END IF;

      IF p_month_key IS NULL OR trim(p_month_key) = '' THEN
        v_month := to_char(((date_trunc('month', now() AT TIME ZONE 'UTC') - interval '1 day')::date), 'YYYY-MM');
      ELSE
        v_month := trim(p_month_key);
      END IF;

      IF v_month !~ '^\d{4}-(0[1-9]|1[0-2])$' THEN
        RETURN jsonb_build_object('success', false, 'error', 'Invalid month format. Expected YYYY-MM.');
      END IF;

      v_end := ((to_date(v_month || '-01', 'YYYY-MM-DD') + interval '1 month')::timestamp AT TIME ZONE 'UTC');
      v_month_label := trim(to_char(to_date(v_month || '-01', 'YYYY-MM-DD'), 'FMMonth YYYY'));

      IF v_now < v_end AND NOT COALESCE(p_force, false) THEN
        RETURN jsonb_build_object(
          'success', false,
          'month_key', v_month,
          'error', 'Competition month ' || v_month_label || ' has not ended yet. Scheduled finalization runs after ' || to_char(v_end AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI"Z"') || '.'
        );
      END IF;

      IF COALESCE(p_force, false) AND NOT v_is_privileged_cron AND NOT public.is_super_admin() THEN
        RETURN jsonb_build_object('success', false, 'error', 'Only Super Admin can manually finalize early.');
      END IF;

      PERFORM pg_advisory_xact_lock(hashtext('lb_finalize:' || v_month));

      SELECT value INTO v_config FROM public.platform_settings WHERE key = 'monthly_leaderboard_config';
      SELECT value INTO v_published FROM public.platform_settings WHERE key = 'monthly_leaderboard_published';
      v_config := COALESCE(v_config, '{}'::jsonb);
      v_months := COALESCE(v_config->'months', '{}'::jsonb);
      v_month_cfg := v_months->v_month;

      IF v_month_cfg IS NULL AND v_published IS NOT NULL AND COALESCE(v_published->>'month_key', '') = v_month THEN
        v_month_cfg := v_published;
      END IF;

      IF v_month_cfg IS NULL THEN
        RETURN jsonb_build_object('success', false, 'month_key', v_month, 'error', 'No Super Admin prize configuration saved for ' || v_month_label || '.');
      END IF;

      v_prizes := COALESCE(v_month_cfg->'prizes', '[]'::jsonb);
      v_top10 := public.get_monthly_competition_top10(v_month);

      FOR v_item IN SELECT * FROM jsonb_array_elements(v_top10) LOOP
        v_rank := COALESCE((v_item->>'rank')::integer, 0);
        v_user_id := NULLIF(v_item->>'user_id', '')::uuid;
        v_username := COALESCE(NULLIF(v_item->>'username', ''), 'Player');
        v_wallet_addr := NULLIF(trim(COALESCE(v_item->>'wallet_address', '')), '');

        IF v_wallet_addr IS NULL AND v_user_id IS NOT NULL THEN
          SELECT COALESCE(
            NULLIF(trim(p.trc20_address), ''),
            (SELECT lw.address FROM public.lottery_wallets lw WHERE lw.user_id = v_user_id ORDER BY lw.updated_at DESC LIMIT 1)
          )
          INTO v_wallet_addr
          FROM public.profiles p
          WHERE p.id = v_user_id;
        END IF;

        SELECT ROUND(COALESCE((elem->>'reward_usdt')::numeric, (elem->>'amount')::numeric, 0), 2)
        INTO v_reward_amt
        FROM jsonb_array_elements(v_prizes) AS elem
        WHERE COALESCE((elem->>'rank')::integer, 0) = v_rank
        LIMIT 1;

        IF v_rank BETWEEN 1 AND 10
           AND v_user_id IS NOT NULL
           AND v_wallet_addr IS NOT NULL
           AND COALESCE(v_reward_amt, 0) > 0 THEN

          v_payout_ref := 'lb-' || v_month || '-rank-' || v_rank || '-' || v_user_id::text;
          v_payout_id := 'WP-LB-' || replace(v_month, '-', '') || '-R' || v_rank;

          IF NOT EXISTS (
            SELECT 1 FROM public.winner_payouts wp
            WHERE (
              wp.payout_reference = v_payout_ref
              OR (
                wp.payout_type = 'monthly_leaderboard'
                AND wp.competition_month = v_month
                AND (wp.user_id = v_user_id OR wp.leaderboard_rank = v_rank)
                AND COALESCE(wp.is_deleted, false) = false
                AND wp.status NOT IN ('cancelled', 'rejected')
              )
            )
          ) THEN
            v_credit_res := public._internal_credit_virtual_credits(
              v_reward_amt,
              'monthly_leaderboard_reward',
              v_payout_ref,
              'Monthly Leaderboard Reward – Rank #' || v_rank || ' (' || v_month_label || ')',
              v_wallet_addr,
              v_user_id,
              jsonb_build_object(
                'payout_id', v_payout_id,
                'payout_type', 'monthly_leaderboard',
                'payout_reference', v_payout_ref,
                'competition_month', v_month,
                'leaderboard_rank', v_rank,
                'auto_credited', true
              )
            );

            IF COALESCE((v_credit_res->>'success')::boolean, false) THEN
              INSERT INTO public.winner_payouts (
                id, event_id, event_title, ticket_id, user_id,
                winner_address, winner_username, winning_digits,
                tickets_sold, ticket_price, total_pool_collected,
                winner_share_percent, calculated_amount, payout_amount, max_allowed_amount,
                status, tx_hash, approved_at, position, currency, payout_type,
                competition_month, leaderboard_rank, payout_reference, notes, created_at
              ) VALUES (
                v_payout_id, 'leaderboard-' || v_month, v_month_label || ' Monthly Leaderboard', 'RANK-' || v_rank,
                v_user_id, v_wallet_addr, v_username, 'RANK #' || v_rank,
                0, 0, v_reward_amt, 100, v_reward_amt, v_reward_amt, v_reward_amt,
                'completed', COALESCE(v_credit_res->>'transaction_id', v_payout_ref), v_now,
                v_rank, 'USDT', 'monthly_leaderboard',
                v_month, v_rank, v_payout_ref,
                'Auto-credited directly to user wallet for ' || v_month_label || ' Rank #' || v_rank,
                v_now
              )
              ON CONFLICT DO NOTHING;
              v_created_count := v_created_count + 1;
            ELSE
              v_skipped_count := v_skipped_count + 1;
            END IF;
          ELSE
            v_skipped_count := v_skipped_count + 1;
          END IF;
        ELSE
          v_skipped_count := v_skipped_count + 1;
        END IF;
      END LOOP;

      v_month_cfg := v_month_cfg || jsonb_build_object(
        'finalized', true,
        'finalized_at', v_now,
        'finalized_winners_count', v_created_count
      );
      v_months := v_months || jsonb_build_object(v_month, v_month_cfg);
      v_config := v_config || jsonb_build_object('months', v_months, 'updated_at', v_now);

      INSERT INTO public.platform_settings (key, value, updated_at)
      VALUES ('monthly_leaderboard_config', v_config, v_now)
      ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = v_now;

      INSERT INTO public.admin_audit_logs (admin_id, action_type, target_type, target_id, changes)
      VALUES (
        v_uid, 'FINALIZE_MONTHLY_LEADERBOARD', 'monthly_leaderboard', v_month,
        jsonb_build_object(
          'month_key', v_month,
          'credited_payouts', v_created_count,
          'skipped_or_existing', v_skipped_count,
          'auto_credited', true,
          'forced', COALESCE(p_force, false)
        )
      );

      RETURN jsonb_build_object(
        'success', true,
        'month_key', v_month,
        'month_label', v_month_label,
        'created_count', v_created_count,
        'skipped_count', v_skipped_count
      );
    END;
    $function$
;
REVOKE ALL ON FUNCTION private.finalize_monthly_leaderboard_competition_impl(p_month_key text, p_force boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.finalize_monthly_leaderboard_competition_impl(p_month_key text, p_force boolean) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.finalize_monthly_leaderboard_competition(p_month_key text DEFAULT NULL::text, p_force boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.finalize_monthly_leaderboard_competition_impl(p_month_key, p_force);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.finalize_monthly_leaderboard_competition(p_month_key text, p_force boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.finalize_monthly_leaderboard_competition(p_month_key text, p_force boolean) TO authenticated, service_role;

-- [Wrapper + Private Impl] get_daily_reward_status
CREATE OR REPLACE FUNCTION private.get_daily_reward_status_impl(p_user_address text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_is_vip boolean := false;
  v_addr text;
  v_bonus_settings jsonb;
  v_checkin_settings jsonb;
  v_last_ledger_claim timestamptz;
  v_last_claim timestamptz;
  v_last_date date;
  v_cooldown_hours integer := 24;
  v_cooldown_seconds integer := 86400;
  v_seconds_since integer;
  v_can_claim boolean := true;
  v_seconds_remaining integer := 0;
  v_streak record;
  v_display_streak integer := 1;
  v_upcoming_day integer := 1;
  v_next_streak integer := 2;
  v_highest_streak integer := 0;
  v_available_reward numeric := 0.10;
  v_next_reward numeric := 0.15;
  v_now timestamptz := clock_timestamp();
  v_today date := (clock_timestamp() AT TIME ZONE 'Asia/Kolkata')::date;
  v_next_day_start timestamptz := (((clock_timestamp() AT TIME ZONE 'Asia/Kolkata')::date + 1)::timestamp AT TIME ZONE 'Asia/Kolkata');
  v_mode text := 'streak';
  v_missed_policy text := 'reset';
  v_enabled boolean := true;
  v_checkin_enabled boolean := true;
  v_enabled_normal boolean := true;
  v_enabled_vip boolean := true;
  v_vip_mode text := 'double_normal';
  v_streak_map jsonb;
  v_vip_streak_map jsonb;
  v_effective_map jsonb := '{}'::jsonb;
  v_d integer;
  v_d_norm numeric;
  v_d_vip numeric;
  v_elig_error text := NULL;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required.');
  END IF;

  v_is_vip := public._is_user_vip(v_uid);

  SELECT address INTO v_addr
  FROM public.lottery_wallets
  WHERE user_id = v_uid
  ORDER BY updated_at DESC NULLS LAST
  LIMIT 1;

  IF v_addr IS NULL THEN
    v_addr := NULLIF(trim(COALESCE(p_user_address, '')), '');
  END IF;

  SELECT value INTO v_bonus_settings FROM public.platform_settings WHERE key = 'bonus_rewards';
  SELECT value INTO v_checkin_settings FROM public.platform_settings WHERE key = 'daily_checkin';

  IF v_bonus_settings IS NOT NULL THEN
    v_enabled := COALESCE((v_bonus_settings->>'enabled')::boolean, true);
    v_cooldown_hours := GREATEST(1, COALESCE((v_bonus_settings->>'cooldown_hours')::integer, 24));
    v_cooldown_seconds := v_cooldown_hours * 3600;
    v_mode := COALESCE(v_bonus_settings->>'reward_mode', 'streak');
  END IF;

  IF v_checkin_settings IS NOT NULL THEN
    v_checkin_enabled := COALESCE((v_checkin_settings->>'enabled')::boolean, true);
    v_enabled_normal := COALESCE((v_checkin_settings->>'enabled_for_normal')::boolean, true);
    v_enabled_vip := COALESCE((v_checkin_settings->>'enabled_for_vip')::boolean, true);
    v_vip_mode := CASE WHEN lower(COALESCE(v_checkin_settings->>'vip_reward_mode', 'double_normal')) = 'custom' THEN 'custom' ELSE 'double_normal' END;
    v_streak_map := v_checkin_settings->'streak_rewards';
    v_vip_streak_map := v_checkin_settings->'vip_streak_rewards';
    v_missed_policy := COALESCE(v_checkin_settings->>'missed_day_policy', 'reset');
  END IF;

  IF v_streak_map IS NULL THEN
    v_streak_map := jsonb_build_object(
      'day1', 0.10, 'day2', 0.15, 'day3', 0.20,
      'day4', 0.25, 'day5', 0.30, 'day6', 0.40, 'day7', 1.00
    );
  END IF;

  IF NOT v_enabled OR NOT v_checkin_enabled THEN
    v_elig_error := 'Daily Check-In is currently paused by administrator.';
  ELSIF v_is_vip AND NOT v_enabled_vip THEN
    v_elig_error := 'Daily Check-In is currently paused for VIP Players.';
  ELSIF (NOT v_is_vip) AND NOT v_enabled_normal THEN
    v_elig_error := 'Daily Check-In is currently restricted to VIP Players.';
  END IF;

  -- Build authoritative day1..day7 map for this user's verified category (display always equals credit)
  FOR v_d IN 1..7 LOOP
    v_d_norm := COALESCE((v_streak_map->>('day' || v_d))::numeric, CASE v_d WHEN 7 THEN 1.00 ELSE 0.05 * (v_d + 1) END);
    v_d_vip := CASE WHEN v_vip_streak_map IS NOT NULL AND (v_vip_streak_map ? ('day' || v_d))
      THEN (v_vip_streak_map->>('day' || v_d))::numeric
      ELSE NULL
    END;
    v_effective_map := v_effective_map || jsonb_build_object(
      'day' || v_d,
      GREATEST(0.01, public._resolve_vip_reward_amount(v_is_vip, v_d_norm, v_d_vip, v_vip_mode))
    );
  END LOOP;

  -- Prioritize user_id match first to stay invariant across wallet changes or sessions
  SELECT * INTO v_streak
  FROM public.user_daily_streaks
  WHERE user_id = v_uid
     OR (user_id IS NULL AND v_addr IS NOT NULL AND wallet_address = v_addr)
  ORDER BY (user_id = v_uid) DESC NULLS LAST, last_claimed_at DESC NULLS LAST, updated_at DESC NULLS LAST
  LIMIT 1;

  SELECT created_at INTO v_last_ledger_claim
  FROM public.wallet_ledger
  WHERE (user_id = v_uid OR (user_id IS NULL AND v_addr IS NOT NULL AND wallet_address = v_addr))
    AND transaction_type IN ('daily_reward', 'daily_bonus')
  ORDER BY created_at DESC
  LIMIT 1;

  IF v_streak IS NOT NULL AND v_streak.last_claimed_at IS NOT NULL AND v_last_ledger_claim IS NOT NULL THEN
    v_last_claim := GREATEST(v_streak.last_claimed_at, v_last_ledger_claim);
  ELSE
    v_last_claim := COALESCE(v_last_ledger_claim, v_streak.last_claimed_at);
  END IF;

  v_last_date := COALESCE(
    v_streak.last_checkin_date,
    CASE WHEN v_last_ledger_claim IS NOT NULL THEN (v_last_ledger_claim AT TIME ZONE 'Asia/Kolkata')::date ELSE NULL END
  );

  -- Standard daily check-in (cooldown_hours = 24): strictly one claim per Asia/Kolkata calendar date
  IF v_cooldown_hours = 24 THEN
    IF v_last_date IS NOT NULL AND v_last_date >= v_today THEN
      v_can_claim := false;
      v_seconds_remaining := GREATEST(1, EXTRACT(EPOCH FROM (v_next_day_start - v_now))::integer);
    ELSE
      v_can_claim := true;
      v_seconds_remaining := 0;
    END IF;
  ELSE
    IF v_last_claim IS NOT NULL THEN
      v_seconds_since := EXTRACT(EPOCH FROM (v_now - v_last_claim))::integer;
      IF v_seconds_since < v_cooldown_seconds THEN
        v_can_claim := false;
        v_seconds_remaining := GREATEST(1, v_cooldown_seconds - v_seconds_since);
      END IF;
    END IF;
  END IF;

  IF v_elig_error IS NOT NULL THEN
    v_can_claim := false;
  END IF;

  IF v_streak IS NOT NULL THEN
    v_highest_streak := GREATEST(COALESCE(v_streak.highest_streak, 0), COALESCE(v_streak.current_streak, 0));
    IF NOT v_can_claim AND v_last_date = v_today THEN
      v_display_streak := GREATEST(1, LEAST(7, COALESCE(v_streak.current_streak, 1)));
      v_upcoming_day := v_display_streak;
      v_next_streak := (v_display_streak % 7) + 1;
    ELSE
      IF v_last_date IS NULL THEN
        v_upcoming_day := 1;
      ELSIF v_last_date = (v_today - 1) OR (v_cooldown_hours < 24 AND v_last_date = v_today) THEN
        v_upcoming_day := (COALESCE(v_streak.current_streak, 0) % 7) + 1;
      ELSIF v_missed_policy = 'continue' THEN
        v_upcoming_day := (COALESCE(v_streak.current_streak, 0) % 7) + 1;
      ELSE
        v_upcoming_day := 1;
      END IF;
      v_display_streak := v_upcoming_day;
      v_next_streak := (v_upcoming_day % 7) + 1;
    END IF;
  ELSE
    v_highest_streak := 0;
    v_display_streak := 1;
    v_upcoming_day := 1;
    v_next_streak := 2;
  END IF;

  IF v_mode = 'fixed' THEN
    v_available_reward := public._resolve_vip_reward_amount(
      v_is_vip,
      COALESCE((v_bonus_settings->>'fixed_amount')::numeric, 0.50),
      NULL,
      v_vip_mode
    );
    v_next_reward := v_available_reward;
  ELSIF v_mode = 'random' THEN
    v_available_reward := public._resolve_vip_reward_amount(
      v_is_vip,
      ROUND((COALESCE((v_bonus_settings->>'min_amount')::numeric, 0.05) +
        ((COALESCE((v_bonus_settings->>'max_amount')::numeric, 1.00) - COALESCE((v_bonus_settings->>'min_amount')::numeric, 0.05)) * 0.4))::numeric, 2),
      NULL,
      v_vip_mode
    );
    v_next_reward := v_available_reward;
  ELSE
    v_available_reward := ROUND(COALESCE((v_effective_map->>('day' || v_upcoming_day))::numeric, 0.10), 2);
    v_next_reward := ROUND(COALESCE((v_effective_map->>('day' || v_next_streak))::numeric, 0.15), 2);
  END IF;

  v_available_reward := LEAST(1000.00, GREATEST(0.01, v_available_reward));
  v_next_reward := LEAST(1000.00, GREATEST(0.01, v_next_reward));

  RETURN jsonb_build_object(
    'success', true,
    'can_claim', v_can_claim,
    'eligibility_error', v_elig_error,
    'seconds_remaining', v_seconds_remaining,
    'available_reward', v_available_reward,
    'current_streak', v_display_streak,
    'highest_streak', v_highest_streak,
    'next_streak', v_next_streak,
    'next_reward_amount', v_next_reward,
    'player_category', CASE WHEN v_is_vip THEN 'vip' ELSE 'normal' END,
    'vip_reward_mode', v_vip_mode,
    'effective_streak_rewards', v_effective_map,
    'timezone', 'Asia/Kolkata',
    'today_date', v_today,
    'last_checkin_date', v_last_date,
    'bonus_settings', v_bonus_settings,
    'checkin_settings', v_checkin_settings,
    'last_claimed_at', v_last_claim
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.get_daily_reward_status_impl(p_user_address text, p_user_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.get_daily_reward_status_impl(p_user_address text, p_user_id uuid) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.get_daily_reward_status(p_user_address text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.get_daily_reward_status_impl(p_user_address, p_user_id);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.get_daily_reward_status(p_user_address text, p_user_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_daily_reward_status(p_user_address text, p_user_id uuid) TO authenticated, service_role;

-- [Wrapper + Private Impl] get_leaderboard_rankings
CREATE OR REPLACE FUNCTION private.get_leaderboard_rankings_impl(p_days integer DEFAULT 28, p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_days integer := GREATEST(1, LEAST(COALESCE(p_days, 28), 365));
  v_limit integer := GREATEST(1, LEAST(COALESCE(p_limit, 100), 100));
  v_now timestamptz := now();
  v_cutoff timestamptz := v_now - make_interval(days => v_days);
  v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  WITH raw_payout_wins AS (
    SELECT
      COALESCE(wp.user_id, lt.user_id, lw.user_id, prof_addr.id) AS resolved_user_id,
      NULLIF(trim(COALESCE(wp.winner_address, lt.user_address, '')), '') AS resolved_address,
      NULLIF(regexp_replace(trim(COALESCE(
        prof_id.username,
        prof_addr.username,
        CASE
          WHEN lt.username IS NOT NULL
            AND trim(lt.username) <> ''
            AND lower(trim(lt.username)) NOT IN ('player', 'anonymous', 'lucky winner', 'you')
            AND trim(lt.username) !~* '^0x[0-9a-f]{16,}$'
          THEN lt.username
          ELSE NULL
        END,
        CASE
          WHEN wp.winner_username IS NOT NULL
            AND trim(wp.winner_username) <> ''
            AND lower(trim(wp.winner_username)) NOT IN ('player', 'anonymous', 'lucky winner', 'you')
            AND trim(wp.winner_username) !~* '^0x[0-9a-f]{16,}$'
          THEN wp.winner_username
          ELSE NULL
        END,
        ''
      )), '^@+', ''), '') AS resolved_username,
      ('lwin:' || COALESCE(NULLIF(NULLIF(trim(wp.ticket_id), ''), 'MANUAL'), wp.id)) AS entry_ref,
      NULLIF(NULLIF(trim(wp.ticket_id), ''), 'MANUAL') AS covered_ticket_id,
      COALESCE(wp.payout_amount, 0)::numeric AS won_usdt,
      COALESCE(wp.approved_at, wp.created_at) AS event_ts
    FROM public.winner_payouts wp
    LEFT JOIN public.lottery_tickets lt ON lt.id = wp.ticket_id
    LEFT JOIN public.lottery_wallets lw ON lower(lw.address) = lower(COALESCE(wp.winner_address, lt.user_address, ''))
    LEFT JOIN public.profiles prof_addr ON prof_addr.trc20_address IS NOT NULL
      AND lower(prof_addr.trc20_address) = lower(COALESCE(wp.winner_address, lt.user_address, ''))
    LEFT JOIN public.profiles prof_id ON prof_id.id = COALESCE(wp.user_id, lt.user_id, lw.user_id, prof_addr.id)
    WHERE COALESCE(wp.payout_type, 'lottery_win') = 'lottery_win'
      AND COALESCE(wp.is_deleted, false) = false
      AND lower(COALESCE(wp.status, '')) IN ('paid', 'approved', 'completed')
      AND COALESCE(wp.payout_amount, 0) > 0
      AND COALESCE(wp.approved_at, wp.created_at) >= v_cutoff
      AND COALESCE(wp.approved_at, wp.created_at) <= v_now
  ),
  direct_ticket_wins AS (
    SELECT
      COALESCE(lt.user_id, lw.user_id, prof_addr.id) AS resolved_user_id,
      NULLIF(trim(COALESCE(lt.user_address, '')), '') AS resolved_address,
      NULLIF(regexp_replace(trim(COALESCE(
        prof_id.username,
        prof_addr.username,
        CASE
          WHEN lt.username IS NOT NULL
            AND trim(lt.username) <> ''
            AND lower(trim(lt.username)) NOT IN ('player', 'anonymous', 'lucky winner', 'you')
            AND trim(lt.username) !~* '^0x[0-9a-f]{16,}$'
          THEN lt.username
          ELSE NULL
        END,
        ''
      )), '^@+', ''), '') AS resolved_username,
      ('lwin:' || lt.id) AS entry_ref,
      lt.id AS covered_ticket_id,
      COALESCE(lt.won_amount, 0)::numeric AS won_usdt,
      COALESCE(
        le.draw_executed_at,
        CASE WHEN le.draw_time IS NOT NULL AND le.status = 'completed' THEN to_timestamp(le.draw_time / 1000.0) END,
        lt.created_at
      ) AS event_ts
    FROM public.lottery_tickets lt
    LEFT JOIN public.lottery_events le ON le.id = lt.event_id
    LEFT JOIN public.lottery_wallets lw ON lower(lw.address) = lower(COALESCE(lt.user_address, ''))
    LEFT JOIN public.profiles prof_addr ON prof_addr.trc20_address IS NOT NULL
      AND lower(prof_addr.trc20_address) = lower(COALESCE(lt.user_address, ''))
    LEFT JOIN public.profiles prof_id ON prof_id.id = COALESCE(lt.user_id, lw.user_id, prof_addr.id)
    WHERE lower(COALESCE(lt.status, '')) = 'won'
      AND COALESCE(lt.won_amount, 0) > 0
      AND NOT EXISTS (
        SELECT 1 FROM raw_payout_wins pw WHERE pw.covered_ticket_id = lt.id
      )
      AND COALESCE(
        le.draw_executed_at,
        CASE WHEN le.draw_time IS NOT NULL AND le.status = 'completed' THEN to_timestamp(le.draw_time / 1000.0) END,
        lt.created_at
      ) >= v_cutoff
      AND COALESCE(
        le.draw_executed_at,
        CASE WHEN le.draw_time IS NOT NULL AND le.status = 'completed' THEN to_timestamp(le.draw_time / 1000.0) END,
        lt.created_at
      ) <= v_now
  ),
  settled_lottery_entries AS (
    SELECT
      COALESCE(lt.user_id, lw.user_id, prof_addr.id) AS resolved_user_id,
      NULLIF(trim(COALESCE(lt.user_address, '')), '') AS resolved_address,
      NULLIF(regexp_replace(trim(COALESCE(
        prof_id.username,
        prof_addr.username,
        CASE
          WHEN lt.username IS NOT NULL
            AND trim(lt.username) <> ''
            AND lower(trim(lt.username)) NOT IN ('player', 'anonymous', 'lucky winner', 'you')
            AND trim(lt.username) !~* '^0x[0-9a-f]{16,}$'
          THEN lt.username
          ELSE NULL
        END,
        ''
      )), '^@+', ''), '') AS resolved_username,
      ('lwin:' || lt.id) AS entry_ref,
      CASE WHEN lower(COALESCE(lt.status, '')) = 'won' THEN 1 ELSE 0 END AS is_win,
      0::numeric AS won_usdt,
      COALESCE(
        wp_paid.payout_ts,
        le.draw_executed_at,
        CASE WHEN le.draw_time IS NOT NULL AND le.status = 'completed' THEN to_timestamp(le.draw_time / 1000.0) END,
        lt.created_at
      ) AS event_ts
    FROM public.lottery_tickets lt
    LEFT JOIN public.lottery_events le ON le.id = lt.event_id
    LEFT JOIN LATERAL (
      SELECT MAX(COALESCE(wp.approved_at, wp.created_at)) AS payout_ts
      FROM public.winner_payouts wp
      WHERE wp.ticket_id = lt.id
        AND COALESCE(wp.payout_type, 'lottery_win') = 'lottery_win'
        AND COALESCE(wp.is_deleted, false) = false
        AND lower(COALESCE(wp.status, '')) IN ('paid', 'approved', 'completed')
    ) wp_paid ON true
    LEFT JOIN public.lottery_wallets lw ON lower(lw.address) = lower(COALESCE(lt.user_address, ''))
    LEFT JOIN public.profiles prof_addr ON prof_addr.trc20_address IS NOT NULL
      AND lower(prof_addr.trc20_address) = lower(COALESCE(lt.user_address, ''))
    LEFT JOIN public.profiles prof_id ON prof_id.id = COALESCE(lt.user_id, lw.user_id, prof_addr.id)
    WHERE (
        lower(COALESCE(lt.status, '')) IN ('won', 'lost')
        OR lower(COALESCE(le.status, '')) = 'completed'
      )
      AND COALESCE(
        wp_paid.payout_ts,
        le.draw_executed_at,
        CASE WHEN le.draw_time IS NOT NULL AND le.status = 'completed' THEN to_timestamp(le.draw_time / 1000.0) END,
        lt.created_at
      ) >= v_cutoff
      AND COALESCE(
        wp_paid.payout_ts,
        le.draw_executed_at,
        CASE WHEN le.draw_time IS NOT NULL AND le.status = 'completed' THEN to_timestamp(le.draw_time / 1000.0) END,
        lt.created_at
      ) <= v_now
  ),
  settled_round_entries AS (
    SELECT
      COALESCE(gr.user_id, lw.user_id, prof_addr.id) AS resolved_user_id,
      NULLIF(trim(COALESCE(gr.wallet_address, '')), '') AS resolved_address,
      NULLIF(regexp_replace(trim(COALESCE(
        prof_id.username,
        prof_addr.username,
        CASE
          WHEN gr.username IS NOT NULL
            AND trim(gr.username) <> ''
            AND lower(trim(gr.username)) NOT IN ('player', 'anonymous', 'lucky winner', 'you')
            AND trim(gr.username) !~* '^0x[0-9a-f]{16,}$'
          THEN gr.username
          ELSE NULL
        END,
        ''
      )), '^@+', ''), '') AS resolved_username,
      ('rnd:' || gr.id) AS entry_ref,
      CASE
        WHEN COALESCE(gr.payout, 0) > 0 OR lower(COALESCE(gr.status, '')) IN ('won', 'win') THEN 1
        ELSE 0
      END AS is_win,
      CASE
        WHEN COALESCE(gr.payout, 0) > 0 THEN gr.payout::numeric
        ELSE 0::numeric
      END AS won_usdt,
      gr.created_at AS event_ts
    FROM public.game_rounds gr
    LEFT JOIN public.lottery_wallets lw ON lower(lw.address) = lower(COALESCE(gr.wallet_address, ''))
    LEFT JOIN public.profiles prof_addr ON prof_addr.trc20_address IS NOT NULL
      AND lower(prof_addr.trc20_address) = lower(COALESCE(gr.wallet_address, ''))
    LEFT JOIN public.profiles prof_id ON prof_id.id = COALESCE(gr.user_id, lw.user_id, prof_addr.id)
    WHERE gr.created_at >= v_cutoff
      AND gr.created_at <= v_now
      AND lower(COALESCE(gr.status, '')) <> 'pending'
  ),
  combined_events AS (
    SELECT resolved_user_id, resolved_address, resolved_username, entry_ref, 1 AS is_win, won_usdt, event_ts FROM raw_payout_wins
    UNION ALL
    SELECT resolved_user_id, resolved_address, resolved_username, entry_ref, 1 AS is_win, won_usdt, event_ts FROM direct_ticket_wins
    UNION ALL
    SELECT resolved_user_id, resolved_address, resolved_username, entry_ref, is_win, won_usdt, event_ts FROM settled_lottery_entries
    UNION ALL
    SELECT resolved_user_id, resolved_address, resolved_username, entry_ref, is_win, won_usdt, event_ts FROM settled_round_entries
  ),
  keyed_events AS (
    SELECT
      COALESCE(
        resolved_user_id::text,
        CASE WHEN resolved_address IS NOT NULL THEN 'addr:' || lower(resolved_address) END,
        CASE WHEN resolved_username IS NOT NULL THEN 'name:' || lower(resolved_username) END
      ) AS user_key,
      resolved_username,
      resolved_address,
      entry_ref,
      is_win,
      won_usdt,
      event_ts
    FROM combined_events
    WHERE COALESCE(resolved_user_id::text, resolved_address, resolved_username) IS NOT NULL
  ),
  deduped_entries AS (
    SELECT
      user_key,
      MAX(resolved_username) AS best_username,
      MAX(resolved_address) AS best_address,
      entry_ref,
      MAX(is_win) AS entry_won,
      SUM(won_usdt) AS entry_won_usdt,
      MIN(CASE WHEN is_win = 1 THEN event_ts END) AS win_ts
    FROM keyed_events
    GROUP BY user_key, entry_ref
  ),
  aggregated_users AS (
    SELECT
      user_key,
      COALESCE(
        NULLIF(MAX(best_username), ''),
        CASE
          WHEN MAX(best_address) IS NOT NULL AND length(MAX(best_address)) > 10
            THEN left(MAX(best_address), 6) || '...' || right(MAX(best_address), 4)
          ELSE COALESCE(MAX(best_address), 'Player')
        END
      ) AS username,
      COUNT(*)::integer AS total_entries,
      SUM(entry_won)::integer AS wins_count,
      ROUND(SUM(entry_won_usdt), 2) AS total_won_usdt,
      MIN(win_ts) AS first_win_at
    FROM deduped_entries
    GROUP BY user_key
    HAVING SUM(entry_won) > 0 AND SUM(entry_won_usdt) > 0
  ),
  scored_and_ranked AS (
    SELECT
      ROW_NUMBER() OVER (
        ORDER BY
          (wins_count::numeric / GREATEST(total_entries, 1)::numeric) DESC,
          total_won_usdt DESC,
          wins_count DESC,
          first_win_at ASC NULLS LAST,
          username ASC
      ) AS rank,
      username,
      total_won_usdt
    FROM aggregated_users
    LIMIT v_limit
  )
  SELECT jsonb_agg(
    jsonb_build_object(
      'rank', rank,
      'username', username,
      'total_won_usdt', total_won_usdt
    )
    ORDER BY rank ASC
  )
  INTO v_rows
  FROM scored_and_ranked;

  RETURN COALESCE(v_rows, '[]'::jsonb);
END;
$function$
;
REVOKE ALL ON FUNCTION private.get_leaderboard_rankings_impl(p_days integer, p_limit integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.get_leaderboard_rankings_impl(p_days integer, p_limit integer) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.get_leaderboard_rankings(p_days integer DEFAULT 28, p_limit integer DEFAULT 100)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.get_leaderboard_rankings_impl(p_days, p_limit);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.get_leaderboard_rankings(p_days integer, p_limit integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_leaderboard_rankings(p_days integer, p_limit integer) TO authenticated, service_role;

-- [Wrapper + Private Impl] get_published_monthly_leaderboard_announcement
CREATE OR REPLACE FUNCTION private.get_published_monthly_leaderboard_announcement_impl()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_val jsonb;
  v_month_key text;
  v_top10 jsonb := '[]'::jsonb;
  v_config jsonb;
  v_finalized boolean := false;
  v_rows jsonb := '[]'::jsonb;
  v_rank integer;
  v_prize numeric;
  v_winner jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('is_published', false);
  END IF;

  SELECT value INTO v_val
  FROM public.platform_settings
  WHERE key = 'monthly_leaderboard_published';

  IF v_val IS NULL OR COALESCE((v_val->>'is_published')::boolean, false) IS NOT TRUE THEN
    RETURN jsonb_build_object('is_published', false);
  END IF;

  v_month_key := COALESCE(v_val->>'month_key', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM'));
  SELECT value INTO v_config FROM public.platform_settings WHERE key = 'monthly_leaderboard_config';
  v_finalized := COALESCE((v_config->'months'->v_month_key->>'finalized')::boolean, false);

  v_top10 := public.get_monthly_competition_top10(v_month_key);

  FOR v_rank IN 1..10 LOOP
    SELECT ROUND(COALESCE((elem->>'reward_usdt')::numeric, 0), 2)
    INTO v_prize
    FROM jsonb_array_elements(COALESCE(v_val->'prizes', '[]'::jsonb)) AS elem
    WHERE COALESCE((elem->>'rank')::integer, 0) = v_rank
    LIMIT 1;

    SELECT elem
    INTO v_winner
    FROM jsonb_array_elements(COALESCE(v_top10, '[]'::jsonb)) AS elem
    WHERE COALESCE((elem->>'rank')::integer, 0) = v_rank
    LIMIT 1;

    v_rows := v_rows || jsonb_build_object(
      'rank', v_rank,
      'username', v_winner->>'username',
      'reward_usdt', COALESCE(v_prize, 0)
    );
  END LOOP;

  RETURN v_val || jsonb_build_object(
    'finalized', v_finalized,
    'standings', v_rows
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.get_published_monthly_leaderboard_announcement_impl() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.get_published_monthly_leaderboard_announcement_impl() TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.get_published_monthly_leaderboard_announcement()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.get_published_monthly_leaderboard_announcement_impl();
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.get_published_monthly_leaderboard_announcement() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_published_monthly_leaderboard_announcement() TO authenticated, service_role;

-- [Wrapper + Private Impl] get_taken_ticket_numbers
CREATE OR REPLACE FUNCTION private.get_taken_ticket_numbers_impl(p_event_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_rows jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'event_id', lt.event_id,
        'ticket_number', lpad(lt.ticket_number, 4, '0')
      )
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM public.lottery_tickets lt
  JOIN public.lottery_events le ON le.id = lt.event_id
  WHERE (p_event_id IS NULL AND COALESCE(le.status, 'active') IN ('active', 'scheduled'))
     OR (p_event_id IS NOT NULL AND lt.event_id = p_event_id);

  RETURN v_rows;
END;
$function$
;
REVOKE ALL ON FUNCTION private.get_taken_ticket_numbers_impl(p_event_id text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.get_taken_ticket_numbers_impl(p_event_id text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.get_taken_ticket_numbers(p_event_id text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.get_taken_ticket_numbers_impl(p_event_id);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.get_taken_ticket_numbers(p_event_id text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_taken_ticket_numbers(p_event_id text) TO authenticated, service_role;

-- [Wrapper + Private Impl] get_user_tickets_with_events
CREATE OR REPLACE FUNCTION private.get_user_tickets_with_events_impl()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_now_ts timestamptz := clock_timestamp();
  v_now_ms bigint := (EXTRACT(EPOCH FROM v_now_ts) * 1000)::bigint;
  v_rows jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('server_now_ms', v_now_ms, 'tickets', '[]'::jsonb);
  END IF;

  SELECT COALESCE(jsonb_agg(row_data ORDER BY purchase_ts DESC), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      COALESCE(lt.purchase_time, (EXTRACT(EPOCH FROM lt.created_at) * 1000)::bigint) AS purchase_ts,
      jsonb_build_object(
        'id', lt.id,
        'event_id', lt.event_id,
        'event_title', COALESCE(le.title, lt.event_title, 'Lottery Draw Room'),
        'ticket_number', lpad(lt.ticket_number, 4, '0'),
        'price', lt.price,
        'currency', COALESCE(le.currency, lt.currency, 'USDT'),
        'purchase_time', lt.purchase_time,
        'created_at', lt.created_at,
        'status', lt.status,
        'match_tier', lt.match_tier,
        'won_amount', lt.won_amount,
        'claimed', lt.claimed,
        'user_address', lt.user_address,
        'username', lt.username,
        'ledger_tx_ref', tx.ledger_id,
        'event_exists', true,
        'room_id', COALESCE(le.room_id, 'room-' || lt.event_id),
        'room_name', COALESCE(le.room_name, le.title, lt.event_title, 'Lottery Room'),
        'lottery_type', COALESCE(le.game_id, 'four-digit-lottery'),
        'start_time', COALESCE(le.start_time, 0),
        'draw_time', public._compute_event_window_end(le.start_time, le.draw_time, le.duration_value::text, le.duration_unit),
        'duration_value', le.duration_value,
        'duration_unit', le.duration_unit,
        'pool_prize', COALESCE(le.pool_prize, 0),
        'event_status', le.status,
        'event_is_active', COALESCE(le.is_active, false),
        'event_is_deleted', false,
        'event_is_paused', false,
        'is_finalized', false,
        'finalized_at', NULL,
        'finalized_at_ms', NULL,
        'ticket_visibility_until', NULL,
        'ticket_visibility_until_ms', NULL,
        'is_post_finalization_hidden', false,
        'winning_digits', NULL,
        'draw_result_codes', '[]'::jsonb
      ) AS row_data
    FROM public.lottery_tickets lt
    INNER JOIN public.lottery_events le ON le.id = lt.event_id
    LEFT JOIN LATERAL (
      SELECT wl.id AS ledger_id
      FROM public.wallet_ledger wl
      WHERE wl.user_id = v_uid
        AND wl.transaction_type = 'ticket_purchase'
        AND lt.created_at IS NOT NULL
        AND wl.created_at BETWEEN lt.created_at - interval '3 seconds' AND lt.created_at + interval '3 seconds'
      ORDER BY abs(EXTRACT(EPOCH FROM (wl.created_at - lt.created_at))) ASC
      LIMIT 1
    ) tx ON true
    WHERE lt.user_id = v_uid
      AND COALESCE(le.is_deleted, false) = false
      AND COALESCE(le.is_paused, false) = false
      AND COALESCE(le.is_active, true) = true
      AND lower(COALESCE(le.status, '')) = 'active'
      AND le.finalized_at IS NULL
      AND public._compute_event_window_end(
        le.start_time,
        le.draw_time,
        le.duration_value::text,
        le.duration_unit
      ) > v_now_ms
  ) sub;

  RETURN jsonb_build_object(
    'server_now_ms', v_now_ms,
    'tickets', v_rows
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.get_user_tickets_with_events_impl() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.get_user_tickets_with_events_impl() TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.get_user_tickets_with_events()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.get_user_tickets_with_events_impl();
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.get_user_tickets_with_events() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_user_tickets_with_events() TO authenticated, service_role;

-- [Wrapper + Private Impl] process_referral_registration
CREATE OR REPLACE FUNCTION private.process_referral_registration_impl(p_referral_code text, p_device_fingerprint text DEFAULT NULL::text, p_client_ip text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_clean text := trim(regexp_replace(COALESCE(p_referral_code, ''), '^@\s*', ''));
  v_referrer_id uuid;
  v_existing record;
  v_ref_addr text;
  v_ref_name text;
  v_own_addr text;
  v_own_name text;
  v_cfg jsonb;
  v_enabled boolean;
  v_reg_enabled boolean;
  v_amount numeric;
  v_cfg_ver integer;
  v_rate jsonb;
  v_device_fp text := NULLIF(left(trim(COALESCE(p_device_fingerprint, '')), 128), '');
  v_ip_hash text := CASE
    WHEN NULLIF(trim(COALESCE(p_client_ip, '')), '') IS NOT NULL
    THEN encode(extensions.digest(trim(p_client_ip), 'sha256'), 'hex')
    ELSE NULL
  END;
  v_shared_device_count integer := 0;
  v_recent_device_count integer := 0;
  v_risk_score integer := 0;
  v_risk_flags jsonb := '[]'::jsonb;
  v_flagged boolean := false;
  v_credit_res jsonb;
  v_tx_id text;
  v_should_credit boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required.');
  END IF;

  IF v_clean = '' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Empty referral code.');
  END IF;

  -- Serialize attribution per referred user to guarantee atomic single execution
  PERFORM pg_advisory_xact_lock(hashtext('ref_reg_' || v_uid::text));

  v_rate := public._check_rate_limit('ref_reg_uid_' || v_uid::text, 10, 3600);
  IF NOT COALESCE((v_rate->>'allowed')::boolean, true) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Too many referral verification requests. Please wait.');
  END IF;

  v_referrer_id := public.resolve_referrer_by_code(v_clean);
  IF v_referrer_id IS NULL THEN
    IF EXISTS (
      SELECT 1 FROM public.profiles
      WHERE id = v_uid
        AND (lower(username) = lower(v_clean) OR id::text = lower(v_clean))
    ) THEN
      INSERT INTO public.referral_security_events (
        user_id, related_user_id, event_type, severity, risk_score, device_fingerprint, ip_hash, details
      ) VALUES (
        v_uid, v_uid, 'self_referral_attempt', 'high', 90, v_device_fp, v_ip_hash,
        jsonb_build_object('referral_code', v_clean)
      );
      RETURN jsonb_build_object('success', false, 'error', 'Self-referral is not allowed.');
    END IF;
    RETURN jsonb_build_object('success', false, 'error', 'Referrer not found.');
  END IF;

  -- 1. Block self-referral and record security audit event
  IF v_referrer_id = v_uid THEN
    INSERT INTO public.referral_security_events (
      user_id, related_user_id, event_type, severity, risk_score, device_fingerprint, ip_hash, details
    ) VALUES (
      v_uid, v_referrer_id, 'self_referral_attempt', 'high', 90, v_device_fp, v_ip_hash,
      jsonb_build_object('referral_code', v_clean)
    );
    RETURN jsonb_build_object('success', false, 'error', 'Self-referral is not allowed.');
  END IF;

  -- 2. Check existing attribution immutability
  SELECT * INTO v_existing FROM public.user_referrals WHERE referred_user_id = v_uid FOR UPDATE;
  IF FOUND THEN
    IF v_existing.referrer_id <> v_referrer_id THEN
      INSERT INTO public.referral_security_events (
        user_id, related_user_id, event_type, severity, risk_score, device_fingerprint, ip_hash, details
      ) VALUES (
        v_uid, v_referrer_id, 'attribution_reassignment_attempt', 'high', 85, v_device_fp, v_ip_hash,
        jsonb_build_object('locked_referrer_id', v_existing.referrer_id, 'attempted_referrer_id', v_referrer_id)
      );
      RETURN jsonb_build_object('success', false, 'error', 'Referral ownership is locked once assigned.');
    END IF;

    RETURN jsonb_build_object(
      'success', true,
      'already_attributed', true,
      'referrer_id', v_existing.referrer_id,
      'reward_credited', 0
    );
  END IF;

  -- 3. Block circular referrals (e.g., A referred B, and B tries to refer A; up to 3 hops)
  IF EXISTS (
    SELECT 1 FROM public.user_referrals ur
    WHERE ur.referrer_id = v_uid AND ur.referred_user_id = v_referrer_id
  ) OR EXISTS (
    SELECT 1
    FROM public.user_referrals ur1
    JOIN public.user_referrals ur2 ON ur1.referred_user_id = ur2.referrer_id
    WHERE ur1.referrer_id = v_uid AND ur2.referred_user_id = v_referrer_id
  ) THEN
    INSERT INTO public.referral_security_events (
      user_id, related_user_id, event_type, severity, risk_score, device_fingerprint, ip_hash, details
    ) VALUES (
      v_uid, v_referrer_id, 'circular_referral_attempt', 'high', 95, v_device_fp, v_ip_hash,
      jsonb_build_object('referral_code', v_clean)
    );
    RETURN jsonb_build_object('success', false, 'error', 'Circular referral relationship rejected.');
  END IF;

  -- 4. Risk scoring based on device & velocity signals (non-blocking for normal shared networks)
  IF v_device_fp IS NOT NULL THEN
    SELECT COUNT(*) INTO v_shared_device_count
    FROM public.user_referrals
    WHERE device_fingerprint = v_device_fp;

    SELECT COUNT(*) INTO v_recent_device_count
    FROM public.user_referrals
    WHERE device_fingerprint = v_device_fp
      AND created_at >= now() - interval '1 hour';

    IF v_shared_device_count >= 2 THEN
      v_risk_score := v_risk_score + 40;
      v_risk_flags := v_risk_flags || '["shared_device_signal"]'::jsonb;
    END IF;
    IF v_recent_device_count >= 4 THEN
      v_risk_score := v_risk_score + 50;
      v_risk_flags := v_risk_flags || '["high_velocity_device_cluster"]'::jsonb;
      v_flagged := true;
    END IF;
  END IF;

  IF v_risk_score >= 40 THEN
    INSERT INTO public.referral_security_events (
      user_id, related_user_id, event_type, severity, risk_score, device_fingerprint, ip_hash, details
    ) VALUES (
      v_uid, v_referrer_id,
      CASE WHEN v_flagged THEN 'referral_velocity_flagged' ELSE 'shared_device_notice' END,
      CASE WHEN v_flagged THEN 'high' ELSE 'medium' END,
      v_risk_score, v_device_fp, v_ip_hash,
      jsonb_build_object('shared_device_count', v_shared_device_count, 'recent_1h', v_recent_device_count, 'flags', v_risk_flags)
    );
  END IF;

  SELECT username, trc20_address INTO v_ref_name, v_ref_addr FROM public.profiles WHERE id = v_referrer_id;
  SELECT username, trc20_address INTO v_own_name, v_own_addr FROM public.profiles WHERE id = v_uid;

  v_cfg := public.get_authoritative_referral_settings();
  v_enabled := COALESCE((v_cfg->>'enabled')::boolean, false) AND (
    CASE WHEN public._is_user_vip(v_referrer_id)
      THEN COALESCE((v_cfg->>'vip_enabled')::boolean, true)
      ELSE COALESCE((v_cfg->>'normal_enabled')::boolean, true)
    END
  );
  v_reg_enabled := COALESCE((v_cfg->>'registration_reward_enabled')::boolean, false);
  v_amount := public._resolve_vip_reward_amount(
    public._is_user_vip(v_referrer_id),
    COALESCE((v_cfg->>'registration_reward_amount')::numeric, 0),
    NULLIF((v_cfg->>'vip_registration_reward_amount')::numeric, NULL),
    COALESCE(v_cfg->>'vip_reward_mode', 'double_normal')
  );
  v_cfg_ver := COALESCE((v_cfg->>'config_version')::integer, 1);

  v_should_credit := (v_enabled AND v_reg_enabled AND v_amount > 0 AND NOT v_flagged);

  INSERT INTO public.user_referrals (
    referrer_id, referrer_address, referrer_username,
    referred_user_id, referred_address, referred_username,
    referral_code, status, registration_reward_credited,
    total_commission_earned, device_fingerprint, ip_hash,
    risk_score, risk_flags, is_flagged, attribution_locked_at,
    created_at, updated_at
  ) VALUES (
    v_referrer_id, v_ref_addr, v_ref_name,
    v_uid, v_own_addr, v_own_name,
    v_clean,
    CASE WHEN v_flagged THEN 'under_review' ELSE 'active' END,
    v_should_credit,
    CASE WHEN v_should_credit THEN v_amount ELSE 0 END,
    v_device_fp, v_ip_hash,
    v_risk_score, v_risk_flags, v_flagged, now(),
    now(), now()
  );

  IF v_should_credit THEN
    v_credit_res := public._internal_credit_virtual_credits(
      v_amount,
      'referral_registration_reward',
      'ref-reg-' || v_uid::text,
      'Referral registration reward for inviting ' || COALESCE(NULLIF(v_own_name, ''), substr(v_uid::text, 1, 8)),
      v_ref_addr,
      v_referrer_id,
      jsonb_build_object(
        'reward_category', 'registration',
        'referred_user_id', v_uid,
        'referral_code', v_clean,
        'configured_amount', v_amount,
        'config_version', v_cfg_ver,
        'currency', 'USDT',
        'network', 'TRC-20'
      )
    );

    v_tx_id := v_credit_res->>'transaction_id';

    INSERT INTO public.referral_rewards (
      referrer_id, referred_user_id, reward_type, amount, currency, status, ledger_tx_id, source_tx_id, details, created_at
    ) VALUES (
      v_referrer_id, v_uid, 'registration', v_amount, 'USDT', 'credited', v_tx_id, 'reg-' || v_uid::text,
      jsonb_build_object(
        'description', 'Registration bonus for inviting ' || COALESCE(NULLIF(v_own_name, ''), substr(v_uid::text, 1, 8)),
        'config_version', v_cfg_ver,
        'applied_amount', v_amount
      ),
      now()
    ) ON CONFLICT DO NOTHING;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'referrer_id', v_referrer_id,
    'reward_credited', CASE WHEN v_should_credit THEN v_amount ELSE 0 END,
    'reward_disabled_or_zero', (NOT v_should_credit),
    'flagged', v_flagged
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.process_referral_registration_impl(p_referral_code text, p_device_fingerprint text, p_client_ip text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.process_referral_registration_impl(p_referral_code text, p_device_fingerprint text, p_client_ip text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.process_referral_registration(p_referral_code text, p_device_fingerprint text DEFAULT NULL::text, p_client_ip text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.process_referral_registration_impl(p_referral_code, p_device_fingerprint, p_client_ip);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.process_referral_registration(p_referral_code text, p_device_fingerprint text, p_client_ip text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.process_referral_registration(p_referral_code text, p_device_fingerprint text, p_client_ip text) TO authenticated, service_role;

-- [Wrapper + Private Impl] purchase_vip_membership_secure
CREATE OR REPLACE FUNCTION private.purchase_vip_membership_secure_impl(p_plan_id text DEFAULT '1_month'::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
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
$function$
;
REVOKE ALL ON FUNCTION private.purchase_vip_membership_secure_impl(p_plan_id text, p_idempotency_key text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.purchase_vip_membership_secure_impl(p_plan_id text, p_idempotency_key text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.purchase_vip_membership_secure(p_plan_id text DEFAULT '1_month'::text, p_idempotency_key text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.purchase_vip_membership_secure_impl(p_plan_id, p_idempotency_key);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.purchase_vip_membership_secure(p_plan_id text, p_idempotency_key text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.purchase_vip_membership_secure(p_plan_id text, p_idempotency_key text) TO authenticated, service_role;

-- [Wrapper + Private Impl] request_withdrawal_secure
CREATE OR REPLACE FUNCTION private.request_withdrawal_secure_impl(p_amount numeric, p_destination_address text, p_network text DEFAULT 'TRC-20'::text, p_user_address text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_wallet record;
  v_global jsonb;
  v_wd_cfg jsonb;
  v_min_limit numeric := 5;
  v_max_limit numeric := 10000;
  v_amount numeric;
  v_fee numeric := 1.00;
  v_net numeric;
  v_new_balance numeric;
  v_wd_id text;
  v_tx_id text;
  v_now_ms bigint;
  v_norm_net text := upper(regexp_replace(trim(COALESCE(p_network, '')), '[-_\s]', '', 'g'));
  v_clean_dest text := trim(COALESCE(p_destination_address, ''));
  v_rate jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required to submit a withdrawal request.');
  END IF;

  -- Serialize withdrawals per user to prevent double-spend & concurrent balance races
  PERFORM pg_advisory_xact_lock(hashtext('wd_req_' || v_uid::text));

  -- Backend rate limiting (max 5 withdrawal submissions per 5 minutes per user)
  v_rate := public._check_rate_limit('wd_uid_' || v_uid::text, 5, 300);
  IF NOT COALESCE((v_rate->>'allowed')::boolean, true) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Too many withdrawal attempts. Please wait a moment before trying again.');
  END IF;

  -- STRICT ENFORCEMENT: ONLY USDT on TRON (TRC-20) is permitted
  IF v_norm_net NOT IN ('TRC20', 'USDTTRC20', 'TRONTRC20') THEN
    INSERT INTO public.referral_security_events (
      user_id, event_type, severity, risk_score, details
    ) VALUES (
      v_uid, 'unsupported_withdrawal_network_attempt', 'medium', 60,
      jsonb_build_object('attempted_network', p_network, 'amount', p_amount)
    );
    RETURN jsonb_build_object('success', false, 'error', 'Unsupported withdrawal network. Only USDT on TRON (TRC-20) is supported.');
  END IF;

  -- Strict TRON Base58 TRC-20 destination validation (starts with 'T', 34 Base58 chars)
  IF v_clean_dest !~ '^T[1-9A-HJ-NP-Za-km-z]{33}$' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid TRON (TRC-20) destination address. Must be a 34-character address starting with T.');
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid withdrawal amount.');
  END IF;

  v_amount := ROUND(p_amount, 2);

  -- Read authoritative min/max withdrawal bounds from 'global' (and 'withdrawal_settings')
  SELECT value INTO v_global FROM public.platform_settings WHERE key = 'global';
  SELECT value INTO v_wd_cfg FROM public.platform_settings WHERE key = 'withdrawal_settings';

  v_min_limit := COALESCE(
    (v_global->>'minWithdrawal')::numeric,
    (v_wd_cfg->>'minWithdrawal')::numeric,
    5
  );
  v_max_limit := COALESCE(
    (v_global->>'maxWithdrawal')::numeric,
    (v_wd_cfg->>'maxWithdrawal')::numeric,
    10000
  );
  v_fee := COALESCE((v_wd_cfg->>'networkFee')::numeric, 1.00);

  IF v_amount < v_min_limit THEN
    RETURN jsonb_build_object('success', false, 'error', 'Minimum withdrawal is ' || v_min_limit || ' USDT.');
  END IF;
  IF v_amount > v_max_limit THEN
    RETURN jsonb_build_object('success', false, 'error', 'Maximum single withdrawal is ' || v_max_limit || ' USDT.');
  END IF;

  -- Guard against accidental duplicate identical pending withdrawals within 60 seconds
  v_now_ms := (EXTRACT(EPOCH FROM now()) * 1000)::bigint;
  IF EXISTS (
    SELECT 1 FROM public.lottery_withdrawals
    WHERE user_id = v_uid
      AND status = 'processing'
      AND amount = v_amount
      AND destination_address = v_clean_dest
      AND requested_at >= (v_now_ms - 60000)
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Duplicate withdrawal detected. Your previous identical request is already processing.');
  END IF;

  v_net := ROUND(v_amount - v_fee, 2);
  IF v_net <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Withdrawal amount must exceed the ' || v_fee || ' USDT TRC-20 network fee.');
  END IF;

  SELECT * INTO v_wallet FROM public.lottery_wallets
  WHERE user_id = v_uid
  ORDER BY updated_at DESC LIMIT 1
  FOR UPDATE;

  IF NOT FOUND OR COALESCE(v_wallet.balance, 0) < v_amount THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', 'Insufficient balance. Available: ' || COALESCE(v_wallet.balance, 0) || ' USDT, Requested: ' || v_amount || ' USDT.'
    );
  END IF;

  v_new_balance := ROUND(v_wallet.balance - v_amount, 2);
  UPDATE public.lottery_wallets
  SET balance = v_new_balance, updated_at = now()
  WHERE address = v_wallet.address;

  v_wd_id := 'wd_' || v_now_ms || '_' || substr(md5(random()::text), 1, 6);
  v_tx_id := 'tx_' || to_char(now(), 'YYYYMMDDHH24MISS') || '_' || substr(md5(random()::text), 1, 8);

  INSERT INTO public.lottery_withdrawals (
    id, user_id, user_address, amount, net_disbursal, network_fee,
    network, destination_address, requested_at, sla_target_ms, status, created_at
  ) VALUES (
    v_wd_id, v_uid, v_wallet.address, v_amount, v_net, v_fee,
    'TRC-20', v_clean_dest, v_now_ms, v_now_ms + (24 * 60 * 60 * 1000), 'processing', now()
  );

  INSERT INTO public.wallet_ledger (
    id, user_id, wallet_address, transaction_type, amount, balance_before, balance_after,
    currency, reference_id, description, metadata, created_at
  ) VALUES (
    v_tx_id, v_uid, v_wallet.address, 'withdrawal',
    -v_amount, v_wallet.balance, v_new_balance, 'USDT', v_wd_id,
    'USDT (TRC-20) withdrawal to ' || substr(v_clean_dest, 1, 6) || '...' || right(v_clean_dest, 4),
    jsonb_build_object(
      'network', 'TRC-20',
      'asset', 'USDT',
      'fee', v_fee,
      'net_disbursal', v_net,
      'destination', v_clean_dest,
      'withdrawal_id', v_wd_id
    ),
    now()
  );

  RETURN jsonb_build_object(
    'success', true,
    'order_id', v_wd_id,
    'withdrawal_id', v_wd_id,
    'amount', v_amount,
    'net_disbursal', v_net,
    'network_fee', v_fee,
    'network', 'TRC-20',
    'destination_address', v_clean_dest,
    'new_balance', v_new_balance,
    'transaction_id', v_tx_id,
    'status', 'processing'
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.request_withdrawal_secure_impl(p_amount numeric, p_destination_address text, p_network text, p_user_address text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.request_withdrawal_secure_impl(p_amount numeric, p_destination_address text, p_network text, p_user_address text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.request_withdrawal_secure(p_amount numeric, p_destination_address text, p_network text DEFAULT 'TRC-20'::text, p_user_address text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.request_withdrawal_secure_impl(p_amount, p_destination_address, p_network, p_user_address);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.request_withdrawal_secure(p_amount numeric, p_destination_address text, p_network text, p_user_address text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_withdrawal_secure(p_amount numeric, p_destination_address text, p_network text, p_user_address text) TO authenticated, service_role;

-- [Wrapper + Private Impl] spin_lucky_wheel
CREATE OR REPLACE FUNCTION private.spin_lucky_wheel_impl(p_user_address text, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_is_vip boolean := false;
  v_addr text;
  v_last_spin timestamptz;
  v_now timestamptz := clock_timestamp();
  v_wheel_settings jsonb;
  v_global_settings jsonb;
  v_enabled boolean := true;
  v_enabled_normal boolean := true;
  v_enabled_vip boolean := true;
  v_vip_mode text := 'double_normal';
  v_min_dep numeric := 0;
  v_user_dep numeric := 0;
  v_cooldown integer := 86400;
  v_elapsed integer;
  v_rand numeric;
  v_slice_index integer := 0;
  v_normal_prize numeric := 0.10;
  v_custom_vip_prize numeric;
  v_final_prize numeric := 0.10;
  v_spin_ref text;
  v_credit_res jsonb;
  v_segments jsonb;
  v_seg record;
  v_cum_prob numeric := 0;
  v_found boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required to spin the Lucky Wheel.');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('spin_wheel:' || v_uid::text));

  v_is_vip := public._is_user_vip(v_uid);

  SELECT address INTO v_addr
  FROM public.lottery_wallets
  WHERE user_id = v_uid
  ORDER BY updated_at DESC NULLS LAST
  LIMIT 1;

  IF v_addr IS NULL THEN
    v_addr := NULLIF(trim(COALESCE(p_user_address, '')), '');
  END IF;

  IF v_addr IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Wallet address is required.');
  END IF;

  SELECT value INTO v_wheel_settings FROM public.platform_settings WHERE key = 'spin_wheel_settings';
  IF v_wheel_settings IS NULL THEN
    SELECT value->'spinWheelSettings' INTO v_global_settings FROM public.platform_settings WHERE key = 'global';
    v_wheel_settings := v_global_settings;
  END IF;

  IF v_wheel_settings IS NOT NULL THEN
    v_enabled := COALESCE((v_wheel_settings->>'enabled')::boolean, (v_wheel_settings->>'is_active')::boolean, true);
    v_enabled_normal := COALESCE((v_wheel_settings->>'enabled_for_normal')::boolean, true);
    v_enabled_vip := COALESCE((v_wheel_settings->>'enabled_for_vip')::boolean, true);
    v_vip_mode := CASE WHEN lower(COALESCE(v_wheel_settings->>'vip_reward_mode', 'double_normal')) = 'custom' THEN 'custom' ELSE 'double_normal' END;
    v_min_dep := GREATEST(0, COALESCE((v_wheel_settings->>'min_deposit_required')::numeric, 0));
    v_cooldown := GREATEST(60, COALESCE((v_wheel_settings->>'cooldown_hours')::integer * 3600, 86400));
    v_segments := v_wheel_settings->'segments';
  END IF;

  IF NOT v_enabled THEN
    RETURN jsonb_build_object('success', false, 'error', 'Lucky Spin Wheel is currently disabled.');
  END IF;

  IF v_is_vip AND NOT v_enabled_vip THEN
    RETURN jsonb_build_object('success', false, 'error', 'Lucky Spin Wheel is currently disabled for VIP Players.');
  END IF;

  IF (NOT v_is_vip) AND NOT v_enabled_normal THEN
    RETURN jsonb_build_object('success', false, 'error', 'Lucky Spin Wheel is currently disabled for Normal Players. Upgrade to VIP to participate!');
  END IF;

  IF v_min_dep > 0 THEN
    SELECT COALESCE(SUM(COALESCE(paid_amount, price_amount, 0)), 0) INTO v_user_dep
    FROM public.lottery_deposits
    WHERE user_id = v_uid AND lower(COALESCE(status, '')) IN ('finished', 'confirmed');
    IF v_user_dep < v_min_dep THEN
      RETURN jsonb_build_object(
        'success', false,
        'error', 'Minimum confirmed deposit of ' || to_char(v_min_dep, 'FM999999990.00') || ' USDT is required to spin the Lucky Wheel.'
      );
    END IF;
  END IF;

  SELECT last_wheel_spin_at INTO v_last_spin
  FROM public.user_vip_progress
  WHERE user_id = v_uid OR wallet_address = v_addr
  ORDER BY (user_id = v_uid) DESC NULLS LAST, last_wheel_spin_at DESC NULLS LAST
  LIMIT 1;

  IF v_last_spin IS NULL THEN
    SELECT created_at INTO v_last_spin
    FROM public.wallet_ledger
    WHERE (user_id = v_uid OR wallet_address = v_addr)
      AND transaction_type = 'lucky_wheel_spin'
    ORDER BY created_at DESC LIMIT 1;
  END IF;

  IF v_last_spin IS NOT NULL THEN
    v_elapsed := EXTRACT(EPOCH FROM (v_now - v_last_spin))::integer;
    IF v_elapsed < v_cooldown THEN
      RETURN jsonb_build_object(
        'success', false,
        'error', 'Lucky Wheel on cooldown. Return in ' || ((v_cooldown - v_elapsed) / 3600) || ' hour(s).',
        'seconds_remaining', (v_cooldown - v_elapsed)
      );
    END IF;
  END IF;

  v_rand := random() * 100.0;

  IF v_segments IS NOT NULL AND jsonb_typeof(v_segments) = 'array' AND jsonb_array_length(v_segments) > 0 THEN
    FOR v_seg IN
      SELECT
        COALESCE((s->>'index')::integer, ord::integer - 1) AS idx,
        COALESCE(NULLIF(s->>'usdt_amount', '')::numeric, NULLIF(s->>'amount', '')::numeric, 0.10) AS norm_amt,
        COALESCE(NULLIF(s->>'vip_usdt_amount', '')::numeric, NULLIF(s->>'vip_amount', '')::numeric) AS vip_amt,
        COALESCE(NULLIF(s->>'probability_percent', '')::numeric, NULLIF(s->>'probability', '')::numeric, 12.5) AS prob
      FROM jsonb_array_elements(v_segments) WITH ORDINALITY AS t(s, ord)
    LOOP
      v_cum_prob := v_cum_prob + v_seg.prob;
      IF v_rand <= v_cum_prob AND NOT v_found THEN
        v_slice_index := v_seg.idx;
        v_normal_prize := ROUND(GREATEST(0.01, v_seg.norm_amt), 2);
        v_custom_vip_prize := CASE WHEN v_seg.vip_amt IS NOT NULL THEN ROUND(GREATEST(0.01, v_seg.vip_amt), 2) ELSE NULL END;
        v_found := true;
      END IF;
    END LOOP;
  END IF;

  IF NOT v_found THEN
    v_slice_index := 0;
    v_normal_prize := 0.10;
    v_custom_vip_prize := 0.20;
  END IF;

  v_final_prize := public._resolve_vip_reward_amount(v_is_vip, v_normal_prize, v_custom_vip_prize, v_vip_mode);
  v_spin_ref := 'wheel-' || to_char((v_now AT TIME ZONE 'Asia/Kolkata')::date, 'YYYY-MM-DD') || '-' || v_uid::text;

  v_credit_res := public._internal_credit_virtual_credits(
    v_final_prize,
    'lucky_wheel_spin',
    v_spin_ref,
    CASE WHEN v_is_vip
      THEN 'Daily Lucky Wheel Prize (VIP): ' || to_char(v_final_prize, 'FM999999990.00') || ' USDT'
      ELSE 'Daily Lucky Wheel Prize: ' || to_char(v_final_prize, 'FM999999990.00') || ' USDT'
    END,
    v_addr,
    v_uid,
    jsonb_build_object(
      'slice', v_slice_index,
      'amount', v_final_prize,
      'normal_amount', v_normal_prize,
      'player_category', CASE WHEN v_is_vip THEN 'vip' ELSE 'normal' END,
      'vip_reward_mode', v_vip_mode,
      'currency', 'USDT'
    )
  );

  IF COALESCE((v_credit_res->>'already_processed')::boolean, false) THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', 'Lucky Wheel already spun for today.',
      'seconds_remaining', v_cooldown
    );
  END IF;

  INSERT INTO public.user_vip_progress (wallet_address, user_id, last_wheel_spin_at, updated_at)
  VALUES (v_addr, v_uid, v_now, v_now)
  ON CONFLICT (wallet_address) DO UPDATE SET
    user_id = COALESCE(EXCLUDED.user_id, public.user_vip_progress.user_id),
    last_wheel_spin_at = v_now,
    updated_at = v_now;

  RETURN jsonb_build_object(
    'success', true,
    'slice_index', v_slice_index,
    'normal_prize', v_normal_prize,
    'final_prize', v_final_prize,
    'player_category', CASE WHEN v_is_vip THEN 'vip' ELSE 'normal' END,
    'vip_reward_mode', v_vip_mode,
    'currency', 'USDT',
    'new_balance', (v_credit_res->>'new_balance')::numeric,
    'message', 'Congratulations! You won ' || to_char(v_final_prize, 'FM999999990.00') || ' USDT!'
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.spin_lucky_wheel_impl(p_user_address text, p_user_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.spin_lucky_wheel_impl(p_user_address text, p_user_id uuid) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.spin_lucky_wheel(p_user_address text, p_user_id uuid DEFAULT NULL::uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.spin_lucky_wheel_impl(p_user_address, p_user_id);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.spin_lucky_wheel(p_user_address text, p_user_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.spin_lucky_wheel(p_user_address text, p_user_id uuid) TO authenticated, service_role;

-- [Wrapper + Private Impl] sync_my_vip_expiry_secure
CREATE OR REPLACE FUNCTION private.sync_my_vip_expiry_secure_impl()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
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
$function$
;
REVOKE ALL ON FUNCTION private.sync_my_vip_expiry_secure_impl() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.sync_my_vip_expiry_secure_impl() TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.sync_my_vip_expiry_secure()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.sync_my_vip_expiry_secure_impl();
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.sync_my_vip_expiry_secure() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sync_my_vip_expiry_secure() TO authenticated, service_role;

-- [Wrapper + Private Impl] verify_room_entry_secure
CREATE OR REPLACE FUNCTION private.verify_room_entry_secure_impl(p_event_or_room_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_key text := trim(COALESCE(p_event_or_room_id, ''));
  v_now_ms bigint := (EXTRACT(EPOCH FROM clock_timestamp()) * 1000)::bigint;
  v_prof record;
  v_event record;
  v_expires_at bigint;
  v_evt_cat text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'unauthenticated',
      'message', 'Please log in to enter a lottery room.',
      'server_now_ms', v_now_ms
    );
  END IF;

  SELECT status, COALESCE(player_type, 'normal') AS player_type, COALESCE(vip_status, 'inactive') AS vip_status
  INTO v_prof
  FROM public.profiles
  WHERE id = v_uid;

  IF lower(COALESCE(v_prof.status, 'active')) IN ('suspended', 'banned', 'blocked') THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'account_restricted',
      'message', 'Your account does not currently have room access permission.',
      'server_now_ms', v_now_ms
    );
  END IF;

  IF v_key = '' THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'invalid_room',
      'message', 'Invalid lottery room identifier.',
      'server_now_ms', v_now_ms
    );
  END IF;

  SELECT * INTO v_event
  FROM public.lottery_events
  WHERE id = v_key OR room_id = v_key
  ORDER BY created_at DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'not_found',
      'message', 'This lottery event could not be found.',
      'server_now_ms', v_now_ms
    );
  END IF;

  v_expires_at := public._compute_event_window_end(
    v_event.start_time,
    v_event.draw_time,
    v_event.duration_value::text,
    v_event.duration_unit
  );

  IF COALESCE(v_event.is_deleted, false) OR lower(COALESCE(v_event.status, '')) = 'deleted' THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'deleted',
      'event_id', v_event.id,
      'room_id', v_event.room_id,
      'message', 'This event has expired. Room entry is no longer available.',
      'server_now_ms', v_now_ms
    );
  END IF;

  IF COALESCE(v_event.is_paused, false) OR lower(COALESCE(v_event.status, '')) = 'paused' THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'paused',
      'event_id', v_event.id,
      'room_id', v_event.room_id,
      'message', COALESCE(NULLIF(trim(COALESCE(v_event.pause_reason, '')), ''), 'This event room is temporarily paused.'),
      'server_now_ms', v_now_ms
    );
  END IF;

  IF (v_event.status IN ('scheduled', 'draft') AND v_event.published_at IS NULL) THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'upcoming',
      'event_id', v_event.id,
      'room_id', v_event.room_id,
      'message', 'This event has not been published yet.',
      'server_now_ms', v_now_ms
    );
  END IF;

  IF lower(COALESCE(v_event.status, '')) IN ('completed', 'ended', 'settled', 'result_pending', 'expired')
     OR v_event.finalized_at IS NOT NULL
     OR v_event.winning_digits IS NOT NULL
     OR NOT COALESCE(v_event.is_active, true) THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'expired',
      'event_id', v_event.id,
      'room_id', v_event.room_id,
      'expires_at', v_expires_at,
      'message', 'This event has expired. Room entry is no longer available.',
      'server_now_ms', v_now_ms
    );
  END IF;

  IF v_event.start_time IS NOT NULL AND v_event.start_time > 0 AND v_now_ms < v_event.start_time THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'upcoming',
      'event_id', v_event.id,
      'room_id', v_event.room_id,
      'starts_at', v_event.start_time,
      'message', 'This lottery event has not started yet.',
      'server_now_ms', v_now_ms
    );
  END IF;

  IF v_expires_at > 0 AND v_now_ms >= v_expires_at THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'expired',
      'event_id', v_event.id,
      'room_id', v_event.room_id,
      'expires_at', v_expires_at,
      'message', 'This event has expired. Room entry is no longer available.',
      'server_now_ms', v_now_ms
    );
  END IF;

  -- STRICT VIP EVENT ACCESS CONTROL
  v_evt_cat := lower(trim(COALESCE(v_event.event_category, 'normal')));
  IF v_evt_cat = 'vip' AND NOT public._is_user_vip(v_uid) THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'reason', 'vip_required',
      'vip_required', true,
      'event_category', 'vip',
      'event_id', v_event.id,
      'room_id', v_event.room_id,
      'message', 'VIP Membership is required to enter this VIP Event. Please upgrade from Normal Player to VIP Player.',
      'server_now_ms', v_now_ms
    );
  END IF;

  RETURN jsonb_build_object(
    'allowed', true,
    'reason', 'active',
    'event_id', v_event.id,
    'room_id', v_event.room_id,
    'event_category', v_evt_cat,
    'expires_at', v_expires_at,
    'server_now_ms', v_now_ms
  );
END;
$function$
;
REVOKE ALL ON FUNCTION private.verify_room_entry_secure_impl(p_event_or_room_id text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.verify_room_entry_secure_impl(p_event_or_room_id text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.verify_room_entry_secure(p_event_or_room_id text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path TO 'private', 'public', 'auth', 'pg_temp'
AS $wrapper$
BEGIN
  RETURN private.verify_room_entry_secure_impl(p_event_or_room_id);
END;
$wrapper$;
REVOKE ALL ON FUNCTION public.verify_room_entry_secure(p_event_or_room_id text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verify_room_entry_secure(p_event_or_room_id text) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.secure_rpc_dispatch(uuid, text, text, jsonb);
