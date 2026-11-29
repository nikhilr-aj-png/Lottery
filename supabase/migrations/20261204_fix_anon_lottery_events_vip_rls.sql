-- ============================================================================
-- Migration: 20261204_fix_anon_lottery_events_vip_rls.sql
-- Purpose:
--   Allow unauthenticated (anon) visitors to evaluate public lottery_events RLS
--   and receive Realtime updates for published normal events/results cleanly,
--   while strictly returning false for anon inside _is_user_vip so VIP events
--   and UUID enumeration remain blocked.
-- ============================================================================

CREATE OR REPLACE FUNCTION public._is_user_vip(p_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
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

REVOKE ALL ON FUNCTION public._is_user_vip(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._is_user_vip(uuid) TO anon, authenticated, service_role;
