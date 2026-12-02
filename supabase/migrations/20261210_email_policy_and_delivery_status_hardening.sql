-- ============================================================================
-- Migration: 20261210_email_policy_and_delivery_status_hardening.sql
-- Purpose:
--   1. Centralize normalized recipient email validation in PostgreSQL
--      (single Gmail outbound identity: earnflow.user@gmail.com; no @earnflow.in
--      mailboxes exist; block @earnflow.in, subdomains, +alias synthetic probes,
--      and reserved/disposable domains).
--   2. Remove false delivery assumptions in public.otp_request_logs by tracking
--      explicit delivery_stage transitions:
--        request_accepted -> auth_provider_accepted -> smtp_handoff_attempted
--        -> delivery_status_unknown (default after synchronous GoTrue HTTP 200)
--        -> delivery_confirmed / bounce_received / provider_rejected /
--           blocked_before_dispatch / dry_run_sandbox
--   3. Preserve 20261208 privilege & is_admin() hardening and 20261209 isolation
--      without altering any legacy auth.users or historical records.
--   4. Prevent new support_tickets or platform_settings.supportEmail records
--      from storing nonexistent @earnflow.in addresses.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Harden Centralized Recipient Validation Function (Single Source of Truth)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._validate_otp_recipient_email(p_email text)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_clean text := lower(trim(coalesce(p_email, '')));
  v_at integer;
  v_local text;
  v_base_local text;
  v_domain text;
BEGIN
  IF v_clean = '' OR v_clean !~ '^[a-z0-9.!#$%&''*+/=?^_`{|}~-]+@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$' THEN
    RETURN jsonb_build_object(
      'blocked', true,
      'reason_code', 'INVALID_EMAIL_FORMAT',
      'category', 'permanent_invalid_email',
      'message', 'Please enter a valid email address.'
    );
  END IF;

  v_at := position('@' IN v_clean);
  v_local := substring(v_clean FROM 1 FOR v_at - 1);
  v_base_local := split_part(v_local, '+', 1);
  v_domain := substring(v_clean FROM v_at + 1);

  -- Block earnflow.in and any subdomain (no MX / inbound email hosting configured)
  IF v_domain = 'earnflow.in' OR v_domain LIKE '%.earnflow.in' THEN
    RETURN jsonb_build_object(
      'blocked', true,
      'reason_code', 'UNROUTABLE_PLATFORM_DOMAIN',
      'category', 'synthetic_or_unroutable_domain',
      'message', 'Email addresses ending in @earnflow.in do not have an active mailbox and cannot receive emails. Please use your personal email address (e.g., Gmail or Outlook).'
    );
  END IF;

  -- Block known synthetic QA/probe prefixes (including +subaddress variants)
  IF v_local ~ '^(qa_auth|rt_probe|e2e_|test_probe|probe_|synthetic_)'
     OR v_base_local ~ '^(qa_auth|rt_probe|e2e_|test_probe|probe_|synthetic_)' THEN
    RETURN jsonb_build_object(
      'blocked', true,
      'reason_code', 'SYNTHETIC_QA_PREFIX_BLOCKED',
      'category', 'synthetic_qa_address',
      'message', 'Automated QA/probe test addresses are blocked from receiving emails.'
    );
  END IF;

  IF v_domain ~ '\.(test|invalid|local|localhost|example)$'
     OR v_domain IN (
       'example.com', 'example.org', 'example.net',
       'earnflow.test', 'earnflow-e2e.test',
       'mailinator.com', 'yopmail.com', 'guerrillamail.com', '10minutemail.com'
     ) THEN
    RETURN jsonb_build_object(
      'blocked', true,
      'reason_code', 'RESERVED_OR_DISPOSABLE_DOMAIN',
      'category', 'synthetic_or_disposable_domain',
      'message', 'Test or disposable email domains cannot receive platform emails.'
    );
  END IF;

  RETURN jsonb_build_object(
    'blocked', false,
    'clean_email', v_clean
  );
END;
$$;

REVOKE ALL ON FUNCTION public._validate_otp_recipient_email(text) FROM PUBLIC;

-- Reusable public-safe validation RPC for authenticated admin/support workflows
CREATE OR REPLACE FUNCTION public.validate_platform_email_recipient(p_email text)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT public._validate_otp_recipient_email(p_email);
$$;

