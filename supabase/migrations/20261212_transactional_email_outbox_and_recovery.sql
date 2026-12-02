-- ============================================================================
-- Migration: 20261212_transactional_email_outbox_and_recovery.sql
-- Purpose:
--   Implement the least-privilege Transactional Email Outbox and durable
--   pg_cron + pg_net recovery architecture for EarnFlow.in (GoTrue v2.199.0).
--
-- Security & Reliability Properties:
--   1. Dedicated schema `outbox_private` (not exposed via PostgREST).
--   2. Dedicated NOLOGIN role `email_outbox_owner` (NOBYPASSRLS, NOCREATEROLE,
--      NOSUPERUSER, NOT in service_role) owns the outbox table and outbox RPCs.
--   3. Worker authenticates as `email_outbox_worker_login` (inheriting ONLY
--      `email_outbox_worker`) with EXECUTE-only access to 4 scoped RPCs and ZERO
--      direct privileges on `outbox_private.email_outbox` or any app tables.
--   4. FORCE ROW LEVEL SECURITY + explicit owner-only policy protects the table.
--   5. Worker never calls Vault or pg_net; `outbox_cron.run_email_outbox_dispatcher`
--      runs under `postgres` in isolated schema `outbox_cron` and reads the
--      dispatcher secret solely from `vault.decrypted_secrets`.
--   6. Terminal/uncertain/expired rows satisfy a strict CHECK constraint forcing
--      ciphertext, IV, and auth tag to NULL (`payload_wiped_at NOT NULL`).
--   7. Ambiguous `sending` leases NEVER auto-retry; expired `sending` leases
--      transition strictly to `uncertain_smtp` to prevent duplicate OTP emails.
--
-- Deployment Prerequisite (OUT-OF-BAND, NEVER store secrets in SQL migrations):
--   After applying this migration in an authorized Production deployment:
--     ALTER ROLE email_outbox_worker_login WITH PASSWORD '<strong-random-pw>';
--     SELECT vault.create_secret('<256-bit-random-hex>', 'email_outbox_dispatch_secret');
--     SELECT vault.create_secret('https://earnflow.in/api/dispatch-email-outbox', 'email_outbox_dispatch_url');
-- ============================================================================

-- Ensure required extensions exist (pgcrypto & pg_cron & supabase_vault are pre-installed)
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_net;

-- ----------------------------------------------------------------------------
-- 1. Least-Privilege Roles (No hardcoded passwords or production secrets)
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'email_outbox_owner') THEN
    CREATE ROLE email_outbox_owner
      NOLOGIN
      NOINHERIT
      NOBYPASSRLS
      NOCREATEDB
      NOCREATEROLE
      NOSUPERUSER;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'email_outbox_worker') THEN
    CREATE ROLE email_outbox_worker
      NOLOGIN
      NOINHERIT
      NOBYPASSRLS
      NOCREATEDB
      NOCREATEROLE
      NOSUPERUSER;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'email_outbox_worker_login') THEN
    -- Password MUST be provisioned out-of-band after migration deployment.
    -- Kept as NOLOGIN until a strong password is set, or LOGIN with no password set.
    CREATE ROLE email_outbox_worker_login
      LOGIN
      INHERIT
      NOBYPASSRLS
      NOCREATEDB
      NOCREATEROLE
      NOSUPERUSER;
  END IF;
END
$$;

-- Allow migration administrator (`postgres`) to transfer object ownership cleanly
-- to `email_outbox_owner` under PostgreSQL 15+ CREATEROLE rules.
-- Direction matters: `email_outbox_owner` receives ZERO memberships in `postgres` or `service_role`.
GRANT email_outbox_owner TO postgres WITH SET TRUE;
GRANT email_outbox_worker TO email_outbox_worker_login;

-- ----------------------------------------------------------------------------
-- 2. Isolated Private Schemas
-- ----------------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS outbox_private AUTHORIZATION email_outbox_owner;
CREATE SCHEMA IF NOT EXISTS outbox_cron AUTHORIZATION postgres;

REVOKE ALL ON SCHEMA outbox_private FROM PUBLIC, anon, authenticated, service_role;
GRANT USAGE ON SCHEMA outbox_private TO email_outbox_worker, postgres;

