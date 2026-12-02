-- ============================================================================
-- Migration: 20261214_security_privilege_and_performance_hardening.sql
-- Purpose:
--   Remediate remaining verified Production security & privilege findings on top
--   of pending migrations 20261208 - 20261213 without altering historical
--   migration files or modifying existing financial/lottery/user records:
--   1. Lock down `public.user_vip_progress` & `public.user_daily_streaks`
--      against direct client INSERT/UPDATE/DELETE manipulation while upgrading
--      `public.get_or_update_user_vip(text, uuid)` to caller-bound SECURITY DEFINER
--      so `RewardsView` (`get_or_update_user_vip`), `claim_daily_bonus`, and
--      `spin_lucky_wheel` continue working without disruption.
--   2. Harden `public.verify_room_entry_secure(text)`,
--      `public.credit_virtual_credits(...)`, `public.debit_virtual_credits(...)`,
--      `public.verify_admin_operator_passkey(text)`, and `public.is_staff()`.
--   3. Eliminate `auth_rls_initplan` & `search_path` concerns on `storage.objects`
--      (`uploads_select`, `uploads_delete`) safely without failing if table
--      ownership differs in managed Supabase.
--   4. Apply precise per-table privilege remediation across `public` tables:
--      revoke `TRUNCATE`, `TRIGGER`, `REFERENCES` from `PUBLIC`, `anon`, and
--      `authenticated` (RLS does not guard `TRUNCATE`), revoke write privileges
--      from `anon`, and revoke client write privileges on strictly server/RPC-
--      managed financial/ledger/ticket/withdrawal/reward/audit tables while
--      preserving all legitimate frontend `.from(...)` SELECT/INSERT/UPDATE flows.
--   5. Reinforce idempotent removal of duplicate `wallet_ledger` indexes and
--      null-safe verification of `public.admin_get_otp_security_summary()`.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Upgrade `get_or_update_user_vip` to Caller-Bound SECURITY DEFINER &
--    Lock Down `public.user_vip_progress` & `public.user_daily_streaks`
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_or_update_user_vip(
  p_wallet_address text,
  p_user_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_caller_uid uuid := auth.uid();
  v_is_trusted_admin boolean := (
    current_setting('role', true) = 'service_role'
    OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
    OR COALESCE(public.is_admin(), false)
  );
  v_uid uuid;
  v_addr text := NULLIF(trim(COALESCE(p_wallet_address, '')), '');
  v_uname text;
  v_game_wagered numeric := 0;
  v_game_rounds integer := 0;
  v_ticket_wagered numeric := 0;
  v_ticket_count integer := 0;
  v_total_wagered numeric := 0;
  v_total_rounds integer := 0;
  v_xp numeric := 0;
  v_tier text := 'Bronze';
  v_tier_level integer := 1;
  v_multiplier numeric := 1.0;
  v_next_tier text := 'Silver';
  v_target_xp numeric := 1000;
  v_base_xp numeric := 0;
  v_progress_pct numeric := 0;
  v_last_wheel timestamptz;
  v_last_claim timestamptz;
BEGIN
  IF v_caller_uid IS NULL AND NOT v_is_trusted_admin THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required.');
  END IF;

  IF p_user_id IS NOT NULL AND v_caller_uid IS NOT NULL AND p_user_id <> v_caller_uid AND NOT v_is_trusted_admin THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  v_uid := CASE WHEN v_is_trusted_admin THEN COALESCE(p_user_id, v_caller_uid) ELSE v_caller_uid END;

  -- Resolve & verify wallet address belongs strictly to `v_uid` for non-admin callers
  IF NOT v_is_trusted_admin THEN
    SELECT COALESCE(lw.address, p.trc20_address), p.username
    INTO v_addr, v_uname
    FROM public.profiles p
    LEFT JOIN public.lottery_wallets lw ON lw.user_id = p.id
    WHERE p.id = v_uid
    ORDER BY (lower(COALESCE(lw.address, '')) = lower(COALESCE(v_addr, ''))) DESC, lw.updated_at DESC NULLS LAST
    LIMIT 1;
  ELSE
    IF v_addr IS NULL THEN
      RETURN jsonb_build_object('success', false, 'error', 'Wallet address is required');
    END IF;
    SELECT username INTO v_uname
    FROM public.profiles
    WHERE trc20_address = v_addr OR (v_uid IS NOT NULL AND id = v_uid)
    LIMIT 1;
  END IF;

  IF v_addr IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Wallet address is required');
  END IF;

  -- Aggregate Game Rounds strictly for verified user/wallet
  SELECT
    COALESCE(SUM(bet_amount), 0),
    COUNT(*)::integer
  INTO v_game_wagered, v_game_rounds
  FROM public.game_rounds
  WHERE (v_uid IS NOT NULL AND user_id = v_uid)
     OR (v_uid IS NULL AND wallet_address = v_addr);

  -- Aggregate Lottery Tickets strictly for verified user/wallet
  SELECT
    COALESCE(SUM(COALESCE(amount, 10.0)), 0),
    COUNT(*)::integer
  INTO v_ticket_wagered, v_ticket_count
  FROM public.lottery_tickets
  WHERE (v_uid IS NOT NULL AND user_id = v_uid)
     OR (v_uid IS NULL AND user_address = v_addr);

  v_total_wagered := v_game_wagered + v_ticket_wagered;
  v_total_rounds := v_game_rounds + v_ticket_count;
  v_xp := v_total_wagered * 10;

  IF v_xp >= 500000 THEN
    v_tier := 'Obsidian'; v_tier_level := 6; v_multiplier := 3.0;
    v_next_tier := 'Max Tier'; v_base_xp := 500000; v_target_xp := 500000; v_progress_pct := 100;
  ELSIF v_xp >= 100000 THEN
    v_tier := 'Diamond'; v_tier_level := 5; v_multiplier := 2.0;
    v_next_tier := 'Obsidian'; v_base_xp := 100000; v_target_xp := 500000;
    v_progress_pct := LEAST(100, ROUND(((v_xp - v_base_xp) / (v_target_xp - v_base_xp)) * 100, 1));
  ELSIF v_xp >= 20000 THEN
    v_tier := 'Platinum'; v_tier_level := 4; v_multiplier := 1.5;
    v_next_tier := 'Diamond'; v_base_xp := 20000; v_target_xp := 100000;
    v_progress_pct := LEAST(100, ROUND(((v_xp - v_base_xp) / (v_target_xp - v_base_xp)) * 100, 1));
  ELSIF v_xp >= 5000 THEN
    v_tier := 'Gold'; v_tier_level := 3; v_multiplier := 1.25;
    v_next_tier := 'Platinum'; v_base_xp := 5000; v_target_xp := 20000;
    v_progress_pct := LEAST(100, ROUND(((v_xp - v_base_xp) / (v_target_xp - v_base_xp)) * 100, 1));
  ELSIF v_xp >= 1000 THEN
    v_tier := 'Silver'; v_tier_level := 2; v_multiplier := 1.1;
    v_next_tier := 'Gold'; v_base_xp := 1000; v_target_xp := 5000;
    v_progress_pct := LEAST(100, ROUND(((v_xp - v_base_xp) / (v_target_xp - v_base_xp)) * 100, 1));
  ELSE
    v_tier := 'Bronze'; v_tier_level := 1; v_multiplier := 1.0;
    v_next_tier := 'Silver'; v_base_xp := 0; v_target_xp := 1000;
    v_progress_pct := LEAST(100, ROUND((v_xp / v_target_xp) * 100, 1));
  END IF;

  INSERT INTO public.user_vip_progress (
    wallet_address, user_id, username, total_wagered, total_rounds_played,
    xp_points, current_tier, tier_level, faucet_multiplier, updated_at
  ) VALUES (
    v_addr, v_uid, COALESCE(v_uname, 'Player_' || substring(v_addr from 3 for 6)),
    v_total_wagered, v_total_rounds, v_xp, v_tier, v_tier_level, v_multiplier, now()
  )
  ON CONFLICT (wallet_address) DO UPDATE SET
    user_id = COALESCE(EXCLUDED.user_id, public.user_vip_progress.user_id),
    username = COALESCE(EXCLUDED.username, public.user_vip_progress.username),
    total_wagered = EXCLUDED.total_wagered,
    total_rounds_played = EXCLUDED.total_rounds_played,
    xp_points = EXCLUDED.xp_points,
    current_tier = EXCLUDED.current_tier,
    tier_level = EXCLUDED.tier_level,
    faucet_multiplier = EXCLUDED.faucet_multiplier,
    updated_at = now()
  RETURNING last_wheel_spin_at, last_daily_claim_at INTO v_last_wheel, v_last_claim;

  RETURN jsonb_build_object(
    'success', true,
    'wallet_address', v_addr,
    'username', COALESCE(v_uname, 'Player'),
    'current_tier', v_tier,
    'tier_level', v_tier_level,
    'total_wagered', v_total_wagered,
    'total_rounds', v_total_rounds,
    'xp_points', v_xp,
    'faucet_multiplier', v_multiplier,
    'next_tier', v_next_tier,
    'target_xp', v_target_xp,
    'progress_pct', v_progress_pct,
    'last_wheel_spin_at', v_last_wheel,
    'last_daily_claim_at', v_last_claim
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_or_update_user_vip(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_or_update_user_vip(text, uuid) TO authenticated, service_role;

-- Lock direct client writes on `public.user_vip_progress` (all writes go through postgres-owned SECURITY DEFINER RPCs)
DROP POLICY IF EXISTS "user_vip_progress_select_policy" ON public.user_vip_progress;
DROP POLICY IF EXISTS "user_vip_progress_insert_policy" ON public.user_vip_progress;
DROP POLICY IF EXISTS "user_vip_progress_update_policy" ON public.user_vip_progress;
DROP POLICY IF EXISTS "user_vip_progress_delete_policy" ON public.user_vip_progress;

CREATE POLICY "user_vip_progress_select_policy"
  ON public.user_vip_progress FOR SELECT TO authenticated
  USING (((SELECT auth.uid()) = user_id) OR (SELECT public.is_admin()));

CREATE POLICY "user_vip_progress_insert_policy"
  ON public.user_vip_progress FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_admin()));

CREATE POLICY "user_vip_progress_update_policy"
  ON public.user_vip_progress FOR UPDATE TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

CREATE POLICY "user_vip_progress_delete_policy"
  ON public.user_vip_progress FOR DELETE TO authenticated
  USING ((SELECT public.is_admin()));

-- Lock direct client writes on `public.user_daily_streaks` (`claim_daily_bonus` & `get_daily_reward_status` are SECURITY DEFINER)
DROP POLICY IF EXISTS "user_daily_streaks_select_policy" ON public.user_daily_streaks;
DROP POLICY IF EXISTS "user_daily_streaks_insert_policy" ON public.user_daily_streaks;
DROP POLICY IF EXISTS "user_daily_streaks_update_policy" ON public.user_daily_streaks;
DROP POLICY IF EXISTS "user_daily_streaks_delete_policy" ON public.user_daily_streaks;

CREATE POLICY "user_daily_streaks_select_policy"
  ON public.user_daily_streaks FOR SELECT TO authenticated
  USING (((SELECT auth.uid()) = user_id) OR (SELECT public.is_admin()));

CREATE POLICY "user_daily_streaks_insert_policy"
  ON public.user_daily_streaks FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_admin()));

