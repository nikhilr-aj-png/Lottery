-- ============================================================================
-- Migration: 20261203_otp_rate_limiting_and_email_logs.sql
-- Purpose:
--   1. Create secure masked OTP request & delivery audit log table
--      (public.otp_request_logs) with zero plaintext OTPs or credentials.
--   2. Enforce strict server-side separation between Production Auth and
--      synthetic QA/monitoring probes (@earnflow.in, qa_auth*, rt_probe*, .test, .invalid).
--   3. Provide atomic transactional OTP cooldown (60s), per-email hourly cap,
--      per-IP/client burst rate limit, and idempotency deduplication via
--      public.request_otp_dispatch_guard & public.finalize_otp_dispatch_log.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- A. Masked OTP Security & Delivery Audit Table
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.otp_request_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email_masked text NOT NULL,
  email_hash text NOT NULL,
  operation_type text NOT NULL CHECK (operation_type IN ('signup', 'resend_signup', 'recovery', 'login_otp')),
  idempotency_key text,
  source_env text NOT NULL DEFAULT 'production',
  client_ip_hash text,
  triggering_service text NOT NULL DEFAULT 'web_client',
  provider_message_id text,
  delivery_status text NOT NULL CHECK (
    delivery_status IN (
      'allowed_dispatched',
      'blocked_synthetic',
      'blocked_cooldown',
      'blocked_rate_limit',
      'dedup_replayed',
      'provider_failed',
      'dry_run_sandbox'
    )
  ),
  failure_category text,
  retry_count integer NOT NULL DEFAULT 0,
  rate_limit_decision text NOT NULL DEFAULT 'unknown',
  cooldown_remaining_seconds integer NOT NULL DEFAULT 0,
  error_detail text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_otp_request_logs_email_op_created
  ON public.otp_request_logs (email_hash, operation_type, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_otp_request_logs_status_created
  ON public.otp_request_logs (delivery_status, created_at DESC);

CREATE UNIQUE INDEX IF NOT EXISTS uq_otp_request_logs_dispatched_idempotency
  ON public.otp_request_logs (idempotency_key)
  WHERE idempotency_key IS NOT NULL AND delivery_status = 'allowed_dispatched';

ALTER TABLE public.otp_request_logs ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.otp_request_logs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.otp_request_logs TO authenticated;
GRANT ALL ON public.otp_request_logs TO service_role;

DO $$ BEGIN
  CREATE POLICY "Admins read otp_request_logs"
    ON public.otp_request_logs
    FOR SELECT
    TO authenticated
    USING (
      EXISTS (
        SELECT 1
        FROM public.profiles p
        WHERE p.id = auth.uid()
          AND p.role IN ('admin', 'super_admin')
      )
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- ----------------------------------------------------------------------------
-- B. Helper Functions: Masking, Hashing & Synthetic/Unroutable Email Guard
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._mask_email(p_email text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_clean text := lower(trim(coalesce(p_email, '')));
  v_at integer;
  v_local text;
  v_domain text;
  v_keep integer;
BEGIN
  v_at := position('@' IN v_clean);
  IF v_at <= 1 THEN
    RETURN '***';
  END IF;
  v_local := substring(v_clean FROM 1 FOR v_at - 1);
  v_domain := substring(v_clean FROM v_at + 1);
  v_keep := LEAST(2, GREATEST(1, char_length(v_local) - 1));
  RETURN substring(v_local FROM 1 FOR v_keep) || '***@' || v_domain;
END;
$$;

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
  v_domain := substring(v_clean FROM v_at + 1);

  -- Block earnflow.in (no MX / unroutable domain) and internal synthetic prefixes
  IF v_domain = 'earnflow.in' OR v_domain LIKE '%.earnflow.in' THEN
    RETURN jsonb_build_object(
      'blocked', true,
      'reason_code', 'UNROUTABLE_PLATFORM_DOMAIN',
      'category', 'synthetic_or_unroutable_domain',
      'message', 'Email addresses ending in @earnflow.in cannot receive OTP codes. Please use your personal email address (e.g., Gmail or Outlook).'
    );
  END IF;

  IF v_local ~ '^(qa_auth|rt_probe|e2e_|test_probe|probe_|synthetic_)' THEN
    RETURN jsonb_build_object(
      'blocked', true,
      'reason_code', 'SYNTHETIC_QA_PREFIX_BLOCKED',
      'category', 'synthetic_qa_address',
      'message', 'Automated QA/probe test addresses are blocked from receiving production OTP emails.'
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
      'message', 'Test or disposable email domains cannot be used for OTP verification.'
    );
  END IF;

  RETURN jsonb_build_object(
    'blocked', false,
    'clean_email', v_clean
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- C. Transactional Pre-Dispatch OTP Rate Limit, Cooldown & Idempotency Guard
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.request_otp_dispatch_guard(
  p_email text,
  p_operation text,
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
  v_env text := lower(trim(coalesce(NULLIF(p_source_env, ''), 'production')));
  v_trigger text := left(coalesce(NULLIF(trim(p_trigger_source), ''), 'web_client'), 80);
  v_idem text := NULLIF(left(trim(coalesce(p_idempotency_key, '')), 128), '');
  v_client_hash text;
  v_email_hash text;
  v_masked text;
  v_validation jsonb;
  v_group text;
  v_cooldown_key text;
  v_hourly_key text;
  v_ip_key text;
  v_rec record;
  v_remaining integer := 0;
  v_log_id uuid;
  v_existing_log uuid;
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

  -- Serialize concurrent checks for the same recipient email
  PERFORM pg_advisory_xact_lock(hashtext('otp_guard:' || v_email_hash));

  -- 1. Validate email format and block synthetic / @earnflow.in / test domains
  v_validation := public._validate_otp_recipient_email(v_clean);
  IF coalesce((v_validation->>'blocked')::boolean, false) THEN
    INSERT INTO public.otp_request_logs (
      email_masked, email_hash, operation_type, idempotency_key, source_env,
      client_ip_hash, triggering_service, delivery_status, failure_category,
      rate_limit_decision, cooldown_remaining_seconds, error_detail
    ) VALUES (
      v_masked, v_email_hash, v_op, NULL, v_env,
      v_client_hash, v_trigger, 'blocked_synthetic', v_validation->>'category',
      v_validation->>'reason_code', 0, v_validation->>'message'
    ) RETURNING id INTO v_log_id;

    RETURN jsonb_build_object(
      'allowed', false,
      'log_id', v_log_id,
      'reason_code', v_validation->>'reason_code',
      'retry_after_seconds', 0,
      'error', v_validation->>'message'
    );
  END IF;

  -- 2. Strict Environment Isolation: Never allow QA/sandbox/CI tests to trigger SMTP
  IF p_dry_run OR v_env IN ('qa', 'test', 'sandbox', 'ci') THEN
    INSERT INTO public.otp_request_logs (
      email_masked, email_hash, operation_type, idempotency_key, source_env,
      client_ip_hash, triggering_service, delivery_status, failure_category,
      rate_limit_decision, cooldown_remaining_seconds, error_detail
    ) VALUES (
      v_masked, v_email_hash, v_op, NULL, v_env,
      v_client_hash, v_trigger, 'dry_run_sandbox', 'qa_sandbox_isolated',
      'QA_SANDBOX_ISOLATED', 0, 'Sandbox/QA mode intercepted OTP before SMTP dispatch.'
    ) RETURNING id INTO v_log_id;

    RETURN jsonb_build_object(
      'allowed', false,
      'sandbox', true,
      'log_id', v_log_id,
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
      AND delivery_status = 'allowed_dispatched'
      AND created_at > (v_now - interval '180 seconds')
    LIMIT 1;

    IF v_existing_log IS NOT NULL THEN
      INSERT INTO public.otp_request_logs (
        email_masked, email_hash, operation_type, idempotency_key, source_env,
        client_ip_hash, triggering_service, delivery_status, failure_category,
        rate_limit_decision, cooldown_remaining_seconds, error_detail
      ) VALUES (
        v_masked, v_email_hash, v_op, NULL, v_env,
        v_client_hash, v_trigger, 'dedup_replayed', 'duplicate_idempotency_key',
        'DUPLICATE_REQUEST_IDEMPOTENT', 60, 'Duplicate request suppressed via idempotency key.'
      ) RETURNING id INTO v_log_id;

      RETURN jsonb_build_object(
        'allowed', false,
        'deduplicated', true,
        'log_id', v_log_id,
        'reason_code', 'DUPLICATE_REQUEST_IDEMPOTENT',
        'retry_after_seconds', 60,
        'error', 'Verification request already in progress. Please wait before requesting another code.'
      );
    END IF;
  END IF;

  -- Share 60s cooldown window across signup & resend_signup
  v_group := CASE
    WHEN v_op IN ('signup', 'resend_signup') THEN 'signup_otp'
    ELSE v_op
  END;

  v_cooldown_key := 'otp_cd:' || v_group || ':' || v_email_hash;
  v_hourly_key := 'otp_hr:' || v_email_hash;
  v_ip_key := CASE WHEN v_client_hash IS NOT NULL THEN 'otp_ip:' || v_client_hash ELSE NULL END;

  -- 4. Check 60s per-email+flow cooldown WITHOUT mutating counters
  SELECT * INTO v_rec
  FROM public.security_rate_limits
  WHERE bucket_key = v_cooldown_key;

  IF FOUND AND v_rec.window_started_at + make_interval(secs => v_cooldown_secs) > v_now THEN
    v_remaining := GREATEST(
      1,
      ceil(EXTRACT(EPOCH FROM (v_rec.window_started_at + make_interval(secs => v_cooldown_secs) - v_now)))::integer
    );

    INSERT INTO public.otp_request_logs (
      email_masked, email_hash, operation_type, idempotency_key, source_env,
      client_ip_hash, triggering_service, delivery_status, failure_category,
      rate_limit_decision, cooldown_remaining_seconds, error_detail
    ) VALUES (
      v_masked, v_email_hash, v_op, NULL, v_env,
      v_client_hash, v_trigger, 'blocked_cooldown', 'cooldown_active',
      'COOLDOWN_ACTIVE', v_remaining, 'Wait ' || v_remaining || 's cooldown before next OTP.'
    ) RETURNING id INTO v_log_id;

    RETURN jsonb_build_object(
      'allowed', false,
      'log_id', v_log_id,
      'reason_code', 'COOLDOWN_ACTIVE',
      'retry_after_seconds', v_remaining,
      'error', 'Please wait ' || v_remaining || ' seconds before requesting another verification code.'
    );
  END IF;

  -- 5. Check per-email hourly cap (max 5 sends / 3600s) WITHOUT mutating on deny
  SELECT * INTO v_rec
  FROM public.security_rate_limits
  WHERE bucket_key = v_hourly_key;

  IF FOUND
     AND v_rec.window_started_at + make_interval(secs => v_hourly_window) > v_now
     AND v_rec.hit_count >= v_hourly_cap THEN
    v_remaining := GREATEST(
      1,
      ceil(EXTRACT(EPOCH FROM (v_rec.window_started_at + make_interval(secs => v_hourly_window) - v_now)))::integer
    );

    INSERT INTO public.otp_request_logs (
      email_masked, email_hash, operation_type, idempotency_key, source_env,
      client_ip_hash, triggering_service, delivery_status, failure_category,
      rate_limit_decision, cooldown_remaining_seconds, error_detail
    ) VALUES (
      v_masked, v_email_hash, v_op, NULL, v_env,
      v_client_hash, v_trigger, 'blocked_rate_limit', 'email_hourly_cap_exceeded',
      'EMAIL_RATE_LIMIT_EXCEEDED', v_remaining, 'Hourly OTP cap exceeded for recipient.'
    ) RETURNING id INTO v_log_id;

    RETURN jsonb_build_object(
      'allowed', false,
      'log_id', v_log_id,
      'reason_code', 'EMAIL_RATE_LIMIT_EXCEEDED',
      'retry_after_seconds', v_remaining,
      'error', 'Too many verification code requests for this email. Please try again later.'
    );
  END IF;

  -- 6. Check per-client/IP 15-minute burst cap (max 8 sends / 900s) WITHOUT mutating on deny
  IF v_ip_key IS NOT NULL THEN
    SELECT * INTO v_rec
    FROM public.security_rate_limits
    WHERE bucket_key = v_ip_key;

    IF FOUND
       AND v_rec.window_started_at + make_interval(secs => v_client_window) > v_now
       AND v_rec.hit_count >= v_client_cap THEN
      v_remaining := GREATEST(
        1,
        ceil(EXTRACT(EPOCH FROM (v_rec.window_started_at + make_interval(secs => v_client_window) - v_now)))::integer
      );

      INSERT INTO public.otp_request_logs (
        email_masked, email_hash, operation_type, idempotency_key, source_env,
        client_ip_hash, triggering_service, delivery_status, failure_category,
        rate_limit_decision, cooldown_remaining_seconds, error_detail
      ) VALUES (
        v_masked, v_email_hash, v_op, NULL, v_env,
        v_client_hash, v_trigger, 'blocked_rate_limit', 'client_ip_burst_exceeded',
        'IP_RATE_LIMIT_EXCEEDED', v_remaining, 'Client/IP OTP burst limit exceeded.'
      ) RETURNING id INTO v_log_id;

      RETURN jsonb_build_object(
        'allowed', false,
        'log_id', v_log_id,
        'reason_code', 'IP_RATE_LIMIT_EXCEEDED',
        'retry_after_seconds', v_remaining,
        'error', 'Too many OTP requests from this network or browser. Please wait a few minutes.'
      );
    END IF;
  END IF;

  -- 7. Record allowed dispatch atomically across cooldown, hourly, IP buckets & audit log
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
    client_ip_hash, triggering_service, delivery_status, failure_category,
    rate_limit_decision, cooldown_remaining_seconds, error_detail
  ) VALUES (
    v_masked, v_email_hash, v_op, v_idem, v_env,
    v_client_hash, v_trigger, 'allowed_dispatched', NULL,
    'ALLOWED', v_cooldown_secs, NULL
  ) RETURNING id INTO v_log_id;

  RETURN jsonb_build_object(
    'allowed', true,
    'log_id', v_log_id,
    'reason_code', 'ALLOWED',
    'cooldown_seconds', v_cooldown_secs,
    'masked_email', v_masked
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- D. Finalize Delivery Outcome (Never stores plaintext OTPs or credentials)
-- ----------------------------------------------------------------------------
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
  v_clean_err text;
BEGIN
  IF p_log_id IS NULL THEN
    RETURN;
  END IF;

  IF v_status NOT IN ('allowed_dispatched', 'provider_failed', 'blocked_rate_limit') THEN
    v_status := 'provider_failed';
  END IF;

  v_clean_err := NULLIF(left(regexp_replace(coalesce(p_error_detail, ''), '\m[0-9]{6}\M', '******', 'g'), 300), '');

  UPDATE public.otp_request_logs
  SET
    delivery_status = v_status,
    provider_message_id = coalesce(NULLIF(left(trim(coalesce(p_provider_message_id, '')), 120), ''), provider_message_id),
    error_detail = coalesce(v_clean_err, error_detail),
    failure_category = coalesce(NULLIF(left(trim(coalesce(p_failure_category, '')), 80), ''), failure_category),
    retry_count = GREATEST(0, coalesce(p_retry_count, 0)),
    updated_at = now()
  WHERE id = p_log_id;
END;
$$;

-- ----------------------------------------------------------------------------
-- E. Admin Summary RPC (Safe Read-Only Diagnostics, Masked Emails Only)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_get_otp_security_summary()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_role text;
  v_recent jsonb;
  v_counts jsonb;
BEGIN
  SELECT role INTO v_role FROM public.profiles WHERE id = auth.uid();
  IF v_role NOT IN ('admin', 'super_admin') THEN
    RAISE EXCEPTION 'Unauthorized';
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

REVOKE ALL ON FUNCTION public._mask_email(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._validate_otp_recipient_email(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.request_otp_dispatch_guard(text, text, text, text, text, text, boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.finalize_otp_dispatch_log(uuid, text, text, text, text, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_get_otp_security_summary() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.request_otp_dispatch_guard(text, text, text, text, text, text, boolean) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.finalize_otp_dispatch_log(uuid, text, text, text, text, integer) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_get_otp_security_summary() TO authenticated, service_role;