REVOKE ALL ON SCHEMA outbox_cron FROM PUBLIC, anon, authenticated, service_role, email_outbox_owner, email_outbox_worker, email_outbox_worker_login;
GRANT USAGE ON SCHEMA outbox_cron TO postgres;

-- ----------------------------------------------------------------------------
-- 3. Transactional Email Outbox Table (`outbox_private.email_outbox`)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS outbox_private.email_outbox (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  invocation_uuid uuid NOT NULL,
  recipient_role text NOT NULL CHECK (recipient_role IN ('primary', 'current', 'new')),
  email_action_type text NOT NULL CHECK (
    email_action_type IN (
      'signup',
      'recovery',
      'magiclink',
      'invite',
      'email_change',
      'reauthentication',
      'password_changed_notification',
      'email_changed_notification',
      'phone_changed_notification',
      'mfa_factor_enrolled_notification',
      'mfa_factor_unenrolled_notification',
      'identity_linked_notification',
      'identity_unlinked_notification'
    )
  ),
  recipient_masked text NOT NULL,
  recipient_hash text NOT NULL CHECK (recipient_hash ~ '^[a-f0-9]{64}$'),
  recipient_domain text NOT NULL,
  status text NOT NULL DEFAULT 'queued' CHECK (
    status IN (
      'queued',
      'sending',
      'sent',
      'retry_pending',
      'uncertain_smtp',
      'dead_letter',
      'expired'
    )
  ),
  encrypted_payload text,
  encryption_iv text,
  encryption_tag text,
  enc_key_id text NOT NULL,
  attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0 AND attempts <= max_attempts),
  max_attempts integer NOT NULL DEFAULT 5 CHECK (max_attempts >= 1 AND max_attempts <= 10),
  claim_token uuid,
  claimed_by text,
  claimed_at timestamptz,
  lease_expires_at timestamptz,
  next_retry_at timestamptz,
  provider_message_id text,
  smtp_response_code integer,
  failure_category text,
  failure_code text,
  payload_wiped_at timestamptz,
  sent_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  expires_at timestamptz NOT NULL,
  CONSTRAINT uq_email_outbox_invocation_role UNIQUE (invocation_uuid, recipient_role),
  CONSTRAINT chk_email_outbox_payload_lifecycle CHECK (
    (
      status IN ('sent', 'uncertain_smtp', 'dead_letter', 'expired')
      AND encrypted_payload IS NULL
      AND encryption_iv IS NULL
      AND encryption_tag IS NULL
      AND payload_wiped_at IS NOT NULL
    )
    OR (
      status IN ('queued', 'sending', 'retry_pending')
      AND encrypted_payload IS NOT NULL
      AND pg_catalog.length(encrypted_payload) > 0
      AND encryption_iv IS NOT NULL
      AND pg_catalog.length(encryption_iv) > 0
      AND encryption_tag IS NOT NULL
      AND pg_catalog.length(encryption_tag) > 0
      AND payload_wiped_at IS NULL
    )
  ),
  CONSTRAINT chk_email_outbox_sending_lease CHECK (
    (
      status = 'sending'
      AND claim_token IS NOT NULL
      AND claimed_at IS NOT NULL
      AND lease_expires_at IS NOT NULL
    )
    OR status <> 'sending'
  )
);

ALTER TABLE outbox_private.email_outbox OWNER TO email_outbox_owner;

REVOKE ALL ON TABLE outbox_private.email_outbox
  FROM PUBLIC, anon, authenticated, service_role, email_outbox_worker, email_outbox_worker_login;

ALTER TABLE outbox_private.email_outbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE outbox_private.email_outbox FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS email_outbox_owner_all ON outbox_private.email_outbox;
CREATE POLICY email_outbox_owner_all
  ON outbox_private.email_outbox
  FOR ALL
  TO email_outbox_owner
  USING (true)
  WITH CHECK (true);

CREATE INDEX IF NOT EXISTS idx_email_outbox_claimable
  ON outbox_private.email_outbox (status, next_retry_at, created_at)
  WHERE status IN ('queued', 'retry_pending');

CREATE INDEX IF NOT EXISTS idx_email_outbox_sending_lease
  ON outbox_private.email_outbox (lease_expires_at)
  WHERE status = 'sending';

