-- ============================================================================
-- Migration: 20261208_harden_otp_rpc_privileges_and_auth.sql
-- Purpose:
--   1. Fix NULL-vulnerable authorization check in public.admin_get_otp_security_summary()
--      by enforcing public.is_admin() with SQLSTATE 42501 while preserving the exact
--      function contract, search_path, ownership, and SECURITY DEFINER behavior.
--   2. Revoke default/anon EXECUTE grants on public.admin_get_otp_security_summary()
--      and restrict it to authenticated and service_role.
--   3. Restrict internal OTP dispatch RPCs (request_otp_dispatch_guard and
--      finalize_otp_dispatch_log) exclusively to service_role.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Harden Admin Summary Authorization (preserve Production contract)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_get_otp_security_summary()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_recent jsonb;
  v_counts jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized'
      USING ERRCODE = '42501';
  END IF;

  SELECT coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_counts
  FROM (
    SELECT delivery_status, count(*)::int AS total
    FROM public.otp_request_logs
    WHERE created_at >= now() - interval '7 days'
    GROUP BY delivery_status
    ORDER BY total DESC
  ) t;

  SELECT coalesce(jsonb_agg(row_to_json(r)), '[]'::jsonb)
  INTO v_recent
  FROM (
    SELECT id, email_masked, operation_type, source_env, triggering_service,
           delivery_status, failure_category, retry_count, rate_limit_decision,
           cooldown_remaining_seconds, created_at
    FROM public.otp_request_logs
    ORDER BY created_at DESC
    LIMIT 50
  ) r;

  RETURN jsonb_build_object(
    'last_7_days_counts', v_counts,
    'recent_events', v_recent
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 2. Harden Admin Summary RPC Privileges
-- ----------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.admin_get_otp_security_summary()
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.admin_get_otp_security_summary()
TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Restrict Internal OTP RPCs to service_role Only
-- ----------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.request_otp_dispatch_guard(
  text, text, text, text, text, text, boolean
)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.request_otp_dispatch_guard(
  text, text, text, text, text, text, boolean
)
TO service_role;

REVOKE ALL ON FUNCTION public.finalize_otp_dispatch_log(
  uuid, text, text, text, text, integer
)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.finalize_otp_dispatch_log(
  uuid, text, text, text, text, integer
)
TO service_role;
