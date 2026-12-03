-- ============================================================================
-- MIGRATION: 20261215_security_advisor_warn_remediation.sql
-- TARGET:    EarnFlow.in Production (PostgreSQL 17.6 / Supabase)
-- PURPOSE:   Eliminate ALL 38/38 SECURITY DEFINER Security Advisor warnings
--            (`0028` anon + `0029` authenticated) without breaking ANY live
--            website, wallet, ticket, lottery, referral, VIP, withdrawal, or
--            admin flow:
--              1. Relocate RLS security-definer helpers into unexposed schema
--                 `private` (`private.is_admin()`, `private.is_super_admin()`),
--                 and update `profiles`, `platform_settings`, and `lottery_events`
--                 policies to prevent recursion & remove `anon` helper execution.
--              2. Convert `public.is_admin()`, `public.is_super_admin()`, and 8
--                 admin-only RPCs safely to `SECURITY INVOKER` (protected by
--                 verified table RLS + `rolbypassrls` on `service_role`).
--              3. Revoke `PUBLIC, anon, authenticated` from `_is_user_vip(uuid)`
--                 and `credit_virtual_credits(...)` (`GRANT TO service_role`).
--              4. Add `public.secure_rpc_dispatch(uuid, text, text, jsonb)`
--                 (`SECURITY DEFINER`, `service_role` ONLY) invoked exclusively
--                 by the verified `secure-rpc` Supabase Edge Function gateway,
--                 and revoke `PUBLIC, anon, authenticated` on all 22 remaining
--                 client-facing `SECURITY DEFINER` RPCs.
--
-- RESULT:    * 38 / 38 SECURITY DEFINER WARN (`0028` + `0029`) -> 0 WARN
--            * Remaining 1 WARN (`auth_leaked_password_protection`) is gated
--              by Supabase Basic/Free plan and requires Pro+ plan upgrade.
-- ============================================================================

-- 1. Unexposed schema `private` for recursion-free RLS SECURITY DEFINER helpers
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
  -- Only treat service_role/postgres as bypassed when NO caller JWT sub claim is injected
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

-- 2. Update `profiles` RLS policies to use `private.is_admin()` (zero recursion for SECURITY INVOKER callers)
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

-- 3. Update `platform_settings` RLS policies using `private` helpers & clean anon/authenticated split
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

-- 4. Update `lottery_events` SELECT policies (removes _is_user_vip / is_admin exposure from anon)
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

-- 5. Replace `public.is_admin()` & `public.is_super_admin()` with SECURITY INVOKER (sub-claim aware) & revoke anon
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

