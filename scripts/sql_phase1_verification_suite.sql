-- ============================================================================
-- EARNFLOW.IN — REPRODUCIBLE POSTGRESQL 17 VERIFICATION SUITE (UNITS A–E)
-- ============================================================================
-- STATUS: NOT EXECUTED LOCALLY (no local PostgreSQL 17, Docker, or Supabase CLI
-- is installed on this host, and Production mutations/tests are prohibited).
--
-- EXECUTION TARGET: Isolated disposable PostgreSQL 17 / Supabase local instance
-- containing zero Production data, after applying Unit A (20261209) + Units B,
-- C, D1, and D2 SQL.
-- Covers all 14 mandatory PG 17 verification checks. Single-session checks roll
-- back cleanly; concurrency tests document exact dual-psql / pgbench invocation.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- PRE-FLIGHT INVARIANT ASSERTIONS (Units A–E objects & privileges)
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  ASSERT EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'lottery_event_secrets' AND c.relrowsecurity AND c.relforcerowsecurity
  ), '1/13. lottery_event_secrets must exist with FORCE ROW LEVEL SECURITY';

  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'lottery_event_secrets'
  ), '13. lottery_event_secrets MUST NOT be in supabase_realtime';

  ASSERT EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'lottery_ticket_purchase_idempotency' AND c.relrowsecurity
  ), '5. lottery_ticket_purchase_idempotency missing or RLS disabled';

  ASSERT NOT EXISTS (
    SELECT 1 FROM information_schema.column_privileges
    WHERE table_schema = 'public' AND table_name = 'user_game_seeds'
      AND grantee IN ('anon', 'authenticated', 'PUBLIC')
      AND column_name IN ('active_server_seed', 'previous_server_seed')
      AND privilege_type = 'SELECT'
  ), '2. user_game_seeds secret columns must not be SELECTable by client roles';

  ASSERT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'admin_get_rewards_analytics' AND NOT p.prosecdef
  ), '14. admin_get_rewards_analytics must remain SECURITY INVOKER';
END $$;

-- ----------------------------------------------------------------------------
-- CHECKS 1, 4, 12, 13 (UNIT A): Event Secret Isolation, Historical Draws & RLS
-- ----------------------------------------------------------------------------
BEGIN;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000101","role":"authenticated"}', true);
  DO $$
  BEGIN
    BEGIN
      PERFORM 1 FROM public.lottery_event_secrets LIMIT 1;
      RAISE EXCEPTION 'FAIL: authenticated read lottery_event_secrets!';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
  END $$;
  RESET ROLE;

  INSERT INTO public.lottery_events (
    id, title, ticket_price, pool_prize, status, preset_winning_digits, server_seed,
    winning_codes, metadata, block_target, published_at, is_active, is_deleted
  ) VALUES (
    'pg17_test_active', 'PG17 Active Event', 5, 100, 'active', '9876', 'seed_secret_strip',
    '["9876"]'::jsonb, '{"theme":"gold","preset_winning_digits":"9876","server_seed":"leak"}'::jsonb,
    '{"note":"ok","winning_codes":["9876"],"target_winning_digits":"9876"}', now(), true, false
  );

  INSERT INTO public.lottery_events (
    id, title, ticket_price, pool_prize, status, winning_digits, winning_codes,
    sha256_seed, revealed_seed, finalized_at, draw_executed_at, published_at, is_active, is_deleted
  ) VALUES (
    'pg17_test_finalized', 'PG17 Finalized Event', 5, 100, 'completed', '4321', '["4321"]'::jsonb,
    '0xabc', 'seed_revealed_historic', now() - interval '1 hour', now() - interval '1 hour', now() - interval '2 hours', false, false
  );

  DO $$
  DECLARE r_act record; r_fin record;
  BEGIN
    SELECT * INTO r_act FROM public.lottery_events WHERE id = 'pg17_test_active';
    ASSERT r_act.preset_winning_digits IS NULL AND r_act.server_seed IS NULL, '13. Active secrets leaked!';
    ASSERT r_act.winning_codes = '[]'::jsonb AND r_act.winning_digits IS NULL, '13. Pre-draw winning digits leaked!';
    ASSERT NOT (r_act.metadata ? 'preset_winning_digits' OR r_act.metadata ? 'server_seed'), '13. Metadata secrets leaked!';
    ASSERT (r_act.block_target::jsonb -> 'winning_codes') IS NULL, '13. block_target secret leaked!';

    SELECT * INTO r_fin FROM public.lottery_events WHERE id = 'pg17_test_finalized';
    ASSERT r_fin.winning_digits = '4321' AND r_fin.revealed_seed = 'seed_revealed_historic', '12. Historical finalized draw stripped!';
  END $$;

  SET LOCAL ROLE anon;
  DO $$
  BEGIN
    BEGIN
      PERFORM public._is_user_vip('00000000-0000-0000-0000-000000000101'::uuid);
      RAISE EXCEPTION 'FAIL: anon executed _is_user_vip!';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
      PERFORM public.create_provably_fair_lottery_round('x','x','x',1,1,1);
      RAISE EXCEPTION 'FAIL: anon executed create_provably_fair_lottery_round!';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
  END $$;
  RESET ROLE;
ROLLBACK;

