-- ============================================================================
-- Migration: 20261207_gotrue_before_user_created_hook.sql
-- Purpose:
--   Add Supabase Auth Before-User-Created Postgres Hook to block direct GoTrue
--   /auth/v1/signup and /auth/v1/otp bypasses targeting @earnflow.in,
--   qa_auth_*, rt_probe_*, e2e_*, .test, .invalid, .local, or disposable domains
--   before any user row or outbound SMTP confirmation email is created.
--   Reuses existing public._validate_otp_recipient_email, public._mask_email,
--   and public.otp_request_logs without touching legitimate user auth.
-- Reversible:
--   Disable hook_before_user_created_enabled in Supabase Auth config and
--   DROP FUNCTION IF EXISTS public.hook_before_user_created_otp_guard(jsonb);
-- ============================================================================

CREATE OR REPLACE FUNCTION public.hook_before_user_created_otp_guard(event jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_email text := lower(trim(COALESCE(event->'user'->>'email', '')));
  v_confirmed_at text := NULLIF(trim(COALESCE(event->'user'->>'email_confirmed_at', event->'user'->>'confirmed_at', '')), '');
  v_ip text := trim(COALESCE(event->'metadata'->>'ip_address', ''));
  v_at integer;
  v_domain text := '';
  v_validation jsonb;
  v_masked text;
  v_email_hash text;
  v_ip_hash text;
BEGIN
  -- If no email present (e.g., phone-only or non-email provider), allow GoTrue default handling
  IF v_email = '' THEN
    RETURN '{}'::jsonb;
  END IF;

  v_at := position('@' IN v_email);
  IF v_at > 1 THEN
    v_domain := substring(v_email FROM v_at + 1);
  END IF;

  -- Allow isolated pre-confirmed administrative QA users on @earnflow-qa.invalid
  -- (Admin API createUser with email_confirm=true emits ZERO SMTP emails).
  -- Public /auth/v1/signup cannot set email_confirmed_at so unconfirmed signups still block below.
  IF v_domain = 'earnflow-qa.invalid' AND v_confirmed_at IS NOT NULL THEN
    RETURN '{}'::jsonb;
  END IF;

  v_validation := public._validate_otp_recipient_email(v_email);
  IF COALESCE((v_validation->>'blocked')::boolean, false) THEN
    v_masked := public._mask_email(v_email);
    v_email_hash := encode(sha256(convert_to(v_email, 'UTF8')), 'hex');
    v_ip_hash := CASE
      WHEN v_ip <> '' THEN encode(sha256(convert_to(v_ip, 'UTF8')), 'hex')
      ELSE NULL
    END;

    INSERT INTO public.otp_request_logs (
      email_masked, email_hash, operation_type, idempotency_key, source_env,
      client_ip_hash, triggering_service, delivery_status, failure_category,
      rate_limit_decision, cooldown_remaining_seconds, error_detail
    ) VALUES (
      v_masked, v_email_hash, 'signup', NULL, 'production',
      v_ip_hash, 'supabase_hook_before_user_created', 'blocked_synthetic',
      COALESCE(v_validation->>'category', 'synthetic_or_unroutable_domain'),
      COALESCE(v_validation->>'reason_code', 'GOTRUE_HOOK_BLOCKED'),
      0,
      COALESCE(v_validation->>'message', 'Prohibited recipient address blocked at GoTrue hook.')
    );

    RETURN jsonb_build_object(
      'error', jsonb_build_object(
        'http_code', 403,
        'message', COALESCE(v_validation->>'message', 'This email address is not eligible for registration.')
      )
    );
  END IF;

  RETURN '{}'::jsonb;
END;
$$;

REVOKE ALL ON FUNCTION public.hook_before_user_created_otp_guard(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.hook_before_user_created_otp_guard(jsonb) TO supabase_auth_admin, service_role;
