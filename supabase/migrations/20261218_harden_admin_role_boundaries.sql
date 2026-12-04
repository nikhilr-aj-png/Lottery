-- ============================================================================
-- Migration: 20261218_harden_admin_role_boundaries.sql
-- Purpose:
--   Enforce strict role separation at the database authorization layer:
--     1. Only Super Admins (or postgres/service_role) may modify profiles.role
--        so an 'admin' account cannot self-escalate to 'super_admin' and
--        regular users cannot alter role or status.
--     2. Only Super Admins may delete profiles via RLS DELETE policy.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.protect_profile_role_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
  IF current_user <> 'postgres'
     AND current_setting('role', true) <> 'service_role'
     AND NOT (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin')) THEN
    IF NEW.role IS DISTINCT FROM OLD.role AND NOT public.is_super_admin() THEN
      RAISE EXCEPTION 'Unauthorized: only super administrators can modify account roles.' USING ERRCODE = '42501';
    END IF;
    IF NEW.status IS DISTINCT FROM OLD.status AND NOT public.is_admin() THEN
      RAISE EXCEPTION 'Unauthorized: only administrators can modify account status.' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.protect_profile_role_update() FROM PUBLIC, anon, authenticated;

DROP POLICY IF EXISTS "profiles_delete_policy" ON public.profiles;
CREATE POLICY "profiles_delete_policy"
  ON public.profiles FOR DELETE TO authenticated
  USING ((SELECT private.is_super_admin()));
