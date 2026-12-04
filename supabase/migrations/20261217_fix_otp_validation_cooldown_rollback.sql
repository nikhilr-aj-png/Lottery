-- ============================================================================
-- Migration: 20261217_fix_otp_validation_cooldown_rollback.sql
-- Purpose:
--   When auth-otp-gateway calls request_otp_dispatch_guard before invoking
--   Supabase GoTrue, a 60s cooldown bucket and hourly/IP rate-limit counters
--   are reserved upfront. If GoTrue rejects the request BEFORE sending any
--   email (e.g. validation_error, already_registered, permanent_auth_error),
--   finalize_otp_dispatch_log must release the 60s cooldown bucket and refund
--   the unused hourly/IP hit counters so users are not locked out for 60s
--   after fixing a password or email typo.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.finalize_otp_dispatch_log(
  p_log_id uuid,
  p_status text,
  p_provider_message_id text DEFAULT NULL,
  p_error_detail text DEFAULT NULL,
  p_failure_category text DEFAULT NULL,
  p_retry_count integer DEFAULT 0
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_status text := lower(trim(coalesce(p_status, 'allowed_dispatched')));
  v_stage text;
  v_clean_err text;
  v_clean_cat text := NULLIF(left(trim(coalesce(p_failure_category, '')), 80), '');
  v_log record;
  v_group text;
  v_cooldown_key text;
  v_hourly_key text;
  v_ip_key text;
  v_should_release_cooldown boolean := false;
BEGIN
  IF p_log_id IS NULL THEN
    RETURN;
  END IF;

  IF v_status NOT IN (
    'allowed_dispatched',
    'provider_accepted',
    'smtp_handoff_attempted',
    'delivery_status_unknown',
    'delivery_confirmed',
    'bounce_received',
    'provider_failed',
    'blocked_rate_limit'
  ) THEN
    v_status := 'provider_failed';
  END IF;

  -- Never represent synchronous GoTrue HTTP 200 acceptance as confirmed inbox delivery
  v_stage := CASE
    WHEN v_status IN ('allowed_dispatched', 'provider_accepted', 'smtp_handoff_attempted', 'delivery_status_unknown')
      THEN 'delivery_status_unknown'
    WHEN v_status = 'delivery_confirmed' THEN 'delivery_confirmed'
    WHEN v_status = 'bounce_received' THEN 'bounce_received'
    WHEN v_status = 'blocked_rate_limit' THEN 'blocked_before_dispatch'
    ELSE 'provider_rejected'
  END;

  v_clean_err := NULLIF(left(regexp_replace(coalesce(p_error_detail, ''), '\m[0-9]{6}\M', '******', 'g'), 300), '');

  v_should_release_cooldown := (
    v_status = 'provider_failed'
    AND v_clean_cat IN ('validation_error', 'already_registered', 'permanent_auth_error')
  );

  SELECT email_hash, operation_type, client_ip_hash
  INTO v_log
  FROM public.otp_request_logs
  WHERE id = p_log_id;

  UPDATE public.otp_request_logs
  SET
    delivery_status = v_status,
    delivery_stage = v_stage,
    provider_message_id = coalesce(NULLIF(left(trim(coalesce(p_provider_message_id, '')), 120), ''), provider_message_id),
    error_detail = coalesce(v_clean_err, error_detail),
    failure_category = coalesce(v_clean_cat, failure_category),
    cooldown_remaining_seconds = CASE
      WHEN v_should_release_cooldown THEN 0
      ELSE cooldown_remaining_seconds
    END,
    retry_count = GREATEST(0, coalesce(p_retry_count, 0)),
    updated_at = now()
  WHERE id = p_log_id;

  -- Release the 60s cooldown and refund hourly/IP hit counters when GoTrue rejected
  -- the request client-side before sending any email.
  IF FOUND AND v_should_release_cooldown AND v_log.email_hash IS NOT NULL THEN
    v_group := CASE
      WHEN v_log.operation_type IN ('signup', 'resend_signup') THEN 'signup_otp'
      ELSE v_log.operation_type
    END;

    v_cooldown_key := 'otp_cd:' || v_group || ':' || v_log.email_hash;
    v_hourly_key := 'otp_hr:' || v_log.email_hash;
    v_ip_key := CASE
      WHEN coalesce(v_log.client_ip_hash, '') <> '' THEN 'otp_ip:' || v_log.client_ip_hash
      ELSE NULL
    END;

    DELETE FROM public.security_rate_limits
    WHERE bucket_key = v_cooldown_key;

    UPDATE public.security_rate_limits
    SET hit_count = GREATEST(0, hit_count - 1),
        updated_at = now()
    WHERE bucket_key = v_hourly_key;

    IF v_ip_key IS NOT NULL THEN
      UPDATE public.security_rate_limits
      SET hit_count = GREATEST(0, hit_count - 1),
          updated_at = now()
      WHERE bucket_key = v_ip_key;
    END IF;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.finalize_otp_dispatch_log(uuid, text, text, text, text, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.finalize_otp_dispatch_log(uuid, text, text, text, text, integer) TO service_role;