-- 6. Revoke internal helpers from PUBLIC, anon, authenticated (`GRANT TO service_role`)
REVOKE ALL ON FUNCTION public._is_user_vip(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._is_user_vip(uuid) TO service_role;

REVOKE ALL ON FUNCTION public.credit_virtual_credits(numeric, text, text, text, text, uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.credit_virtual_credits(numeric, text, text, text, text, uuid, jsonb) TO service_role;

-- 7. Convert 8 admin-only RPCs safely to SECURITY INVOKER (enforced by table RLS + is_admin / is_super_admin)
ALTER FUNCTION public.admin_get_otp_security_summary() SECURITY INVOKER;
ALTER FUNCTION public.admin_get_users_with_wallets() SECURITY INVOKER;
ALTER FUNCTION public.admin_update_reward_settings(jsonb, jsonb) SECURITY INVOKER;
ALTER FUNCTION public.admin_update_event_settings_secure(text, jsonb) SECURITY INVOKER;
ALTER FUNCTION public.admin_manage_scheduled_event_secure(text, text, timestamptz, jsonb) SECURITY INVOKER;
ALTER FUNCTION public.admin_update_platform_settings_secure(jsonb) SECURITY INVOKER;
ALTER FUNCTION public.admin_update_referral_settings_secure(jsonb, text) SECURITY INVOKER;
ALTER FUNCTION public.admin_manage_monthly_leaderboard_announcement(text, text, text, text, jsonb, boolean) SECURITY INVOKER;

-- 8. Authenticated Edge Function Gateway Dispatcher (`service_role` ONLY, zero anon/authenticated EXECUTE)
CREATE OR REPLACE FUNCTION public.secure_rpc_dispatch(
  p_caller_uid uuid,
  p_caller_role text,
  p_rpc_name text,
  p_args jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_norm_role text := CASE WHEN lower(trim(COALESCE(p_caller_role, ''))) = 'authenticated' THEN 'authenticated' ELSE 'anon' END;
  v_args jsonb := COALESCE(p_args, '{}'::jsonb);
  v_nums text[];
BEGIN
  -- Strictly require verified service_role gateway context (never callable directly by anon/authenticated)
  IF NOT (
    (
      session_user = 'authenticator'
      AND NULLIF(current_setting('role', true), '') = 'service_role'
      AND auth.role() = 'service_role'
      AND auth.uid() IS NULL
    )
    OR (
      session_user IN ('postgres', 'supabase_admin')
      AND NULLIF(current_setting('request.jwt.claims', true), '') IS NULL
      AND COALESCE(NULLIF(current_setting('role', true), 'none'), 'postgres') IN ('postgres', 'supabase_admin')
    )
  ) THEN
    RAISE EXCEPTION 'Forbidden: service_role Edge Function gateway context required.' USING ERRCODE = '42501';
  END IF;

  IF v_norm_role = 'authenticated' AND p_caller_uid IS NULL THEN
    RAISE EXCEPTION 'Invalid authenticated caller context.' USING ERRCODE = '42501';
  END IF;

  -- Transaction-scoped caller claims so existing RPCs keep identical auth.uid() & RLS checks
  PERFORM set_config(
    'request.jwt.claims',
    CASE
      WHEN p_caller_uid IS NOT NULL THEN jsonb_build_object('sub', p_caller_uid::text, 'role', v_norm_role)::text
      ELSE jsonb_build_object('role', v_norm_role)::text
    END,
    true
  );
  PERFORM set_config('request.jwt.claim.sub', COALESCE(p_caller_uid::text, ''), true);
  PERFORM set_config('request.jwt.claim.role', v_norm_role, true);

  CASE p_rpc_name
    WHEN 'check_username_availability' THEN
      RETURN public.check_username_availability(v_args->>'p_username');

    WHEN 'admin_adjust_user_wallet_secure' THEN
      RETURN public.admin_adjust_user_wallet_secure(
        NULLIF(v_args->>'p_target_user_id', '')::uuid,
        v_args->>'p_action',
        (v_args->>'p_amount')::numeric,
        COALESCE(NULLIF(v_args->>'p_reason', ''), 'admin_balance_adjustment'),
        v_args->>'p_idempotency_key'
      );

    WHEN 'admin_delete_event_secure' THEN
      RETURN public.admin_delete_event_secure(
        v_args->>'p_event_id',
        COALESCE((v_args->>'p_force_cancel')::boolean, false),
        v_args->>'p_reason'
      );

    WHEN 'admin_process_withdrawal_secure' THEN
      RETURN public.admin_process_withdrawal_secure(
        v_args->>'p_order_id',
        v_args->>'p_action',
        v_args->>'p_tx_hash',
        v_args->>'p_notes'
      );

    WHEN 'admin_save_event_winning_digits_secure' THEN
      RETURN public.admin_save_event_winning_digits_secure(
        v_args->>'p_event_id',
        v_args->'p_winning_codes',
        COALESCE(v_args->>'p_winner_mode', 'single'),
        COALESCE(v_args->>'p_draw_mode', 'preset'),
        COALESCE((v_args->>'p_payout_share_percent')::numeric, 100),
        v_args->'p_winner_distribution'
      );

    WHEN 'admin_update_user_player_category_secure' THEN
      RETURN public.admin_update_user_player_category_secure(
        NULLIF(v_args->>'p_target_user_id', '')::uuid,
        v_args->>'p_player_type',
        v_args->>'p_reason'
      );

    WHEN 'buy_lottery_tickets_secure' THEN
      SELECT COALESCE(array_agg(x), ARRAY[]::text[]) INTO v_nums
      FROM jsonb_array_elements_text(COALESCE(v_args->'p_ticket_numbers', '[]'::jsonb)) AS x;
      RETURN public.buy_lottery_tickets_secure(
        v_args->>'p_event_id',
        v_nums,
        v_args->>'p_user_address',
        v_args->>'p_username'
      );

    WHEN 'claim_daily_bonus' THEN
      RETURN public.claim_daily_bonus(
        v_args->>'p_user_address',
        NULLIF(v_args->>'p_user_id', '')::uuid
      );

    WHEN 'debit_virtual_credits' THEN
      RETURN public.debit_virtual_credits(
        (v_args->>'p_amount')::numeric,
        COALESCE(v_args->>'p_transaction_type', 'game_bet'),
        v_args->>'p_reference_id',
        v_args->>'p_description',
        v_args->>'p_user_address',
        COALESCE(v_args->'p_metadata', '{}'::jsonb)
      );

    WHEN 'finalize_lottery_draw_secure' THEN
      RETURN public.finalize_lottery_draw_secure(
        v_args->>'p_event_id',
        v_args->'p_winning_codes',
        v_args->>'p_draw_mode',
        NULLIF(v_args->>'p_custom_winner_count', '')::integer,
        v_args->>'p_custom_digits'
      );

    WHEN 'finalize_monthly_leaderboard_competition' THEN
      RETURN public.finalize_monthly_leaderboard_competition(
        v_args->>'p_month_key',
        COALESCE((v_args->>'p_force')::boolean, false)
      );

    WHEN 'get_daily_reward_status' THEN
      RETURN public.get_daily_reward_status(
        v_args->>'p_user_address',
        NULLIF(v_args->>'p_user_id', '')::uuid
      );

    WHEN 'get_leaderboard_rankings' THEN
      RETURN public.get_leaderboard_rankings(
        COALESCE((v_args->>'p_days')::integer, 28),
        COALESCE((v_args->>'p_limit')::integer, 100)
      );

    WHEN 'get_published_monthly_leaderboard_announcement' THEN
      RETURN public.get_published_monthly_leaderboard_announcement();

    WHEN 'get_taken_ticket_numbers' THEN
      RETURN public.get_taken_ticket_numbers(v_args->>'p_event_id');

    WHEN 'get_user_tickets_with_events' THEN
      RETURN public.get_user_tickets_with_events();

    WHEN 'process_referral_registration' THEN
      RETURN public.process_referral_registration(
        v_args->>'p_referral_code',
        v_args->>'p_device_fingerprint',
        v_args->>'p_client_ip'
      );

    WHEN 'purchase_vip_membership_secure' THEN
      RETURN public.purchase_vip_membership_secure(
        COALESCE(v_args->>'p_plan_id', '1_month'),
        v_args->>'p_idempotency_key'
      );

    WHEN 'request_withdrawal_secure' THEN
      RETURN public.request_withdrawal_secure(
        (v_args->>'p_amount')::numeric,
        v_args->>'p_destination_address',
        COALESCE(v_args->>'p_network', 'TRC-20'),
        v_args->>'p_user_address'
      );

    WHEN 'spin_lucky_wheel' THEN
      RETURN public.spin_lucky_wheel(
        v_args->>'p_user_address',
        NULLIF(v_args->>'p_user_id', '')::uuid
      );

    WHEN 'sync_my_vip_expiry_secure' THEN
      RETURN public.sync_my_vip_expiry_secure();

    WHEN 'verify_room_entry_secure' THEN
      RETURN public.verify_room_entry_secure(v_args->>'p_event_or_room_id');

    ELSE
      RAISE EXCEPTION 'Unsupported RPC name: %', COALESCE(p_rpc_name, 'NULL') USING ERRCODE = '22023';
  END CASE;
END;
$function$;

REVOKE ALL ON FUNCTION public.secure_rpc_dispatch(uuid, text, text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.secure_rpc_dispatch(uuid, text, text, jsonb) TO service_role;

-- 9. Revoke direct client EXECUTE on all 22 gateway-routed SECURITY DEFINER RPCs
REVOKE ALL ON FUNCTION public.admin_adjust_user_wallet_secure(uuid, text, numeric, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_adjust_user_wallet_secure(uuid, text, numeric, text, text) TO service_role;

REVOKE ALL ON FUNCTION public.admin_delete_event_secure(text, boolean, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_delete_event_secure(text, boolean, text) TO service_role;

REVOKE ALL ON FUNCTION public.admin_process_withdrawal_secure(text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_process_withdrawal_secure(text, text, text, text) TO service_role;

REVOKE ALL ON FUNCTION public.admin_save_event_winning_digits_secure(text, jsonb, text, text, numeric, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_save_event_winning_digits_secure(text, jsonb, text, text, numeric, jsonb) TO service_role;

REVOKE ALL ON FUNCTION public.admin_update_user_player_category_secure(uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_user_player_category_secure(uuid, text, text) TO service_role;

REVOKE ALL ON FUNCTION public.buy_lottery_tickets_secure(text, text[], text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.buy_lottery_tickets_secure(text, text[], text, text) TO service_role;

REVOKE ALL ON FUNCTION public.check_username_availability(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_username_availability(text) TO service_role;

REVOKE ALL ON FUNCTION public.claim_daily_bonus(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_daily_bonus(text, uuid) TO service_role;

REVOKE ALL ON FUNCTION public.debit_virtual_credits(numeric, text, text, text, text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.debit_virtual_credits(numeric, text, text, text, text, jsonb) TO service_role;

REVOKE ALL ON FUNCTION public.finalize_lottery_draw_secure(text, jsonb, text, integer, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.finalize_lottery_draw_secure(text, jsonb, text, integer, text) TO service_role;

REVOKE ALL ON FUNCTION public.finalize_monthly_leaderboard_competition(text, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.finalize_monthly_leaderboard_competition(text, boolean) TO service_role;

REVOKE ALL ON FUNCTION public.get_daily_reward_status(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_daily_reward_status(text, uuid) TO service_role;

REVOKE ALL ON FUNCTION public.get_leaderboard_rankings(integer, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_leaderboard_rankings(integer, integer) TO service_role;

REVOKE ALL ON FUNCTION public.get_published_monthly_leaderboard_announcement() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_published_monthly_leaderboard_announcement() TO service_role;

REVOKE ALL ON FUNCTION public.get_taken_ticket_numbers(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_taken_ticket_numbers(text) TO service_role;

REVOKE ALL ON FUNCTION public.get_user_tickets_with_events() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_user_tickets_with_events() TO service_role;

REVOKE ALL ON FUNCTION public.process_referral_registration(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_referral_registration(text, text, text) TO service_role;

REVOKE ALL ON FUNCTION public.purchase_vip_membership_secure(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.purchase_vip_membership_secure(text, text) TO service_role;

REVOKE ALL ON FUNCTION public.request_withdrawal_secure(numeric, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.request_withdrawal_secure(numeric, text, text, text) TO service_role;

REVOKE ALL ON FUNCTION public.spin_lucky_wheel(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.spin_lucky_wheel(text, uuid) TO service_role;

REVOKE ALL ON FUNCTION public.sync_my_vip_expiry_secure() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_my_vip_expiry_secure() TO service_role;

REVOKE ALL ON FUNCTION public.verify_room_entry_secure(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_room_entry_secure(text) TO service_role;