REVOKE ALL ON FUNCTION public.validate_platform_email_recipient(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validate_platform_email_recipient(text) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Explicit Delivery Stages in public.otp_request_logs (No False Confirmation)
-- ----------------------------------------------------------------------------
ALTER TABLE public.otp_request_logs
  ADD COLUMN IF NOT EXISTS delivery_stage text NOT NULL DEFAULT 'request_accepted',
  ADD COLUMN IF NOT EXISTS email_provider text NOT NULL DEFAULT 'supabase_gotrue_gmail_smtp',
  ADD COLUMN IF NOT EXISTS sender_address text NOT NULL DEFAULT 'earnflow.user@gmail.com';

DO $$
DECLARE
  v_conname text;
BEGIN
  FOR v_conname IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.otp_request_logs'::regclass
      AND contype = 'c'
      AND (
        pg_get_constraintdef(oid) LIKE '%delivery_status%'
        OR pg_get_constraintdef(oid) LIKE '%delivery_stage%'
      )
  LOOP
    EXECUTE format('ALTER TABLE public.otp_request_logs DROP CONSTRAINT IF EXISTS %I', v_conname);
  END LOOP;
END $$;

ALTER TABLE public.otp_request_logs
  ADD CONSTRAINT otp_request_logs_delivery_status_check CHECK (
    delivery_status IN (
      'allowed_dispatched',
      'provider_accepted',
      'smtp_handoff_attempted',
      'delivery_status_unknown',
      'delivery_confirmed',
      'bounce_received',
      'blocked_synthetic',
      'blocked_cooldown',
      'blocked_rate_limit',
      'dedup_replayed',
      'provider_failed',
      'dry_run_sandbox'
    )
  ),
  ADD CONSTRAINT otp_request_logs_delivery_stage_check CHECK (
    delivery_stage IN (
      'request_accepted',
      'auth_provider_accepted',
      'smtp_handoff_attempted',
      'delivery_confirmed',
      'bounce_received',
      'delivery_status_unknown',
      'blocked_before_dispatch',
      'provider_rejected',
      'dry_run_sandbox'
    )
  );

-- Backfill delivery_stage accurately on historical rows without falsifying confirmation
UPDATE public.otp_request_logs
SET delivery_stage = CASE
  WHEN delivery_status = 'allowed_dispatched' THEN 'delivery_status_unknown'
  WHEN delivery_status IN ('provider_accepted', 'smtp_handoff_attempted', 'delivery_confirmed', 'bounce_received', 'delivery_status_unknown') THEN delivery_status
  WHEN delivery_status = 'provider_failed' THEN 'provider_rejected'
  WHEN delivery_status = 'dry_run_sandbox' THEN 'dry_run_sandbox'
  ELSE 'blocked_before_dispatch'
END
WHERE delivery_stage IS DISTINCT FROM CASE
  WHEN delivery_status = 'allowed_dispatched' THEN 'delivery_status_unknown'
  WHEN delivery_status IN ('provider_accepted', 'smtp_handoff_attempted', 'delivery_confirmed', 'bounce_received', 'delivery_status_unknown') THEN delivery_status
  WHEN delivery_status = 'provider_failed' THEN 'provider_rejected'
  WHEN delivery_status = 'dry_run_sandbox' THEN 'dry_run_sandbox'
  ELSE 'blocked_before_dispatch'
END;

-- ----------------------------------------------------------------------------
-- 3. Update Dispatch Guard, Finalizer, Summary & Hook (Preserve 20261208 ACLs)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.request_otp_dispatch_guard(
  p_email text,
  p_operation text DEFAULT 'signup',
  p_idempotency_key text DEFAULT NULL,
  p_source_env text DEFAULT 'production',
  p_client_fp text DEFAULT NULL,
  p_trigger_source text DEFAULT 'web_client',
  p_dry_run boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_now timestamptz := now();
  v_clean text := lower(trim(coalesce(p_email, '')));
  v_op text := lower(trim(coalesce(p_operation, 'signup')));
  v_env text := lower(trim(coalesce(p_source_env, 'production')));
  v_trigger text := left(coalesce(nullif(trim(p_trigger_source), ''), 'web_client'), 64);
  v_idem text := NULLIF(left(trim(coalesce(p_idempotency_key, '')), 120), '');
  v_masked text;
  v_email_hash text;
  v_client_hash text;
  v_validation jsonb;
  v_existing_log uuid;
  v_log_id uuid;
  v_group text;
  v_cooldown_key text;
  v_hourly_key text;
  v_ip_key text;
  v_rec record;
  v_remaining integer;
  v_cooldown_secs constant integer := 60;
  v_hourly_cap constant integer := 5;
  v_hourly_window constant integer := 3600;
  v_client_cap constant integer := 8;
  v_client_window constant integer := 900;
BEGIN
  IF v_op NOT IN ('signup', 'resend_signup', 'recovery', 'login_otp') THEN
    v_op := 'signup';
  END IF;

  v_masked := public._mask_email(v_clean);
  v_email_hash := encode(sha256(convert_to(v_clean, 'UTF8')), 'hex');
  v_client_hash := CASE
    WHEN coalesce(trim(p_client_fp), '') <> ''
      THEN encode(sha256(convert_to(trim(p_client_fp), 'UTF8')), 'hex')
    ELSE NULL
  END;

  PERFORM pg_advisory_xact_lock(hashtext('otp_guard:' || v_email_hash));

  -- 1. Validate email format and block synthetic / @earnflow.in / test domains
  v_validation := public._validate_otp_recipient_email(v_clean);
  IF coalesce((v_validation->>'blocked')::boolean, false) THEN
    INSERT INTO public.otp_request_logs (
      email_masked, email_hash, operation_type, idempotency_key, source_env,
      client_ip_hash, triggering_service, delivery_status, delivery_stage,
      failure_category, rate_limit_decision, cooldown_remaining_seconds, error_detail
    ) VALUES (
      v_masked, v_email_hash, v_op, NULL, v_env,
      v_client_hash, v_trigger, 'blocked_synthetic', 'blocked_before_dispatch',
      v_validation->>'category', v_validation->>'reason_code', 0, v_validation->>'message'
    ) RETURNING id INTO v_log_id;

    RETURN jsonb_build_object(
      'allowed', false,
      'log_id', v_log_id,
      'delivery_stage', 'blocked_before_dispatch',
      'reason_code', v_validation->>'reason_code',
      'retry_after_seconds', 0,
      'error', v_validation->>'message'
    );
  END IF;

  -- 2. Strict Environment Isolation: Never allow QA/sandbox/CI tests to trigger SMTP
  IF p_dry_run OR v_env IN ('qa', 'test', 'sandbox', 'ci') THEN
    INSERT INTO public.otp_request_logs (
      email_masked, email_hash, operation_type, idempotency_key, source_env,
      client_ip_hash, triggering_service, delivery_status, delivery_stage,
      failure_category, rate_limit_decision, cooldown_remaining_seconds, error_detail
    ) VALUES (
      v_masked, v_email_hash, v_op, NULL, v_env,
      v_client_hash, v_trigger, 'dry_run_sandbox', 'dry_run_sandbox',
      'qa_sandbox_isolated', 'QA_SANDBOX_ISOLATED', 0, 'Sandbox/QA mode intercepted OTP before SMTP dispatch.'
    ) RETURNING id INTO v_log_id;

    RETURN jsonb_build_object(
      'allowed', false,
      'sandbox', true,
      'log_id', v_log_id,
      'delivery_stage', 'dry_run_sandbox',
      'reason_code', 'QA_SANDBOX_ISOLATED',
      'retry_after_seconds', 0,
      'masked_email', v_masked,
      'error', 'QA/Sandbox mode active: external OTP email dispatch suppressed.'
    );
  END IF;

  -- 3. Idempotency deduplication within 180 seconds
  IF v_idem IS NOT NULL THEN
    SELECT id INTO v_existing_log
    FROM public.otp_request_logs
    WHERE idempotency_key = v_idem
      AND delivery_status IN ('allowed_dispatched', 'provider_accepted', 'smtp_handoff_attempted', 'delivery_status_unknown', 'delivery_confirmed')
      AND created_at > (v_now - interval '180 seconds')
    LIMIT 1;

    IF v_existing_log IS NOT NULL THEN
      INSERT INTO public.otp_request_logs (
        email_masked, email_hash, operation_type, idempotency_key, source_env,
        client_ip_hash, triggering_service, delivery_status, delivery_stage,
        failure_category, rate_limit_decision, cooldown_remaining_seconds, error_detail
      ) VALUES (
        v_masked, v_email_hash, v_op, NULL, v_env,
        v_client_hash, v_trigger, 'dedup_replayed', 'blocked_before_dispatch',
        'duplicate_idempotency_key', 'DUPLICATE_REQUEST_IDEMPOTENT', 60, 'Duplicate request suppressed via idempotency key.'
      ) RETURNING id INTO v_log_id;

      RETURN jsonb_build_object(
        'allowed', false,
        'deduplicated', true,
        'log_id', v_log_id,
        'delivery_stage', 'blocked_before_dispatch',
        'reason_code', 'DUPLICATE_REQUEST_IDEMPOTENT',
        'retry_after_seconds', 60,
        'error', 'Verification request already in progress. Please wait before requesting another code.'
      );
    END IF;
  END IF;

  v_group := CASE
    WHEN v_op IN ('signup', 'resend_signup') THEN 'signup_otp'
    ELSE v_op
  END;

  v_cooldown_key := 'otp_cd:' || v_group || ':' || v_email_hash;
  v_hourly_key := 'otp_hr:' || v_email_hash;
  v_ip_key := CASE WHEN v_client_hash IS NOT NULL THEN 'otp_ip:' || v_client_hash ELSE NULL END;

  -- 4. Check 60s per-email+flow cooldown
  SELECT * INTO v_rec FROM public.security_rate_limits WHERE bucket_key = v_cooldown_key;
  IF FOUND AND v_rec.window_started_at + make_interval(secs => v_cooldown_secs) > v_now THEN
    v_remaining := GREATEST(1, ceil(EXTRACT(EPOCH FROM (v_rec.window_started_at + make_interval(secs => v_cooldown_secs) - v_now)))::integer);

    INSERT INTO public.otp_request_logs (
      email_masked, email_hash, operation_type, idempotency_key, source_env,
      client_ip_hash, triggering_service, delivery_status, delivery_stage,
      failure_category, rate_limit_decision, cooldown_remaining_seconds, error_detail
    ) VALUES (
      v_masked, v_email_hash, v_op, NULL, v_env,
      v_client_hash, v_trigger, 'blocked_cooldown', 'blocked_before_dispatch',
      'cooldown_active', 'COOLDOWN_ACTIVE', v_remaining, 'Wait ' || v_remaining || 's cooldown before next OTP.'
    ) RETURNING id INTO v_log_id;

    RETURN jsonb_build_object(
      'allowed', false,
      'log_id', v_log_id,
      'delivery_stage', 'blocked_before_dispatch',
      'reason_code', 'COOLDOWN_ACTIVE',
      'retry_after_seconds', v_remaining,
      'error', 'Please wait ' || v_remaining || ' seconds before requesting another verification code.'
    );
  END IF;

  -- 5. Check per-email hourly cap (5 sends / 3600s)
  SELECT * INTO v_rec FROM public.security_rate_limits WHERE bucket_key = v_hourly_key;
  IF FOUND AND v_rec.window_started_at + make_interval(secs => v_hourly_window) > v_now AND v_rec.hit_count >= v_hourly_cap THEN
    v_remaining := GREATEST(1, ceil(EXTRACT(EPOCH FROM (v_rec.window_started_at + make_interval(secs => v_hourly_window) - v_now)))::integer);

    INSERT INTO public.otp_request_logs (
      email_masked, email_hash, operation_type, idempotency_key, source_env,
      client_ip_hash, triggering_service, delivery_status, delivery_stage,
      failure_category, rate_limit_decision, cooldown_remaining_seconds, error_detail
    ) VALUES (
      v_masked, v_email_hash, v_op, NULL, v_env,
      v_client_hash, v_trigger, 'blocked_rate_limit', 'blocked_before_dispatch',
      'email_hourly_cap_exceeded', 'EMAIL_RATE_LIMIT_EXCEEDED', v_remaining, 'Hourly OTP cap exceeded for recipient.'
    ) RETURNING id INTO v_log_id;

    RETURN jsonb_build_object(
      'allowed', false,
      'log_id', v_log_id,
      'delivery_stage', 'blocked_before_dispatch',
      'reason_code', 'EMAIL_RATE_LIMIT_EXCEEDED',
      'retry_after_seconds', v_remaining,
      'error', 'Too many verification code requests for this email. Please try again later.'
    );
  END IF;

  -- 6. Check per-client/IP 15-minute burst cap (8 sends / 900s)
  IF v_ip_key IS NOT NULL THEN
    SELECT * INTO v_rec FROM public.security_rate_limits WHERE bucket_key = v_ip_key;
    IF FOUND AND v_rec.window_started_at + make_interval(secs => v_client_window) > v_now AND v_rec.hit_count >= v_client_cap THEN
      v_remaining := GREATEST(1, ceil(EXTRACT(EPOCH FROM (v_rec.window_started_at + make_interval(secs => v_client_window) - v_now)))::integer);

      INSERT INTO public.otp_request_logs (
        email_masked, email_hash, operation_type, idempotency_key, source_env,
        client_ip_hash, triggering_service, delivery_status, delivery_stage,
        failure_category, rate_limit_decision, cooldown_remaining_seconds, error_detail
      ) VALUES (
        v_masked, v_email_hash, v_op, NULL, v_env,
        v_client_hash, v_trigger, 'blocked_rate_limit', 'blocked_before_dispatch',
        'client_ip_burst_exceeded', 'IP_RATE_LIMIT_EXCEEDED', v_remaining, 'Client/IP OTP burst limit exceeded.'
      ) RETURNING id INTO v_log_id;

      RETURN jsonb_build_object(
        'allowed', false,
        'log_id', v_log_id,
        'delivery_stage', 'blocked_before_dispatch',
        'reason_code', 'IP_RATE_LIMIT_EXCEEDED',
        'retry_after_seconds', v_remaining,
        'error', 'Too many OTP requests from this network or browser. Please wait a few minutes.'
      );
    END IF;
  END IF;

  -- 7. Record request_accepted atomically before GoTrue call
  INSERT INTO public.security_rate_limits (bucket_key, window_started_at, hit_count, blocked_until, updated_at)
  VALUES (v_cooldown_key, v_now, 1, v_now + make_interval(secs => v_cooldown_secs), v_now)
  ON CONFLICT (bucket_key) DO UPDATE
  SET window_started_at = v_now,
      hit_count = CASE
        WHEN security_rate_limits.window_started_at + make_interval(secs => v_cooldown_secs) <= v_now THEN 1
        ELSE security_rate_limits.hit_count + 1
      END,
      blocked_until = v_now + make_interval(secs => v_cooldown_secs),
      updated_at = v_now;

  INSERT INTO public.security_rate_limits (bucket_key, window_started_at, hit_count, blocked_until, updated_at)
  VALUES (v_hourly_key, v_now, 1, NULL, v_now)
  ON CONFLICT (bucket_key) DO UPDATE
  SET window_started_at = CASE
        WHEN security_rate_limits.window_started_at + make_interval(secs => v_hourly_window) <= v_now THEN v_now
        ELSE security_rate_limits.window_started_at
      END,
      hit_count = CASE
        WHEN security_rate_limits.window_started_at + make_interval(secs => v_hourly_window) <= v_now THEN 1
        ELSE security_rate_limits.hit_count + 1
      END,
      updated_at = v_now;

  IF v_ip_key IS NOT NULL THEN
    INSERT INTO public.security_rate_limits (bucket_key, window_started_at, hit_count, blocked_until, updated_at)
    VALUES (v_ip_key, v_now, 1, NULL, v_now)
    ON CONFLICT (bucket_key) DO UPDATE
    SET window_started_at = CASE
          WHEN security_rate_limits.window_started_at + make_interval(secs => v_client_window) <= v_now THEN v_now
          ELSE security_rate_limits.window_started_at
        END,
        hit_count = CASE
          WHEN security_rate_limits.window_started_at + make_interval(secs => v_client_window) <= v_now THEN 1
          ELSE security_rate_limits.hit_count + 1
        END,
        updated_at = v_now;
  END IF;

  INSERT INTO public.otp_request_logs (
    email_masked, email_hash, operation_type, idempotency_key, source_env,
    client_ip_hash, triggering_service, delivery_status, delivery_stage,
    failure_category, rate_limit_decision, cooldown_remaining_seconds, error_detail
  ) VALUES (
    v_masked, v_email_hash, v_op, v_idem, v_env,
    v_client_hash, v_trigger, 'allowed_dispatched', 'request_accepted',
    NULL, 'ALLOWED', v_cooldown_secs, NULL
  ) RETURNING id INTO v_log_id;

  RETURN jsonb_build_object(
    'allowed', true,
    'log_id', v_log_id,
    'delivery_stage', 'request_accepted',
    'reason_code', 'ALLOWED',
    'cooldown_seconds', v_cooldown_secs,
    'masked_email', v_masked
  );
END;
$$;

REVOKE ALL ON FUNCTION public.request_otp_dispatch_guard(text, text, text, text, text, text, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.request_otp_dispatch_guard(text, text, text, text, text, text, boolean) TO service_role;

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

  UPDATE public.otp_request_logs
  SET
    delivery_status = v_status,
    delivery_stage = v_stage,
    provider_message_id = coalesce(NULLIF(left(trim(coalesce(p_provider_message_id, '')), 120), ''), provider_message_id),
    error_detail = coalesce(v_clean_err, error_detail),
    failure_category = coalesce(NULLIF(left(trim(coalesce(p_failure_category, '')), 80), ''), failure_category),
    retry_count = GREATEST(0, coalesce(p_retry_count, 0)),
    updated_at = now()
  WHERE id = p_log_id;
END;
$$;

REVOKE ALL ON FUNCTION public.finalize_otp_dispatch_log(uuid, text, text, text, text, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.finalize_otp_dispatch_log(uuid, text, text, text, text, integer) TO service_role;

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
  v_stage_counts jsonb;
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

  SELECT coalesce(jsonb_agg(row_to_json(s)), '[]'::jsonb)
  INTO v_stage_counts
  FROM (
    SELECT delivery_stage, count(*)::int AS total
    FROM public.otp_request_logs
    WHERE created_at >= now() - interval '7 days'
    GROUP BY delivery_stage
    ORDER BY total DESC
  ) s;

  SELECT coalesce(jsonb_agg(row_to_json(r)), '[]'::jsonb)
  INTO v_recent
  FROM (
    SELECT id, email_masked, operation_type, source_env, triggering_service,
           delivery_status, delivery_stage, email_provider, sender_address,
           failure_category, retry_count, rate_limit_decision,
           cooldown_remaining_seconds, created_at
    FROM public.otp_request_logs
    ORDER BY created_at DESC
    LIMIT 50
  ) r;

  RETURN jsonb_build_object(
    'last_7_days_counts', v_counts,
    'last_7_days_delivery_stages', v_stage_counts,
    'recent_events', v_recent
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_otp_security_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_otp_security_summary() TO authenticated, service_role;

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
  IF v_email = '' THEN
    RETURN '{}'::jsonb;
  END IF;

  v_at := position('@' IN v_email);
  IF v_at > 1 THEN
    v_domain := substring(v_email FROM v_at + 1);
  END IF;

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
      client_ip_hash, triggering_service, delivery_status, delivery_stage,
      failure_category, rate_limit_decision, cooldown_remaining_seconds, error_detail
    ) VALUES (
      v_masked, v_email_hash, 'signup', NULL, 'production',
      v_ip_hash, 'supabase_hook_before_user_created', 'blocked_synthetic', 'blocked_before_dispatch',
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

-- ----------------------------------------------------------------------------
-- 4. Server-Side Guards for New Support Tickets & Platform Support Email Setting
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.enforce_support_ticket_email_policy()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_validation jsonb;
BEGIN
  IF TG_OP = 'UPDATE' AND lower(trim(coalesce(NEW.email, ''))) = lower(trim(coalesce(OLD.email, ''))) THEN
    RETURN NEW;
  END IF;

  v_validation := public._validate_otp_recipient_email(NEW.email);
  IF coalesce((v_validation->>'blocked')::boolean, false) THEN
    RAISE EXCEPTION '%', COALESCE(v_validation->>'message', 'Invalid or unroutable support contact email address.')
      USING ERRCODE = '22023';
  END IF;

  NEW.email := v_validation->>'clean_email';
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_support_ticket_email_policy() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_validate_support_ticket_email ON public.support_tickets;
CREATE TRIGGER trg_validate_support_ticket_email
  BEFORE INSERT OR UPDATE OF email ON public.support_tickets
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_support_ticket_email_policy();

CREATE OR REPLACE FUNCTION public.enforce_platform_support_email_policy()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_support_email text;
  v_validation jsonb;
BEGIN
  IF NEW.value IS NOT NULL AND (NEW.value ? 'supportEmail') THEN
    v_support_email := NULLIF(trim(COALESCE(NEW.value->>'supportEmail', '')), '');
    IF v_support_email IS NOT NULL THEN
      v_validation := public._validate_otp_recipient_email(v_support_email);
      IF coalesce((v_validation->>'blocked')::boolean, false) THEN
        RAISE EXCEPTION 'Invalid platform supportEmail setting: %', COALESCE(v_validation->>'message', v_support_email)
          USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_platform_support_email_policy() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_validate_platform_support_email ON public.platform_settings;
CREATE TRIGGER trg_validate_platform_support_email
  BEFORE INSERT OR UPDATE ON public.platform_settings
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_platform_support_email_policy();