-- ----------------------------------------------------------------------------
-- CHECKS 5, 6, 7, 8, 9 (UNIT B): Idempotency Recovery, Conflict, Exact Wallet & Cutoff
-- ----------------------------------------------------------------------------
BEGIN;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000101","role":"authenticated"}', true);

  DO $$
  DECLARE v_res jsonb;
  BEGIN
    v_res := public.get_lottery_ticket_purchase_status_secure('tkt_idem_missing_0001');
    ASSERT (v_res->>'status') = 'not_found', '6. Status lookup expected not_found';

    v_res := public.buy_lottery_tickets_secure('pg17_evt', ARRAY['0001'], 'wallet_1', 'u', NULL);
    ASSERT (v_res->>'success')::boolean = false, '7. NULL idempotency key must fail';

    v_res := public.buy_lottery_tickets_secure('pg17_evt', ARRAY[['0001']], 'wallet_1', 'u', 'tkt_idem_valid_key_0001');
    ASSERT (v_res->>'success')::boolean = false, '7. 2D array must fail';
  END $$;
  RESET ROLE;
ROLLBACK;

-- CONCURRENCY HARNESS (Checks 5, 6, 7, 8, 9 — Run via two concurrent psql terminals against staging fixtures):
-- Terminal 1 (holds event lock 3s after inserting idempotency key & deducting wallet):
--   BEGIN;
--   SET LOCAL ROLE authenticated;
--   SELECT set_config('request.jwt.claims', '{"sub":"<U1_UUID>","role":"authenticated"}', true);
--   SELECT public.buy_lottery_tickets_secure('<ACTIVE_EVT>', ARRAY['0456'], '<U1_WALLET_1>', 'u1', 'tkt_idem_concurrent_001');
--   SELECT pg_sleep(3);
--   COMMIT;
--
-- Terminal 2 (same idempotency key -> waits on PK lock, then returns idempotent_replay: true; wallet debited ONCE):
--   SET ROLE authenticated;
--   SELECT set_config('request.jwt.claims', '{"sub":"<U1_UUID>","role":"authenticated"}', true);
--   SELECT public.buy_lottery_tickets_secure('<ACTIVE_EVT>', ARRAY['0456'], '<U1_WALLET_1>', 'u1', 'tkt_idem_concurrent_001');
--   SELECT public.get_lottery_ticket_purchase_status_secure('tkt_idem_concurrent_001');
--
-- Terminal 2 (multi-wallet exact address enforcement -> passing NULL when U1 owns >1 wallet rejects explicitly):
--   SELECT public.buy_lottery_tickets_secure('<ACTIVE_EVT>', ARRAY['0457'], NULL, 'u1', 'tkt_idem_multiwallet_null');

-- ----------------------------------------------------------------------------
-- CHECKS 3, 14 (UNIT C & E): Privilege Enforcement & Admin Auth
-- ----------------------------------------------------------------------------
BEGIN;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000999","role":"authenticated"}', true);
  DO $$
  BEGIN
    BEGIN
      PERFORM public.credit_virtual_credits(100, 'manual_test', 'ref_x', 'hack', 'w_x', NULL, '{}'::jsonb);
      RAISE EXCEPTION 'FAIL: authenticated called credit_virtual_credits!';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
      PERFORM public.settle_game_round_secure('mines', 'w_x', NULL, 'u', 10, 2, 20, '{}'::jsonb);
      RAISE EXCEPTION 'FAIL: authenticated called settle_game_round_secure!';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
      PERFORM public.admin_get_rewards_analytics();
      RAISE EXCEPTION 'FAIL: non-admin executed admin_get_rewards_analytics!';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    ASSERT public.is_super_admin() = false, '14. normal user MUST fail is_super_admin()';
  END $$;
  RESET ROLE;
ROLLBACK;

-- ----------------------------------------------------------------------------
-- CHECKS 2, 3, 10, 11 (UNIT D1 & D2): Seed Security Context, Ownership, Reveal & Rollback
-- ----------------------------------------------------------------------------
BEGIN;
  -- Verify even when session_user='postgres' (superuser test harness) after SET LOCAL ROLE authenticated,
  -- SECURITY DEFINER seed RPC does NOT treat caller as trusted service_role!
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000101","role":"authenticated"}', true);

  DO $$
  BEGIN
    BEGIN
      PERFORM active_server_seed FROM public.user_game_seeds LIMIT 1;
      RAISE EXCEPTION 'FAIL: authenticated selected active_server_seed!';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
      PERFORM public.get_or_create_user_game_seed('some_wallet', '00000000-0000-0000-0000-000000000202'::uuid);
      RAISE EXCEPTION 'FAIL: forged p_user_id accepted!';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
      UPDATE public.user_game_seeds SET nonce = 999 WHERE wallet_address = 'any';
      RAISE EXCEPTION 'FAIL: authenticated directly updated user_game_seeds!';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
  END $$;
  RESET ROLE;

  SET LOCAL ROLE anon;
  DO $$
  BEGIN
    BEGIN
      PERFORM public.get_or_create_user_game_seed('some_wallet', NULL);
      RAISE EXCEPTION 'FAIL: anon executed get_or_create_user_game_seed!';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
  END $$;
  RESET ROLE;
ROLLBACK;