CREATE INDEX IF NOT EXISTS idx_email_outbox_active_expires
  ON outbox_private.email_outbox (expires_at)
  WHERE status IN ('queued', 'sending', 'retry_pending');

CREATE INDEX IF NOT EXISTS idx_email_outbox_terminal_cleanup
  ON outbox_private.email_outbox (created_at)
  WHERE status IN ('sent', 'uncertain_smtp', 'dead_letter', 'expired');

-- ----------------------------------------------------------------------------
-- 4. Four Scoped Worker RPCs + Lease Sweeper (Owned by email_outbox_owner)
-- ----------------------------------------------------------------------------

-- 4A. Atomic Idempotent Enqueue (supports 1 job or dual Secure Email Change jobs)
CREATE OR REPLACE FUNCTION outbox_private.enqueue_email_outbox_jobs(p_jobs jsonb)
RETURNS TABLE (
  outbox_id uuid,
  recipient_role text,
  inserted boolean
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_item jsonb;
  v_inserted_id uuid;
  v_existing_id uuid;
  v_role text;
  v_inv_uuid uuid;
BEGIN
  IF p_jobs IS NULL OR pg_catalog.jsonb_typeof(p_jobs) <> 'array' THEN
    RAISE EXCEPTION 'p_jobs must be a JSON array' USING ERRCODE = '22023';
  END IF;

  IF pg_catalog.jsonb_array_length(p_jobs) < 1 OR pg_catalog.jsonb_array_length(p_jobs) > 2 THEN
    RAISE EXCEPTION 'p_jobs must contain 1 or 2 job objects' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM pg_catalog.jsonb_array_elements(p_jobs)
  LOOP
    v_inv_uuid := (v_item->>'invocation_uuid')::uuid;
    v_role := v_item->>'recipient_role';
    v_inserted_id := NULL;

    IF (v_item->>'expires_at')::timestamptz <= pg_catalog.now() THEN
      RAISE EXCEPTION 'Outbox job expires_at must be in the future' USING ERRCODE = '22023';
    END IF;

    INSERT INTO outbox_private.email_outbox (
      invocation_uuid,
      recipient_role,
      email_action_type,
      recipient_masked,
      recipient_hash,
      recipient_domain,
      status,
      encrypted_payload,
      encryption_iv,
      encryption_tag,
      enc_key_id,
      max_attempts,
      expires_at
    )
    VALUES (
      v_inv_uuid,
      v_role,
      v_item->>'email_action_type',
      v_item->>'recipient_masked',
      v_item->>'recipient_hash',
      v_item->>'recipient_domain',
      'queued',
      NULLIF(pg_catalog.btrim(v_item->>'encrypted_payload'), ''),
      NULLIF(pg_catalog.btrim(v_item->>'encryption_iv'), ''),
      NULLIF(pg_catalog.btrim(v_item->>'encryption_tag'), ''),
      NULLIF(pg_catalog.btrim(v_item->>'enc_key_id'), ''),
      COALESCE(NULLIF(v_item->>'max_attempts', '')::integer, 5),
      (v_item->>'expires_at')::timestamptz
    )
    ON CONFLICT ON CONSTRAINT uq_email_outbox_invocation_role DO NOTHING
    RETURNING id INTO v_inserted_id;

    IF v_inserted_id IS NOT NULL THEN
      outbox_id := v_inserted_id;
      recipient_role := v_role;
      inserted := true;
      RETURN NEXT;
    ELSE
      SELECT o.id INTO v_existing_id
      FROM outbox_private.email_outbox AS o
      WHERE o.invocation_uuid = v_inv_uuid
        AND o.recipient_role = v_role;

      outbox_id := v_existing_id;
      recipient_role := v_role;
      inserted := false;
      RETURN NEXT;
    END IF;
  END LOOP;
END;
$$;

ALTER FUNCTION outbox_private.enqueue_email_outbox_jobs(jsonb) OWNER TO email_outbox_owner;
REVOKE ALL ON FUNCTION outbox_private.enqueue_email_outbox_jobs(jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION outbox_private.enqueue_email_outbox_jobs(jsonb) TO email_outbox_worker;

-- 4B. Atomic Claim (`FOR UPDATE SKIP LOCKED`, strictly `queued` / due `retry_pending`)
CREATE OR REPLACE FUNCTION outbox_private.claim_email_outbox_jobs(
  p_worker_id text DEFAULT 'vercel-worker',
  p_limit integer DEFAULT 10,
  p_lease_seconds integer DEFAULT 60
)
RETURNS TABLE (
  outbox_id uuid,
  invocation_uuid uuid,
  recipient_role text,
  email_action_type text,
  encrypted_payload text,
  encryption_iv text,
  encryption_tag text,
  enc_key_id text,
  claim_token uuid,
  attempts integer,
  max_attempts integer,
  expires_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_now timestamptz := pg_catalog.now();
  v_limit integer := pg_catalog.least(pg_catalog.greatest(COALESCE(p_limit, 10), 1), 25);
  v_lease integer := pg_catalog.least(pg_catalog.greatest(COALESCE(p_lease_seconds, 60), 30), 120);
  v_worker text := pg_catalog.left(COALESCE(NULLIF(pg_catalog.btrim(p_worker_id), ''), 'vercel-worker'), 120);
BEGIN
  RETURN QUERY
  WITH candidate AS (
    SELECT o.id
    FROM outbox_private.email_outbox AS o
    WHERE o.status IN ('queued', 'retry_pending')
      AND (o.next_retry_at IS NULL OR o.next_retry_at <= v_now)
      AND o.expires_at > v_now
      AND o.attempts < o.max_attempts
    ORDER BY o.created_at ASC
    LIMIT v_limit
    FOR UPDATE OF o SKIP LOCKED
  ),
  updated AS (
    UPDATE outbox_private.email_outbox AS tgt
    SET
      status = 'sending',
      claim_token = pg_catalog.gen_random_uuid(),
      claimed_by = v_worker,
      claimed_at = v_now,
      lease_expires_at = v_now + pg_catalog.make_interval(secs => v_lease),
      next_retry_at = NULL,
      attempts = tgt.attempts + 1,
      updated_at = v_now
    FROM candidate AS c
    WHERE tgt.id = c.id
    RETURNING
      tgt.id,
      tgt.invocation_uuid,
      tgt.recipient_role,
      tgt.email_action_type,
      tgt.encrypted_payload,
      tgt.encryption_iv,
      tgt.encryption_tag,
      tgt.enc_key_id,
      tgt.claim_token,
      tgt.attempts,
      tgt.max_attempts,
      tgt.expires_at
  )
  SELECT
    u.id,
    u.invocation_uuid,
    u.recipient_role,
    u.email_action_type,
    u.encrypted_payload,
    u.encryption_iv,
    u.encryption_tag,
    u.enc_key_id,
    u.claim_token,
    u.attempts,
    u.max_attempts,
    u.expires_at
  FROM updated AS u;
END;
$$;

ALTER FUNCTION outbox_private.claim_email_outbox_jobs(text, integer, integer) OWNER TO email_outbox_owner;
REVOKE ALL ON FUNCTION outbox_private.claim_email_outbox_jobs(text, integer, integer) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION outbox_private.claim_email_outbox_jobs(text, integer, integer) TO email_outbox_worker;

-- 4C. Complete Delivered Job (wipes encrypted payload atomically)
CREATE OR REPLACE FUNCTION outbox_private.complete_email_outbox_job(
  p_id uuid,
  p_claim_token uuid,
  p_provider_message_id text DEFAULT NULL,
  p_smtp_response_code integer DEFAULT 250
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_now timestamptz := pg_catalog.now();
BEGIN
  UPDATE outbox_private.email_outbox AS tgt
  SET
    status = 'sent',
    provider_message_id = pg_catalog.left(NULLIF(pg_catalog.btrim(p_provider_message_id), ''), 255),
    smtp_response_code = COALESCE(p_smtp_response_code, 250),
    sent_at = v_now,
    claim_token = NULL,
    claimed_by = NULL,
    claimed_at = NULL,
    lease_expires_at = NULL,
    next_retry_at = NULL,
    encrypted_payload = NULL,
    encryption_iv = NULL,
    encryption_tag = NULL,
    payload_wiped_at = v_now,
    updated_at = v_now
  WHERE tgt.id = p_id
    AND tgt.status = 'sending'
    AND tgt.claim_token = p_claim_token;

  RETURN FOUND;
END;
$$;

ALTER FUNCTION outbox_private.complete_email_outbox_job(uuid, uuid, text, integer) OWNER TO email_outbox_owner;
REVOKE ALL ON FUNCTION outbox_private.complete_email_outbox_job(uuid, uuid, text, integer) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION outbox_private.complete_email_outbox_job(uuid, uuid, text, integer) TO email_outbox_worker;

-- 4D. Fail / Retry / Escalate Uncertain SMTP (wipes payload on all terminal outcomes)
CREATE OR REPLACE FUNCTION outbox_private.fail_email_outbox_job(
  p_id uuid,
  p_claim_token uuid,
  p_outcome text,
  p_failure_category text DEFAULT NULL,
  p_failure_code text DEFAULT NULL,
  p_smtp_response_code integer DEFAULT NULL,
  p_next_retry_at timestamptz DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_now timestamptz := pg_catalog.now();
  v_row outbox_private.email_outbox%ROWTYPE;
  v_final_status text;
BEGIN
  IF p_outcome NOT IN ('retry_pending', 'uncertain_smtp', 'dead_letter', 'expired') THEN
    RAISE EXCEPTION 'Invalid failure outcome: %', p_outcome USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_row
  FROM outbox_private.email_outbox AS o
  WHERE o.id = p_id
    AND o.status = 'sending'
    AND o.claim_token = p_claim_token
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  IF p_outcome = 'retry_pending' THEN
    IF v_row.expires_at <= v_now THEN
      v_final_status := 'expired';
    ELSIF v_row.attempts >= v_row.max_attempts THEN
      v_final_status := 'dead_letter';
    ELSE
      v_final_status := 'retry_pending';
    END IF;
  ELSE
    v_final_status := p_outcome;
  END IF;

  IF v_final_status = 'retry_pending' THEN
    UPDATE outbox_private.email_outbox AS tgt
    SET
      status = 'retry_pending',
      claim_token = NULL,
      claimed_by = NULL,
      claimed_at = NULL,
      lease_expires_at = NULL,
      next_retry_at = COALESCE(p_next_retry_at, v_now + pg_catalog.make_interval(secs => 15)),
      failure_category = pg_catalog.left(NULLIF(pg_catalog.btrim(p_failure_category), ''), 80),
      failure_code = pg_catalog.left(NULLIF(pg_catalog.btrim(p_failure_code), ''), 80),
      smtp_response_code = p_smtp_response_code,
      updated_at = v_now
    WHERE tgt.id = p_id;
  ELSE
    UPDATE outbox_private.email_outbox AS tgt
    SET
      status = v_final_status,
      claim_token = NULL,
      claimed_by = NULL,
      claimed_at = NULL,
      lease_expires_at = NULL,
      next_retry_at = NULL,
      failure_category = pg_catalog.left(NULLIF(pg_catalog.btrim(p_failure_category), ''), 80),
      failure_code = pg_catalog.left(NULLIF(pg_catalog.btrim(p_failure_code), ''), 80),
      smtp_response_code = p_smtp_response_code,
      encrypted_payload = NULL,
      encryption_iv = NULL,
      encryption_tag = NULL,
      payload_wiped_at = v_now,
      updated_at = v_now
    WHERE tgt.id = p_id;
  END IF;

  RETURN v_final_status;
END;
$$;

ALTER FUNCTION outbox_private.fail_email_outbox_job(uuid, uuid, text, text, text, integer, timestamptz) OWNER TO email_outbox_owner;
REVOKE ALL ON FUNCTION outbox_private.fail_email_outbox_job(uuid, uuid, text, text, text, integer, timestamptz) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION outbox_private.fail_email_outbox_job(uuid, uuid, text, text, text, integer, timestamptz) TO email_outbox_worker;

-- 4E. Sweeper for Expired Sending Leases -> uncertain_smtp, TTL Expiration & Purge
CREATE OR REPLACE FUNCTION outbox_private.recover_expired_email_outbox_leases(
  p_purge_after_days integer DEFAULT 14
)
RETURNS TABLE (
  expired_leases_marked_uncertain integer,
  ttl_expired integer,
  purged integer,
  has_dispatchable_jobs boolean
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_now timestamptz := pg_catalog.now();
  v_purge_days integer := pg_catalog.least(pg_catalog.greatest(COALESCE(p_purge_after_days, 14), 1), 90);
  v_uncertain_cnt integer := 0;
  v_expired_cnt integer := 0;
  v_purged_cnt integer := 0;
  v_has_jobs boolean := false;
BEGIN
  -- 1. CRITICAL: Ambiguous expired `sending` leases NEVER auto-retry; mark `uncertain_smtp`
  --    and wipe tokens immediately so duplicate OTP emails can never be sent.
  UPDATE outbox_private.email_outbox AS tgt
  SET
    status = 'uncertain_smtp',
    claim_token = NULL,
    claimed_by = NULL,
    claimed_at = NULL,
    lease_expires_at = NULL,
    next_retry_at = NULL,
    failure_category = CASE
      WHEN tgt.expires_at <= v_now THEN 'lease_expired_after_ttl'
      ELSE 'lease_expired_during_sending'
    END,
    failure_code = 'LEASE_EXPIRED_AMBIGUOUS_SMTP',
    encrypted_payload = NULL,
    encryption_iv = NULL,
    encryption_tag = NULL,
    payload_wiped_at = v_now,
    updated_at = v_now
  WHERE tgt.status = 'sending'
    AND tgt.lease_expires_at < v_now;
  GET DIAGNOSTICS v_uncertain_cnt = ROW_COUNT;

  -- 2. Mark queued/retry_pending rows past OTP TTL as `expired` and wipe ciphertext
  UPDATE outbox_private.email_outbox AS tgt
  SET
    status = 'expired',
    claim_token = NULL,
    claimed_by = NULL,
    claimed_at = NULL,
    lease_expires_at = NULL,
    next_retry_at = NULL,
    failure_category = 'ttl_expired',
    failure_code = 'OTP_TTL_ELAPSED',
    encrypted_payload = NULL,
    encryption_iv = NULL,
    encryption_tag = NULL,
    payload_wiped_at = v_now,
    updated_at = v_now
  WHERE tgt.status IN ('queued', 'retry_pending')
    AND tgt.expires_at <= v_now;
  GET DIAGNOSTICS v_expired_cnt = ROW_COUNT;

  -- 3. Retain minimal audit metadata for bounded window, then purge terminal rows
  DELETE FROM outbox_private.email_outbox AS tgt
  WHERE tgt.status IN ('sent', 'uncertain_smtp', 'dead_letter', 'expired')
    AND tgt.created_at < v_now - pg_catalog.make_interval(days => v_purge_days);
  GET DIAGNOSTICS v_purged_cnt = ROW_COUNT;

  -- 4. Check whether due jobs remain (apply a 15s grace window on fresh `queued` rows
  --    so pg_cron does not double-wake a hook fast-path that is already committing `sending`)
  SELECT EXISTS (
    SELECT 1
    FROM outbox_private.email_outbox AS o
    WHERE (
      (o.status = 'queued' AND o.created_at <= v_now - pg_catalog.interval '15 seconds')
      OR (o.status = 'retry_pending' AND (o.next_retry_at IS NULL OR o.next_retry_at <= v_now))
    )
      AND o.expires_at > v_now
      AND o.attempts < o.max_attempts
  ) INTO v_has_jobs;

  expired_leases_marked_uncertain := v_uncertain_cnt;
  ttl_expired := v_expired_cnt;
  purged := v_purged_cnt;
  has_dispatchable_jobs := COALESCE(v_has_jobs, false);
  RETURN NEXT;
END;
$$;

ALTER FUNCTION outbox_private.recover_expired_email_outbox_leases(integer) OWNER TO email_outbox_owner;
REVOKE ALL ON FUNCTION outbox_private.recover_expired_email_outbox_leases(integer)
  FROM PUBLIC, anon, authenticated, service_role, email_outbox_worker, email_outbox_worker_login;
GRANT EXECUTE ON FUNCTION outbox_private.recover_expired_email_outbox_leases(integer) TO postgres;

-- ----------------------------------------------------------------------------
-- 5. Separate postgres-Owned Cron + Vault + pg_net Recovery Wrapper & Observability
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS outbox_cron.dispatch_audit_log (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  pg_net_request_id bigint,
  queued_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  http_status_code integer,
  error_msg text,
  checked_at timestamptz
);

ALTER TABLE outbox_cron.dispatch_audit_log OWNER TO postgres;
REVOKE ALL ON TABLE outbox_cron.dispatch_audit_log
  FROM PUBLIC, anon, authenticated, service_role, email_outbox_owner, email_outbox_worker, email_outbox_worker_login;

CREATE INDEX IF NOT EXISTS idx_outbox_cron_dispatch_unchecked
  ON outbox_cron.dispatch_audit_log (queued_at DESC)
  WHERE checked_at IS NULL;

CREATE OR REPLACE FUNCTION outbox_cron.run_email_outbox_dispatcher()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_now timestamptz := pg_catalog.now();
  v_recovery record;
  v_dispatch_secret text;
  v_dispatch_url text;
  v_request_id bigint;
  v_inflight boolean := false;
  v_recent_error_count integer := 0;
  v_err_state text;
BEGIN
  -- Prevent duplicate overlapping cron / manual dispatcher invocations
  IF NOT pg_catalog.pg_try_advisory_xact_lock(78421001) THEN
    RETURN pg_catalog.jsonb_build_object(
      'dispatched', false,
      'reason', 'skipped_concurrent_lock'
    );
  END IF;

  -- Reconcile non-secret HTTP status codes & transport errors from net._http_response
  -- (strictly excludes response body, headers, URLs, and secrets)
  UPDATE outbox_cron.dispatch_audit_log AS l
  SET
    http_status_code = r.status_code,
    error_msg = pg_catalog.left(NULLIF(pg_catalog.btrim(r.error_msg), ''), 200),
    checked_at = v_now
  FROM net._http_response AS r
  WHERE l.checked_at IS NULL
    AND l.pg_net_request_id IS NOT NULL
    AND r.id = l.pg_net_request_id;

  DELETE FROM outbox_cron.dispatch_audit_log
  WHERE queued_at < v_now - pg_catalog.interval '7 days';

  SELECT pg_catalog.count(*)::integer INTO v_recent_error_count
  FROM outbox_cron.dispatch_audit_log AS l
  WHERE l.queued_at >= v_now - pg_catalog.interval '1 hour'
    AND (l.http_status_code >= 400 OR l.error_msg IS NOT NULL);

  SELECT * INTO v_recovery
  FROM outbox_private.recover_expired_email_outbox_leases(14);

  IF NOT COALESCE(v_recovery.has_dispatchable_jobs, false) THEN
    RETURN pg_catalog.jsonb_build_object(
      'dispatched', false,
      'reason', 'no_due_jobs',
      'uncertain_marked', COALESCE(v_recovery.expired_leases_marked_uncertain, 0),
      'ttl_expired', COALESCE(v_recovery.ttl_expired, 0),
      'purged', COALESCE(v_recovery.purged, 0),
      'recent_pg_net_errors', v_recent_error_count
    );
  END IF;

  -- Avoid queueing a duplicate pg_net request while a recent request is still in-flight
  SELECT EXISTS (
    SELECT 1
    FROM outbox_cron.dispatch_audit_log AS l
    WHERE l.checked_at IS NULL
      AND l.pg_net_request_id IS NOT NULL
      AND l.queued_at >= v_now - pg_catalog.interval '20 seconds'
  ) INTO v_inflight;

  IF v_inflight THEN
    RETURN pg_catalog.jsonb_build_object(
      'dispatched', false,
      'reason', 'pg_net_dispatch_already_inflight',
      'uncertain_marked', COALESCE(v_recovery.expired_leases_marked_uncertain, 0),
      'ttl_expired', COALESCE(v_recovery.ttl_expired, 0),
      'purged', COALESCE(v_recovery.purged, 0),
      'recent_pg_net_errors', v_recent_error_count
    );
  END IF;

  SELECT ds.decrypted_secret INTO v_dispatch_secret
  FROM vault.decrypted_secrets AS ds
  WHERE ds.name = 'email_outbox_dispatch_secret'
  ORDER BY ds.updated_at DESC
  LIMIT 1;

  IF v_dispatch_secret IS NULL OR pg_catalog.btrim(v_dispatch_secret) = '' THEN
    RETURN pg_catalog.jsonb_build_object(
      'dispatched', false,
      'reason', 'missing_vault_dispatch_secret',
      'uncertain_marked', COALESCE(v_recovery.expired_leases_marked_uncertain, 0),
      'ttl_expired', COALESCE(v_recovery.ttl_expired, 0),
      'purged', COALESCE(v_recovery.purged, 0),
      'recent_pg_net_errors', v_recent_error_count
    );
  END IF;

  SELECT ds.decrypted_secret INTO v_dispatch_url
  FROM vault.decrypted_secrets AS ds
  WHERE ds.name = 'email_outbox_dispatch_url'
  ORDER BY ds.updated_at DESC
  LIMIT 1;

  IF v_dispatch_url IS NULL OR pg_catalog.btrim(v_dispatch_url) = '' THEN
    v_dispatch_url := 'https://earnflow.in/api/dispatch-email-outbox';
  END IF;

  -- Never pass secrets in query strings or cron.job.command; authenticate strictly via header
  BEGIN
    SELECT net.http_post(
      url => v_dispatch_url,
      body => pg_catalog.jsonb_build_object(
        'source', 'pg_cron',
        'triggered_at', v_now
      ),
      headers => pg_catalog.jsonb_build_object(
        'Content-Type', 'application/json',
        'x-outbox-dispatch-secret', v_dispatch_secret
      ),
      timeout_milliseconds => 5000
    ) INTO v_request_id;

    INSERT INTO outbox_cron.dispatch_audit_log (pg_net_request_id, queued_at)
    VALUES (v_request_id, v_now);
  EXCEPTION WHEN OTHERS THEN
    v_err_state := SQLSTATE;
    INSERT INTO outbox_cron.dispatch_audit_log (pg_net_request_id, queued_at, error_msg, checked_at)
    VALUES (NULL, v_now, 'pg_net_http_post_failed:' || COALESCE(v_err_state, 'ERR'), v_now);

    RETURN pg_catalog.jsonb_build_object(
      'dispatched', false,
      'reason', 'pg_net_http_post_error',
      'sqlstate', v_err_state,
      'uncertain_marked', COALESCE(v_recovery.expired_leases_marked_uncertain, 0),
      'ttl_expired', COALESCE(v_recovery.ttl_expired, 0),
      'purged', COALESCE(v_recovery.purged, 0),
      'recent_pg_net_errors', v_recent_error_count + 1
    );
  END;

  RETURN pg_catalog.jsonb_build_object(
    'dispatched', true,
    'pg_net_request_id', v_request_id,
    'uncertain_marked', COALESCE(v_recovery.expired_leases_marked_uncertain, 0),
    'ttl_expired', COALESCE(v_recovery.ttl_expired, 0),
    'purged', COALESCE(v_recovery.purged, 0),
    'recent_pg_net_errors', v_recent_error_count
  );
END;
$$;

ALTER FUNCTION outbox_cron.run_email_outbox_dispatcher() OWNER TO postgres;
REVOKE ALL ON FUNCTION outbox_cron.run_email_outbox_dispatcher()
  FROM PUBLIC, anon, authenticated, service_role, email_outbox_owner, email_outbox_worker, email_outbox_worker_login;
GRANT EXECUTE ON FUNCTION outbox_cron.run_email_outbox_dispatcher() TO postgres;

-- Register 1-minute cron sweeper safely without duplicating existing schedules
DO $$
DECLARE
  v_job_id bigint;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_extension WHERE extname = 'pg_cron') THEN
    SELECT jobid INTO v_job_id
    FROM cron.job
    WHERE jobname = 'email-outbox-recovery-dispatcher'
    LIMIT 1;

    IF v_job_id IS NOT NULL THEN
      PERFORM cron.unschedule(v_job_id);
    END IF;

    PERFORM cron.schedule(
      'email-outbox-recovery-dispatcher',
      '* * * * *',
      $cron$SELECT outbox_cron.run_email_outbox_dispatcher();$cron$
    );
  END IF;
END
$$;