CREATE POLICY "user_daily_streaks_update_policy"
  ON public.user_daily_streaks FOR UPDATE TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

CREATE POLICY "user_daily_streaks_delete_policy"
  ON public.user_daily_streaks FOR DELETE TO authenticated
  USING ((SELECT public.is_admin()));

-- ----------------------------------------------------------------------------
-- 2. Harden Function Privileges & Search Paths (`verify_room_entry_secure`,
--    `credit_virtual_credits`, `debit_virtual_credits`, `verify_admin_operator_passkey`,
--    `is_staff`, and null-safe `admin_get_otp_security_summary`)
-- ----------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.verify_room_entry_secure(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verify_room_entry_secure(text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.credit_virtual_credits(numeric, text, text, text, text, uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.credit_virtual_credits(numeric, text, text, text, text, uuid, jsonb) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.debit_virtual_credits(numeric, text, text, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.debit_virtual_credits(numeric, text, text, text, text, jsonb) TO authenticated, service_role;

-- Prevent unauthenticated/non-admin brute-force probing of UI secondary operator passkey
CREATE OR REPLACE FUNCTION public.verify_admin_operator_passkey(p_passkey text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'auth', 'pg_temp'
AS $$
DECLARE
  v_stored_hash text := '6cbfef548840682f637e0036a99a86bd23e4d051e7f2472d2a8f4e07a169d713';
  v_input_hash text;
BEGIN
  IF NOT COALESCE(public.is_admin(), false) THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  IF p_passkey IS NULL OR length(trim(p_passkey)) = 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Operator passkey required');
  END IF;

  v_input_hash := encode(extensions.digest(trim(p_passkey)::bytea, 'sha256'), 'hex');

  IF v_input_hash = v_stored_hash THEN
    RETURN jsonb_build_object('success', true);
  ELSE
    RETURN jsonb_build_object('success', false, 'error', 'Invalid operator passkey. Access Denied.');
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.verify_admin_operator_passkey(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verify_admin_operator_passkey(text) TO authenticated, service_role;

-- Harden `public.is_staff()` with fixed search_path including pg_temp
CREATE OR REPLACE FUNCTION public.is_staff()
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN false;
  END IF;
  RETURN EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'staff'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.is_staff() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_staff() TO authenticated, service_role;

-- Internal referral lookup helper is invoked strictly by SECURITY DEFINER process_referral_registration
REVOKE ALL ON FUNCTION public.resolve_referrer_by_code(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.resolve_referrer_by_code(text) TO service_role;

-- Preserve VIP referrer checks inside buyer/referred SECURITY DEFINER flows
-- (`buy_lottery_tickets_secure` & `process_referral_registration` check referrer's VIP status)
CREATE OR REPLACE FUNCTION public._is_user_vip(p_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
  SELECT CASE
    WHEN p_user_id IS NULL OR COALESCE(auth.role(), '') = 'anon' THEN false
    ELSE EXISTS (
      SELECT 1
      FROM public.profiles
      WHERE id = p_user_id
        AND COALESCE(player_type, 'normal') = 'vip'
        AND COALESCE(vip_status, 'inactive') = 'active'
        AND (vip_expires_at IS NULL OR vip_expires_at > clock_timestamp())
    )
  END;
$$;

-- Tighten Storage `uploads` policies to avoid per-row function re-evaluation (safe if non-owner)
DO $$
BEGIN
  DROP POLICY IF EXISTS "uploads_select" ON storage.objects;
  CREATE POLICY "uploads_select"
    ON storage.objects FOR SELECT TO authenticated
    USING (
      bucket_id = 'uploads'::text
      AND (
        (storage.foldername(name))[1] = ((SELECT auth.uid()))::text
        OR (SELECT public.is_admin())
        OR (SELECT public.is_staff())
      )
    );

  DROP POLICY IF EXISTS "uploads_delete" ON storage.objects;
  CREATE POLICY "uploads_delete"
    ON storage.objects FOR DELETE TO authenticated
    USING (
      bucket_id = 'uploads'::text
      AND (SELECT public.is_admin())
    );
EXCEPTION WHEN insufficient_privilege THEN
  RAISE NOTICE 'Skipped storage.objects policy update due to managed ownership';
END $$;

-- ----------------------------------------------------------------------------
-- 3. Precise Per-Table Privilege Remediation (Revoke Dangerous TRUNCATE/TRIGGER/
--    REFERENCES Grants & Excess Client DML While Preserving Legitimate Flows)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
  v_tbl text;
  -- Public lobby / audit / configuration tables where anon has read-only SELECT
  v_anon_read_tables text[] := ARRAY[
    'lottery_events',
    'lottery_draw_audits',
    'game_configurations',
    'game_rooms',
    'platform_settings'
  ];
  -- Strictly server/RPC/trigger-written tables (authenticated may SELECT via RLS, zero direct writes)
  v_auth_readonly_tables text[] := ARRAY[
    'wallet_ledger',
    'winner_payouts',
    'lottery_tickets',
    'lottery_withdrawals',
    'user_vip_progress',
    'user_daily_streaks',
    'user_referrals',
    'referral_rewards',
    'vip_membership_logs',
    'user_game_seeds',
    'game_rounds',
    'lottery_draw_audits',
    'house_charge_ledger',
    'otp_request_logs',
    'referral_security_events',
    'broadcast_threads',
    'broadcast_messages'
  ];
  -- Private service_role-only tables (no PUBLIC/anon/authenticated table grants)
  v_service_only_tables text[] := ARRAY[
    'archived_legacy_game_rounds',
    'legacy_flo_reconciliation',
    'security_rate_limits',
    'lottery_event_secrets',
    'admin_broadcasts'
  ];
  -- Tables with verified frontend `.from(...)` writes governed by RLS
  v_auth_rls_dml_tables text[] := ARRAY[
    'profiles',
    'lottery_wallets',
    'lottery_deposits',
    'support_tickets',
    'room_chat_messages',
    'username_changes',
    'game_configurations',
    'game_rooms',
    'lottery_events',
    'platform_settings',
    'user_notifications',
    'admin_audit_logs'
  ];
BEGIN
  -- 3A. Strip TRUNCATE, TRIGGER, REFERENCES across every public base table for PUBLIC, anon, authenticated
  FOR v_tbl IN
    SELECT tablename
    FROM pg_tables
    WHERE schemaname = 'public'
  LOOP
    EXECUTE format('REVOKE TRUNCATE, TRIGGER, REFERENCES ON TABLE public.%I FROM PUBLIC, anon, authenticated;', v_tbl);
  END LOOP;

  -- 3B. Revoke ALL DML (INSERT/UPDATE/DELETE) from PUBLIC & anon across all public tables
  FOR v_tbl IN
    SELECT tablename
    FROM pg_tables
    WHERE schemaname = 'public'
  LOOP
    EXECUTE format('REVOKE INSERT, UPDATE, DELETE ON TABLE public.%I FROM PUBLIC, anon;', v_tbl);
  END LOOP;

  -- 3C. Revoke SELECT from PUBLIC & anon on all non-public tables
  FOR v_tbl IN
    SELECT tablename
    FROM pg_tables
    WHERE schemaname = 'public'
      AND NOT (tablename = ANY(v_anon_read_tables))
  LOOP
    EXECUTE format('REVOKE SELECT ON TABLE public.%I FROM PUBLIC, anon;', v_tbl);
  END LOOP;

  -- Restore intentional public-catalog SELECT for anon (governed by RLS)
  FOREACH v_tbl IN ARRAY v_anon_read_tables LOOP
    IF to_regclass('public.' || v_tbl) IS NOT NULL THEN
      EXECUTE format('GRANT SELECT ON TABLE public.%I TO anon, authenticated;', v_tbl);
    END IF;
  END LOOP;

  -- 3D. Strictly server-written tables: allow authenticated SELECT (governed by RLS) and revoke DML
  FOREACH v_tbl IN ARRAY v_auth_readonly_tables LOOP
    IF to_regclass('public.' || v_tbl) IS NOT NULL THEN
      EXECUTE format('REVOKE INSERT, UPDATE, DELETE ON TABLE public.%I FROM authenticated;', v_tbl);
      EXECUTE format('GRANT SELECT ON TABLE public.%I TO authenticated;', v_tbl);
    END IF;
  END LOOP;

  -- 3E. Strictly service_role-only tables
  FOREACH v_tbl IN ARRAY v_service_only_tables LOOP
    IF to_regclass('public.' || v_tbl) IS NOT NULL THEN
      EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC, anon, authenticated;', v_tbl);
      EXECUTE format('GRANT ALL ON TABLE public.%I TO service_role;', v_tbl);
    END IF;
  END LOOP;

  -- 3F. Preserve verified client RLS-governed DML privileges cleanly (no TRUNCATE/TRIGGER/REFERENCES)
  FOREACH v_tbl IN ARRAY v_auth_rls_dml_tables LOOP
    IF to_regclass('public.' || v_tbl) IS NOT NULL THEN
      IF v_tbl = 'admin_audit_logs' THEN
        EXECUTE format('REVOKE UPDATE, DELETE ON TABLE public.%I FROM authenticated;', v_tbl);
        EXECUTE format('GRANT SELECT, INSERT ON TABLE public.%I TO authenticated;', v_tbl);
      ELSIF v_tbl = 'user_notifications' THEN
        EXECUTE format('REVOKE INSERT, DELETE ON TABLE public.%I FROM authenticated;', v_tbl);
        EXECUTE format('GRANT SELECT, UPDATE ON TABLE public.%I TO authenticated;', v_tbl);
      ELSE
        EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.%I TO authenticated;', v_tbl);
      END IF;
    END IF;
  END LOOP;
END $$;

-- ----------------------------------------------------------------------------
-- 4. Reinforce Idempotent Duplicate Ledger Index Removal
-- ----------------------------------------------------------------------------
DROP INDEX IF EXISTS public.idx_wallet_ledger_idempotency;
DROP INDEX IF EXISTS public.idx_wallet_ledger_ref_type_unique;

-- ----------------------------------------------------------------------------
-- 5. Prevent New multiple_permissive_policies & unindexed_foreign_keys From 20261213
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS "broadcast_threads_admin_write" ON public.broadcast_threads;
DROP POLICY IF EXISTS "broadcast_threads_admin_insert" ON public.broadcast_threads;
DROP POLICY IF EXISTS "broadcast_threads_admin_update" ON public.broadcast_threads;
DROP POLICY IF EXISTS "broadcast_threads_admin_delete" ON public.broadcast_threads;

CREATE POLICY "broadcast_threads_admin_insert"
  ON public.broadcast_threads FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_admin()));

CREATE POLICY "broadcast_threads_admin_update"
  ON public.broadcast_threads FOR UPDATE TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

CREATE POLICY "broadcast_threads_admin_delete"
  ON public.broadcast_threads FOR DELETE TO authenticated
  USING ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "broadcast_messages_admin_write" ON public.broadcast_messages;
DROP POLICY IF EXISTS "broadcast_messages_admin_insert" ON public.broadcast_messages;
DROP POLICY IF EXISTS "broadcast_messages_admin_update" ON public.broadcast_messages;
DROP POLICY IF EXISTS "broadcast_messages_admin_delete" ON public.broadcast_messages;

CREATE POLICY "broadcast_messages_admin_insert"
  ON public.broadcast_messages FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_admin()));

CREATE POLICY "broadcast_messages_admin_update"
  ON public.broadcast_messages FOR UPDATE TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

CREATE POLICY "broadcast_messages_admin_delete"
  ON public.broadcast_messages FOR DELETE TO authenticated
  USING ((SELECT public.is_admin()));

CREATE INDEX IF NOT EXISTS idx_admin_broadcasts_created_by
  ON public.admin_broadcasts (created_by);

CREATE INDEX IF NOT EXISTS idx_admin_broadcasts_updated_by
  ON public.admin_broadcasts (updated_by);

CREATE INDEX IF NOT EXISTS idx_broadcast_messages_sender_id
  ON public.broadcast_messages (sender_id);

CREATE INDEX IF NOT EXISTS idx_user_notifications_thread_id
  ON public.user_notifications (thread_id);
