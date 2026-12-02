-- ============================================================================
-- Migration: 20261211_auth_users_direct_email_change_guard.sql
-- Purpose:
--   Close the remaining direct GoTrue REST email-change bypass (PUT /auth/v1/user)
--   and protect auth.users against unconfirmed or confirmed @earnflow.in,
--   subdomain, or synthetic QA email targets without replacing Gmail Custom SMTP
--   (smtp.gmail.com:587 / earnflow.user@gmail.com) or altering existing users.
--
-- Design & Safety Guarantees:
--   1. Fires BEFORE INSERT OR UPDATE ON auth.users ONLY when email or email_change
--      actually changes (zero impact on login, session refresh, token verify,
--      password reset, resend, metadata updates, or soft deletion).
--   2. Runs as SECURITY DEFINER (owned by postgres) with fixed search_path
--      'public', 'pg_temp' and calls public._validate_otp_recipient_email().
--   3. Preserves NULL / empty email_change clears (used by GoTrue when an
--      email change completes or cancels), phone/anonymous NULL emails,
--      and pre-confirmed @earnflow-qa.invalid Admin API QA accounts.
--   4. Does not mutate NEW rows, perform any DML (no recursion), or leak
--      sensitive email values in error messages.
--   5. Reversible via:
--      DROP TRIGGER IF EXISTS trg_enforce_auth_users_email_policy ON auth.users;
--      DROP FUNCTION IF EXISTS public.enforce_auth_users_email_policy();
-- ============================================================================

CREATE OR REPLACE FUNCTION public.enforce_auth_users_email_policy()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_new_email text := NULLIF(lower(trim(COALESCE(NEW.email, ''))), '');
  v_old_email text := NULL;
  v_new_email_change text := NULLIF(lower(trim(COALESCE(NEW.email_change, ''))), '');
  v_old_email_change text := NULL;
  v_is_confirmed boolean := (NEW.email_confirmed_at IS NOT NULL OR NEW.confirmed_at IS NOT NULL);
  v_is_restoring boolean := false;
  v_new_email_domain text := '';
  v_validation jsonb;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    v_old_email := NULLIF(lower(trim(COALESCE(OLD.email, ''))), '');
    v_old_email_change := NULLIF(lower(trim(COALESCE(OLD.email_change, ''))), '');
    v_is_restoring := (OLD.deleted_at IS NOT NULL AND NEW.deleted_at IS NULL);

    -- Allow initial soft-delete anonymization ONLY when no pending email_change target exists
    IF OLD.deleted_at IS NULL AND NEW.deleted_at IS NOT NULL AND v_new_email_change IS NULL THEN
      RETURN NEW;
    END IF;

    -- Fast-path: login, token verify, recovery, resend, password, metadata updates
    IF NOT v_is_restoring
       AND v_new_email IS NOT DISTINCT FROM v_old_email
       AND v_new_email_change IS NOT DISTINCT FROM v_old_email_change THEN
      RETURN NEW;
    END IF;
  END IF;

  -- 1. Validate primary email whenever inserted, changed, or restored from deletion
  IF v_new_email IS NOT NULL AND (TG_OP = 'INSERT' OR v_is_restoring OR v_new_email IS DISTINCT FROM v_old_email) THEN
    IF position('@' IN v_new_email) > 1 THEN
      v_new_email_domain := substring(v_new_email FROM position('@' IN v_new_email) + 1);
    END IF;

    -- Preserve isolated pre-confirmed Admin API QA users on @earnflow-qa.invalid (zero SMTP)
    IF NOT (v_new_email_domain = 'earnflow-qa.invalid' AND v_is_confirmed) THEN
      v_validation := public._validate_otp_recipient_email(v_new_email);
      IF v_validation IS NULL OR COALESCE((v_validation->>'blocked')::boolean, true) THEN
        RAISE EXCEPTION 'Account email address is not permitted for platform authentication.'
          USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  -- 2. Validate pending email_change (always check on INSERT, restore, or change)
  IF v_new_email_change IS NOT NULL
     AND (TG_OP = 'INSERT' OR v_is_restoring OR v_new_email_change IS DISTINCT FROM v_old_email_change) THEN
    v_validation := public._validate_otp_recipient_email(v_new_email_change);
    IF v_validation IS NULL OR COALESCE((v_validation->>'blocked')::boolean, true) THEN
      RAISE EXCEPTION 'Target email address is not permitted for email updates.'
        USING ERRCODE = '22023';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_auth_users_email_policy() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.enforce_auth_users_email_policy() TO supabase_auth_admin, service_role;

DROP TRIGGER IF EXISTS trg_enforce_auth_users_email_policy ON auth.users;
CREATE TRIGGER trg_enforce_auth_users_email_policy
  BEFORE INSERT OR UPDATE ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_auth_users_email_policy();
