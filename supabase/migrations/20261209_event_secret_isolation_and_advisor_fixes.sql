-- ============================================================================
-- Migration: 20261209_event_secret_isolation_and_advisor_fixes.sql
-- Purpose:
--   1. Isolate event secret digits (preset_winning_digits, pre-draw winning_codes)
--      and pre-reveal server_seed into private public.lottery_event_secrets table.
--   2. Add BEFORE INSERT OR UPDATE sanitization trigger on public.lottery_events
--      so public rows, metadata, block_target, and Supabase Realtime WAL payloads
--      NEVER expose secret digits or server_seed prior to authorized completion.
--   3. Add server-authoritative admin_create_event_secure, admin_get_event_secrets_secure,
--      and admin_set_event_pause_secure RPCs using CSPRNG (extensions.gen_random_bytes)
--      and true SHA-256 commit hashes; update admin_save_event_winning_digits_secure,
--      admin_delete_event_secure, process_lottery_lifecycle_tick, and
--      finalize_lottery_draw_secure to read/write secrets strictly in
--      public.lottery_event_secrets and use CSPRNG for random draws.
--   4. Remediate verified Supabase Security Advisor & Performance Advisor findings
--      (excluding OTP RPCs already handled by 20261208_harden_otp_rpc_privileges_and_auth.sql).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Private Event Secrets Table (Not in supabase_realtime, zero anon/auth access)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.lottery_event_secrets (
  event_id text PRIMARY KEY REFERENCES public.lottery_events(id) ON DELETE CASCADE,
  preset_winning_digits text,
  winning_codes jsonb NOT NULL DEFAULT '[]'::jsonb,
  server_seed text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid
);

ALTER TABLE public.lottery_event_secrets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lottery_event_secrets FORCE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.lottery_event_secrets FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.lottery_event_secrets TO service_role;

DO $$ BEGIN
  CREATE POLICY "lottery_event_secrets_service_only"
    ON public.lottery_event_secrets
    FOR ALL
    TO service_role
    USING (true)
    WITH CHECK (true);
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- Backfill existing secrets from public.lottery_events into public.lottery_event_secrets
-- Preserve both top-level secret columns and legacy fallback keys embedded in metadata JSONB
INSERT INTO public.lottery_event_secrets (
  event_id, preset_winning_digits, winning_codes, server_seed, created_at, updated_at
)
SELECT
  le.id,
  COALESCE(
    NULLIF(trim(COALESCE(le.preset_winning_digits, '')), ''),
    CASE
      WHEN le.metadata IS NOT NULL AND jsonb_typeof(le.metadata) = 'object'
        THEN COALESCE(
          NULLIF(trim(COALESCE(le.metadata->>'preset_winning_digits', '')), ''),
          NULLIF(trim(COALESCE(le.metadata->>'target_winning_digits', '')), '')
        )
      ELSE NULL
    END
  ),
  CASE
    WHEN le.winning_codes IS NOT NULL AND jsonb_typeof(le.winning_codes) = 'array' AND jsonb_array_length(le.winning_codes) > 0
      THEN le.winning_codes
    WHEN le.metadata IS NOT NULL AND jsonb_typeof(le.metadata) = 'object'
         AND jsonb_typeof(le.metadata->'winning_codes') = 'array' AND jsonb_array_length(le.metadata->'winning_codes') > 0
      THEN le.metadata->'winning_codes'
    WHEN le.winning_codes IS NOT NULL AND jsonb_typeof(le.winning_codes) = 'array'
      THEN le.winning_codes
    ELSE '[]'::jsonb
  END,
  COALESCE(
    NULLIF(trim(COALESCE(le.server_seed, '')), ''),
    CASE
      WHEN le.metadata IS NOT NULL AND jsonb_typeof(le.metadata) = 'object'
        THEN NULLIF(trim(COALESCE(le.metadata->>'server_seed', '')), '')
      ELSE NULL
    END
  ),
  COALESCE(le.created_at, now()),
  now()
FROM public.lottery_events le
ON CONFLICT (event_id) DO UPDATE SET
  preset_winning_digits = COALESCE(EXCLUDED.preset_winning_digits, public.lottery_event_secrets.preset_winning_digits),
  winning_codes = CASE
    WHEN jsonb_typeof(EXCLUDED.winning_codes) = 'array' AND jsonb_array_length(EXCLUDED.winning_codes) > 0
      THEN EXCLUDED.winning_codes
    ELSE public.lottery_event_secrets.winning_codes
  END,
  server_seed = COALESCE(EXCLUDED.server_seed, public.lottery_event_secrets.server_seed),
  updated_at = now();

-- ----------------------------------------------------------------------------
-- 2. Public Row Sanitization Trigger on public.lottery_events
--    Ensures preset_winning_digits, server_seed, and pre-finalization winning_codes
--    can NEVER persist on public.lottery_events or leak via REST / Realtime WAL.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.sanitize_lottery_event_public_row()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_bt jsonb;
  v_is_finalized boolean;
BEGIN
  -- Always strip secret-only columns from the public table
  NEW.preset_winning_digits := NULL;
  NEW.server_seed := NULL;

  -- Strip secret keys from metadata JSONB
  IF NEW.metadata IS NOT NULL AND jsonb_typeof(NEW.metadata) = 'object' THEN
    NEW.metadata := NEW.metadata
      - 'preset_winning_digits'
      - 'winning_codes'
      - 'target_winning_digits'
      - 'server_seed';
  END IF;

  -- Strip secret keys from block_target if stored as serialized JSON
  IF NEW.block_target IS NOT NULL AND left(trim(NEW.block_target), 1) = '{' THEN
    BEGIN
      v_bt := NEW.block_target::jsonb;
      IF jsonb_typeof(v_bt) = 'object' THEN
        NEW.block_target := (
          v_bt
            - 'preset_winning_digits'
            - 'winning_codes'
            - 'target_winning_digits'
            - 'server_seed'
        )::text;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;

  -- Preserve finalized historical draw outputs regardless of current status
  -- (e.g., completed, settled, or archived/deleted after finalization), and also
  -- treat completed/settled rows with draw_executed_at as finalized.
  -- Never treat draw_executed_at alone as finalized for active/processing rows.
  v_is_finalized := (
    NEW.finalized_at IS NOT NULL
    OR (
      lower(COALESCE(NEW.status, '')) IN ('completed', 'settled')
      AND NEW.draw_executed_at IS NOT NULL
    )
  );

  -- Before finalization, no draw outcome or seed may exist on the public row
  IF NOT v_is_finalized THEN
    NEW.winning_codes := '[]'::jsonb;
    NEW.winning_digits := NULL;
    NEW.draw_result_codes := '[]'::jsonb;
    NEW.draw_result_details := '{}'::jsonb;
    NEW.revealed_seed := NULL;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.sanitize_lottery_event_public_row() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sanitize_lottery_event_public_row() TO service_role;

DROP TRIGGER IF EXISTS trg_sanitize_lottery_events_public_row ON public.lottery_events;
CREATE TRIGGER trg_sanitize_lottery_events_public_row
  BEFORE INSERT OR UPDATE ON public.lottery_events
  FOR EACH ROW
  EXECUTE FUNCTION public.sanitize_lottery_event_public_row();

-- Sanitize all existing public.lottery_events rows cleanly (bypass expiration lock for cleanup)
-- Preserve draw outputs whenever finalized_at IS NOT NULL (or completed/settled with draw_executed_at)
DO $$
BEGIN
  PERFORM set_config('earnflow.internal_finalizing', 'true', true);
  UPDATE public.lottery_events
  SET
    preset_winning_digits = NULL,
    server_seed = NULL,
    metadata = CASE
      WHEN metadata IS NOT NULL AND jsonb_typeof(metadata) = 'object'
        THEN metadata - 'preset_winning_digits' - 'winning_codes' - 'target_winning_digits' - 'server_seed'
      ELSE metadata
    END,
    winning_codes = CASE
      WHEN finalized_at IS NOT NULL
           OR (lower(COALESCE(status, '')) IN ('completed', 'settled') AND draw_executed_at IS NOT NULL)
        THEN winning_codes
      ELSE '[]'::jsonb
    END,
    winning_digits = CASE
      WHEN finalized_at IS NOT NULL
           OR (lower(COALESCE(status, '')) IN ('completed', 'settled') AND draw_executed_at IS NOT NULL)
        THEN winning_digits
      ELSE NULL
    END,
    draw_result_codes = CASE
      WHEN finalized_at IS NOT NULL
           OR (lower(COALESCE(status, '')) IN ('completed', 'settled') AND draw_executed_at IS NOT NULL)
        THEN draw_result_codes
      ELSE '[]'::jsonb
    END,
    draw_result_details = CASE
      WHEN finalized_at IS NOT NULL
           OR (lower(COALESCE(status, '')) IN ('completed', 'settled') AND draw_executed_at IS NOT NULL)
        THEN draw_result_details
      ELSE '{}'::jsonb
    END,
    revealed_seed = CASE
      WHEN finalized_at IS NOT NULL
           OR (lower(COALESCE(status, '')) IN ('completed', 'settled') AND draw_executed_at IS NOT NULL)
        THEN revealed_seed
      ELSE NULL
    END;
END $$;

-- Tighten table-level DML grants on public.lottery_events for anon
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER ON TABLE public.lottery_events FROM PUBLIC, anon;

-- ----------------------------------------------------------------------------
-- 3. Server-Authoritative Event Creation, Pause & Secret Read RPCs (Admin Only)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_create_event_secure(p_payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'extensions', 'pg_temp'
AS $$
DECLARE
  v_admin_uid uuid := auth.uid();
  v_now_ts timestamptz := clock_timestamp();
  v_now_ms bigint := floor(EXTRACT(EPOCH FROM v_now_ts) * 1000)::bigint;
  v_title text;
  v_room_name text;
  v_room_id text;
  v_description text;
  v_badge text;
  v_currency text;
  v_event_category text;
  v_ticket_price numeric;
  v_dur_val numeric;
  v_dur_unit text;
  v_dur_ms bigint;
  v_publish_mode text;
  v_sched_iso timestamptz;
  v_published_iso timestamptz;
  v_initial_status text;
  v_is_active boolean;
  v_start_ms bigint;
  v_draw_ms bigint;
  v_cooldown_val numeric := 0;
  v_cooldown_until bigint := 0;
  v_jackpot_mode text;
  v_min_jp numeric;
  v_max_jp numeric;
  v_jp_method text;
  v_pool_prize numeric;
  v_locked_jp numeric;
  v_ticket_limit_mode text;
  v_max_total_tickets integer;
  v_max_tickets_per_user integer;
  v_winner_mode text;
  v_draw_mode text;
  v_codes_timing text;
  v_raw_codes jsonb;
  v_clean_codes text[] := ARRAY[]::text[];
  v_code text;
  v_i integer;
  v_winning_code_count integer;
  v_preset_digits text;
  v_winner_dist jsonb;
  v_new_id text;
  v_server_seed text;
  v_sha256_seed text;
  v_metadata jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid event payload.');
  END IF;

  v_currency := upper(trim(COALESCE(NULLIF(p_payload->>'currency', ''), 'USDT')));
  IF v_currency <> 'USDT' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Only USDT currency is supported.');
  END IF;

  v_title := COALESCE(NULLIF(trim(COALESCE(p_payload->>'title', p_payload->>'eventName', '')), ''), 'Four Digit Lottery Event');
  v_room_name := COALESCE(NULLIF(trim(COALESCE(p_payload->>'roomName', '')), ''), v_title);
  v_new_id := COALESCE(
    NULLIF(trim(COALESCE(p_payload->>'id', p_payload->>'eventId', '')), ''),
    'evt-' || substr(encode(extensions.gen_random_bytes(6), 'hex'), 1, 10)
  );
  v_room_id := COALESCE(NULLIF(trim(COALESCE(p_payload->>'roomId', '')), ''), 'room-' || v_new_id);
  v_description := COALESCE(NULLIF(trim(COALESCE(p_payload->>'description', p_payload->>'roomDescription', '')), ''), 'Pick lucky digits from 0000 to 9999.');
  v_badge := COALESCE(NULLIF(trim(COALESCE(p_payload->>'badge', p_payload->>'eventTag', '')), ''), upper(v_room_name));
  v_event_category := CASE WHEN lower(trim(COALESCE(p_payload->>'eventCategory', 'normal'))) = 'vip' THEN 'vip' ELSE 'normal' END;

  v_ticket_price := ROUND(COALESCE((p_payload->>'ticketPrice')::numeric, 10), 2);
  IF v_ticket_price <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Ticket price must be greater than 0 USDT.');
  END IF;

  -- Duration resolution
  IF (p_payload ? 'durationHours') OR (p_payload ? 'durationMinutes') THEN
    v_dur_val := GREATEST(1, ROUND(COALESCE((p_payload->>'durationHours')::numeric, 0) * 60 + COALESCE((p_payload->>'durationMinutes')::numeric, 0)));
    v_dur_unit := 'minutes';
    v_dur_ms := (v_dur_val * 60 * 1000)::bigint;
  ELSE
    v_dur_val := GREATEST(1, COALESCE((p_payload->>'durationValue')::numeric, 1));
    v_dur_unit := lower(trim(COALESCE(NULLIF(p_payload->>'durationUnit', ''), 'hours')));
    v_dur_ms := CASE
      WHEN v_dur_unit LIKE 'min%' THEN GREATEST(60000, (v_dur_val * 60 * 1000)::bigint)
      WHEN v_dur_unit LIKE 'day%' THEN (v_dur_val * 86400 * 1000)::bigint
      ELSE (v_dur_val * 3600 * 1000)::bigint
    END;
  END IF;

  -- Publish mode: now vs schedule
  v_publish_mode := CASE WHEN lower(trim(COALESCE(p_payload->>'publishMode', 'now'))) = 'schedule' THEN 'schedule' ELSE 'now' END;
  IF v_publish_mode = 'schedule' THEN
    IF NULLIF(trim(COALESCE(p_payload->>'scheduledPublishAt', '')), '') IS NULL THEN
      RETURN jsonb_build_object('success', false, 'error', 'Scheduled publication timestamp is required.');
    END IF;
    v_sched_iso := (p_payload->>'scheduledPublishAt')::timestamptz;
    IF v_sched_iso <= v_now_ts + interval '5 seconds' THEN
      RETURN jsonb_build_object('success', false, 'error', 'Scheduled publication time must be strictly in the future.');
    END IF;
    v_start_ms := floor(EXTRACT(EPOCH FROM v_sched_iso) * 1000)::bigint;
    v_published_iso := NULL;
    v_initial_status := 'scheduled';
    v_is_active := false;
    v_cooldown_val := GREATEST(1, ROUND((v_start_ms - v_now_ms) / 60000.0));
    v_cooldown_until := v_start_ms;
  ELSE
    v_sched_iso := NULL;
    v_published_iso := v_now_ts;
    v_start_ms := v_now_ms;
    v_initial_status := 'active';
    v_is_active := true;
  END IF;
  v_draw_ms := v_start_ms + v_dur_ms;

  -- Jackpot model
  v_jackpot_mode := CASE WHEN lower(trim(COALESCE(p_payload->>'jackpotMode', 'fixed'))) = 'range' THEN 'range' ELSE 'fixed' END;
  v_jp_method := CASE WHEN lower(trim(COALESCE(p_payload->>'jackpotSelectionMethod', 'manual'))) = 'random' THEN 'random' ELSE 'manual' END;

  IF v_jackpot_mode = 'fixed' THEN
    v_pool_prize := ROUND(COALESCE(
      (p_payload->>'fixedJackpot')::numeric,
      (p_payload->>'poolPrize')::numeric,
      (p_payload->>'initialJackpot')::numeric,
      0
    ), 2);
    IF v_pool_prize <= 0 THEN
      RETURN jsonb_build_object('success', false, 'error', 'Fixed Jackpot amount must be greater than 0 USDT.');
    END IF;
    v_min_jp := NULL;
    v_max_jp := NULL;
    v_locked_jp := v_pool_prize;
  ELSE
    v_min_jp := ROUND(COALESCE((p_payload->>'minJackpot')::numeric, (p_payload->>'minPrize')::numeric, 0), 2);
    v_max_jp := ROUND(COALESCE((p_payload->>'maxJackpot')::numeric, (p_payload->>'maxPrize')::numeric, 0), 2);
    IF v_min_jp <= 0 OR v_max_jp < v_min_jp THEN
      RETURN jsonb_build_object('success', false, 'error', 'Jackpot Range requires valid Min and Max amounts (Max >= Min > 0).');
    END IF;
    IF v_jp_method = 'manual' THEN
      v_pool_prize := ROUND(GREATEST(v_min_jp, LEAST(v_max_jp, COALESCE(
        (p_payload->>'selectedJackpotAmount')::numeric,
        (p_payload->>'selectedJackpot')::numeric,
        (p_payload->>'poolPrize')::numeric,
        v_min_jp
      ))), 2);
      v_locked_jp := v_pool_prize;
    ELSE
      v_pool_prize := v_min_jp;
      v_locked_jp := NULL;
    END IF;
  END IF;

  -- Ticket limits
  v_ticket_limit_mode := CASE WHEN lower(trim(COALESCE(p_payload->>'ticketLimitMode', 'unlimited'))) = 'limited' THEN 'limited' ELSE 'unlimited' END;
  v_max_total_tickets := CASE WHEN NULLIF(trim(COALESCE(p_payload->>'maxTotalTickets', '')), '') IS NOT NULL THEN GREATEST(1, (p_payload->>'maxTotalTickets')::integer) ELSE NULL END;
  v_max_tickets_per_user := CASE WHEN NULLIF(trim(COALESCE(p_payload->>'maxTicketsPerUser', '')), '') IS NOT NULL THEN GREATEST(1, (p_payload->>'maxTicketsPerUser')::integer) ELSE NULL END;

  -- Winner & Draw Mode
  v_winner_mode := CASE WHEN lower(trim(COALESCE(p_payload->>'winnerMode', 'single'))) = 'multiple' THEN 'multiple' ELSE 'single' END;
  v_draw_mode := CASE WHEN lower(trim(COALESCE(p_payload->>'drawMode', 'random'))) = 'preset' THEN 'preset' ELSE 'random' END;
  v_codes_timing := COALESCE(NULLIF(trim(COALESCE(p_payload->>'codesTiming', '')), ''), 'before_publishing');

  v_raw_codes := p_payload->'winningCodes';
  IF v_raw_codes IS NOT NULL AND jsonb_typeof(v_raw_codes) = 'array' THEN
    FOR v_i IN 0..(jsonb_array_length(v_raw_codes) - 1) LOOP
      v_code := regexp_replace(COALESCE(v_raw_codes->>v_i, ''), '\D', '', 'g');
      IF length(v_code) > 0 THEN
        v_code := lpad(right(v_code, 4), 4, '0');
        IF v_code ~ '^\d{4}$' AND NOT (v_code = ANY(v_clean_codes)) THEN
          v_clean_codes := array_append(v_clean_codes, v_code);
        END IF;
      END IF;
    END LOOP;
  ELSIF NULLIF(trim(COALESCE(p_payload->>'presetWinningDigits', p_payload->>'targetWinningDigits', '')), '') IS NOT NULL THEN
    v_code := regexp_replace(COALESCE(p_payload->>'presetWinningDigits', p_payload->>'targetWinningDigits', ''), '\D', '', 'g');
    IF length(v_code) > 0 THEN
      v_code := lpad(right(v_code, 4), 4, '0');
      IF v_code ~ '^\d{4}$' THEN
        v_clean_codes := ARRAY[v_code];
      END IF;
    END IF;
  END IF;

  IF v_winner_mode = 'single' AND COALESCE(array_length(v_clean_codes, 1), 0) > 1 THEN
    v_clean_codes := ARRAY[v_clean_codes[1]];
  END IF;

  IF v_draw_mode = 'preset' AND COALESCE(array_length(v_clean_codes, 1), 0) = 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Preset draw mode requires valid 4-digit winning code(s).');
  END IF;

  v_winning_code_count := CASE
    WHEN v_winner_mode = 'single' THEN 1
    ELSE GREATEST(2, COALESCE((p_payload->>'winningCodeCount')::integer, array_length(v_clean_codes, 1), (p_payload->>'winnerCount')::integer, 2))
  END;

  v_preset_digits := CASE WHEN COALESCE(array_length(v_clean_codes, 1), 0) > 0 THEN v_clean_codes[1] ELSE NULL END;

  v_winner_dist := CASE
    WHEN v_winner_mode = 'single' THEN '[{"position": 1, "percent": 100}]'::jsonb
    WHEN p_payload->'winnerDistribution' IS NOT NULL AND jsonb_typeof(p_payload->'winnerDistribution') = 'array' AND jsonb_array_length(p_payload->'winnerDistribution') > 0
      THEN p_payload->'winnerDistribution'
    ELSE '[{"position": 1, "percent": 50}, {"position": 2, "percent": 50}]'::jsonb
  END;

  -- Server-side CSPRNG seed + genuine SHA-256 commit hash
  v_server_seed := 'seed_' || encode(extensions.gen_random_bytes(32), 'hex');
  v_sha256_seed := '0x' || encode(extensions.digest(v_server_seed, 'sha256'), 'hex');

  -- Public-only metadata (strictly zero secret digits or server_seed)
  v_metadata := jsonb_build_object(
    'theme', COALESCE(NULLIF(trim(COALESCE(p_payload->>'theme', '')), ''), 'cyberpunk'),
    'banner_image', COALESCE(p_payload->>'bannerImage', ''),
    'room_name', v_room_name,
    'currency', v_currency,
    'event_category', v_event_category,
    'jackpot_mode', v_jackpot_mode,
    'min_jackpot', v_min_jp,
    'max_jackpot', v_max_jp,
    'locked_jackpot', v_locked_jp,
    'ticket_limit_mode', v_ticket_limit_mode,
    'max_total_tickets', v_max_total_tickets,
    'max_tickets_per_user', v_max_tickets_per_user,
    'draw_mode', v_draw_mode,
    'winning_code_count', v_winning_code_count,
    'codes_timing', v_codes_timing,
    'winner_mode', v_winner_mode,
    'winner_count', v_winning_code_count,
    'winner_share_percent', 100,
    'winner_distribution', v_winner_dist
  );

  INSERT INTO public.lottery_events (
    id, title, badge, event_category, game_id, room_id, room_name, description,
    currency, ticket_price, pool_prize, locked_jackpot, start_time,
    duration_value, duration_unit, draw_time, cooldown_value, cooldown_unit, cooldown_until,
    scheduled_publish_at, published_at, jackpot_mode, min_jackpot, max_jackpot,
    jackpot_selection_method, ticket_limit_mode, max_total_tickets, max_tickets_per_user,
    draw_mode, preset_winning_digits, winning_codes, winning_code_count, codes_timing,
    codes_locked, winner_mode, winner_count, winner_payout_share_percent, winner_distribution,
    status, winning_digits, participants_count, tickets_sold, sha256_seed, server_seed,
    is_active, block_target, metadata
  ) VALUES (
    v_new_id, v_title, v_badge, v_event_category, 'lottery', v_room_id, v_room_name, v_description,
    v_currency, v_ticket_price, v_pool_prize, v_locked_jp, v_start_ms,
    v_dur_val, v_dur_unit, v_draw_ms, v_cooldown_val, 'minutes', v_cooldown_until,
    v_sched_iso, v_published_iso, v_jackpot_mode, v_min_jp, v_max_jp,
    v_jp_method, v_ticket_limit_mode, v_max_total_tickets, v_max_tickets_per_user,
    v_draw_mode, NULL, '[]'::jsonb, v_winning_code_count, v_codes_timing,
    false, v_winner_mode, v_winning_code_count, 100, v_winner_dist,
    v_initial_status, NULL, 0, 0, v_sha256_seed, NULL,
    v_is_active, v_metadata::text, v_metadata
  );

  INSERT INTO public.lottery_event_secrets (
    event_id, preset_winning_digits, winning_codes, server_seed, created_at, updated_at, updated_by
  ) VALUES (
    v_new_id, v_preset_digits, to_jsonb(v_clean_codes), v_server_seed, v_now_ts, v_now_ts, v_admin_uid
  );

  INSERT INTO public.admin_audit_logs (
    admin_id, action_type, target_type, target_id, changes
  ) VALUES (
    v_admin_uid, 'CREATE_LOTTERY_EVENT', 'lottery_events', v_new_id,
    jsonb_build_object(
      'title', v_title,
      'status', v_initial_status,
      'draw_mode', v_draw_mode,
      'winner_mode', v_winner_mode,
      'winner_count', v_winning_code_count,
      'event_category', v_event_category
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'event_id', v_new_id,
    'status', v_initial_status,
    'scheduled_publish_at', v_sched_iso,
    'sha256_seed', v_sha256_seed
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_create_event_secure(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_create_event_secure(jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_get_event_secrets_secure()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_rows jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(
    jsonb_object_agg(
      les.event_id,
      jsonb_build_object(
        'event_id', les.event_id,
        'preset_winning_digits', les.preset_winning_digits,
        'winning_codes', COALESCE(les.winning_codes, '[]'::jsonb),
        'updated_at', les.updated_at
      )
    ),
    '{}'::jsonb
  )
  INTO v_rows
  FROM public.lottery_event_secrets les
  JOIN public.lottery_events le ON le.id = les.event_id
  WHERE COALESCE(le.is_deleted, false) = false;

  RETURN v_rows;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_event_secrets_secure() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_event_secrets_secure() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_set_event_pause_secure(
  p_event_id text,
  p_is_paused boolean,
  p_reason text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_event record;
  v_next_status text;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_event FROM public.lottery_events WHERE id = p_event_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Event not found.');
  END IF;

  IF COALESCE(v_event.is_deleted, false) OR v_event.status = 'deleted' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Deleted events cannot be modified.');
  END IF;

  IF v_event.finalized_at IS NOT NULL OR lower(COALESCE(v_event.status, '')) IN ('completed', 'settled') THEN
    RETURN jsonb_build_object('success', false, 'error', 'Finalized events cannot be paused or resumed.');
  END IF;

  v_next_status := CASE
    WHEN COALESCE(p_is_paused, false) THEN 'paused'
    WHEN v_event.published_at IS NULL AND v_event.scheduled_publish_at IS NOT NULL THEN 'scheduled'
    ELSE 'active'
  END;

  UPDATE public.lottery_events
  SET is_paused = COALESCE(p_is_paused, false),
      pause_reason = COALESCE(p_reason, ''),
      status = v_next_status,
      is_active = (v_next_status = 'active')
  WHERE id = p_event_id;

  INSERT INTO public.admin_audit_logs (
    admin_id, action_type, target_type, target_id, changes
  ) VALUES (
    auth.uid(),
    CASE WHEN COALESCE(p_is_paused, false) THEN 'PAUSE_EVENT' ELSE 'RESUME_EVENT' END,
    'lottery_events',
    p_event_id,
    jsonb_build_object('is_paused', COALESCE(p_is_paused, false), 'reason', p_reason, 'status', v_next_status)
  );

  RETURN jsonb_build_object('success', true, 'event_id', p_event_id, 'status', v_next_status);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_event_pause_secure(text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_event_pause_secure(text, boolean, text) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Update Existing Event / Draw / Lifecycle Functions to Use lottery_event_secrets
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_save_event_winning_digits_secure(
  p_event_id text,
  p_winning_codes jsonb,
  p_winner_mode text DEFAULT 'single'::text,
  p_draw_mode text DEFAULT 'preset'::text,
  p_payout_share_percent numeric DEFAULT 100,
  p_winner_distribution jsonb DEFAULT NULL::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_admin_uid uuid := auth.uid();
  v_event record;
  v_now_ts timestamptz := clock_timestamp();
  v_now_ms bigint;
  v_expires_at_ms bigint;
  v_dur_ms numeric;
  v_clean_codes text[] := ARRAY[]::text[];
  v_code text;
  v_i integer;
  v_mode text;
  v_draw_mode text;
  v_dist jsonb;
  v_is_sched_unpublished boolean;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  IF p_event_id IS NULL OR trim(p_event_id) = '' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Event ID is required.');
  END IF;

  SELECT * INTO v_event FROM public.lottery_events WHERE id = p_event_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Event not found: ' || p_event_id);
  END IF;

  IF COALESCE(v_event.is_deleted, false) OR v_event.status = 'deleted' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Deleted events cannot be modified.');
  END IF;

  v_now_ms := floor(EXTRACT(EPOCH FROM v_now_ts) * 1000)::bigint;
  v_is_sched_unpublished := (v_event.status IN ('scheduled', 'draft') AND v_event.published_at IS NULL);

  IF COALESCE(v_event.duration_value, 0) > 0 THEN
    v_dur_ms := CASE
      WHEN lower(COALESCE(v_event.duration_unit, 'hours')) LIKE 'min%' THEN v_event.duration_value * 60 * 1000
      WHEN lower(COALESCE(v_event.duration_unit, 'hours')) LIKE 'day%' THEN v_event.duration_value * 86400 * 1000
      ELSE v_event.duration_value * 3600 * 1000
    END;
  ELSE
    v_dur_ms := 0;
  END IF;

  v_expires_at_ms := COALESCE(
    v_event.draw_time,
    CASE WHEN COALESCE(v_event.start_time, 0) > 0 AND v_dur_ms > 0 THEN floor(v_event.start_time + v_dur_ms)::bigint ELSE 0 END
  );

  IF v_event.status IN ('completed', 'settled', 'processing', 'expired', 'result_pending')
     OR v_event.finalized_at IS NOT NULL
     OR COALESCE(v_event.codes_locked, false)
     OR (NOT v_is_sched_unpublished AND v_expires_at_ms > 0 AND v_now_ms >= v_expires_at_ms) THEN

    IF NOT COALESCE(v_event.codes_locked, false) AND v_event.status = 'active' THEN
      UPDATE public.lottery_events
      SET codes_locked = true,
          status = 'expired',
          is_active = false
      WHERE id = p_event_id;
    END IF;

    RETURN jsonb_build_object(
      'success', false,
      'locked', true,
      'error', 'Event expiration time has passed or event is finalized. Winning digits are permanently locked and cannot be edited.'
    );
  END IF;

  v_mode := CASE WHEN lower(trim(COALESCE(p_winner_mode, v_event.winner_mode, 'single'))) = 'multiple' THEN 'multiple' ELSE 'single' END;
  v_draw_mode := CASE WHEN lower(trim(COALESCE(p_draw_mode, v_event.draw_mode, 'preset'))) = 'random' THEN 'random' ELSE 'preset' END;

  IF p_winning_codes IS NULL OR jsonb_typeof(p_winning_codes) <> 'array' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Winning codes must be an array of 4-digit strings.');
  END IF;

  FOR v_i IN 0..(jsonb_array_length(p_winning_codes) - 1) LOOP
    v_code := trim(COALESCE(p_winning_codes->>v_i, ''));
    IF v_code !~ '^\d{4}$' THEN
      RETURN jsonb_build_object('success', false, 'error', 'Every winning code must be an exact 4-digit string (0000-9999), preserving leading zeros.');
    END IF;
    IF NOT (v_code = ANY(v_clean_codes)) THEN
      v_clean_codes := array_append(v_clean_codes, v_code);
    END IF;
  END LOOP;

  IF v_mode = 'single' THEN
    IF array_length(v_clean_codes, 1) IS DISTINCT FROM 1 THEN
      RETURN jsonb_build_object('success', false, 'error', 'Single Winner events must specify exactly 1 unique 4-digit winning number.');
    END IF;
    v_dist := '[{"position": 1, "percent": 100}]'::jsonb;
  ELSE
    IF COALESCE(array_length(v_clean_codes, 1), 0) < 2 THEN
      RETURN jsonb_build_object('success', false, 'error', 'Multiple Winner events require at least 2 unique 4-digit winning numbers.');
    END IF;
    IF v_event.winner_count IS NOT NULL AND v_event.winner_count >= 2 AND array_length(v_clean_codes, 1) <> v_event.winner_count THEN
      RETURN jsonb_build_object('success', false, 'error', 'Multiple Winner events require exactly ' || v_event.winner_count || ' unique winning numbers.');
    END IF;
    v_dist := COALESCE(p_winner_distribution, v_event.winner_distribution, '[{"position": 1, "percent": 50}, {"position": 2, "percent": 50}]'::jsonb);
  END IF;

  -- Store secrets strictly in private public.lottery_event_secrets (NEVER on public.lottery_events)
  INSERT INTO public.lottery_event_secrets (
    event_id, preset_winning_digits, winning_codes, created_at, updated_at, updated_by
  ) VALUES (
    p_event_id, v_clean_codes[1], to_jsonb(v_clean_codes), v_now_ts, v_now_ts, v_admin_uid
  )
  ON CONFLICT (event_id) DO UPDATE SET
    preset_winning_digits = EXCLUDED.preset_winning_digits,
    winning_codes = EXCLUDED.winning_codes,
    updated_at = v_now_ts,
    updated_by = v_admin_uid;

  UPDATE public.lottery_events
  SET winner_mode = v_mode,
      draw_mode = v_draw_mode,
      winner_count = array_length(v_clean_codes, 1),
      winning_code_count = array_length(v_clean_codes, 1),
      codes_timing = 'configured',
      winner_distribution = v_dist,
      metadata = (COALESCE(metadata, '{}'::jsonb)
        - 'preset_winning_digits' - 'winning_codes' - 'target_winning_digits' - 'server_seed')
        || jsonb_build_object(
          'winner_mode', v_mode,
          'draw_mode', v_draw_mode,
          'winner_count', array_length(v_clean_codes, 1),
          'winner_distribution', v_dist
        )
  WHERE id = p_event_id;

  INSERT INTO public.admin_audit_logs (
    admin_id, action_type, target_type, target_id, changes
  ) VALUES (
    v_admin_uid, 'SAVE_EVENT_WINNING_DIGITS', 'lottery_events', p_event_id,
    jsonb_build_object(
      'winning_codes', to_jsonb(v_clean_codes),
      'winner_mode', v_mode,
      'draw_mode', v_draw_mode
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'event_id', p_event_id,
    'winning_codes', to_jsonb(v_clean_codes),
    'preset_winning_digits', v_clean_codes[1],
    'winner_count', array_length(v_clean_codes, 1),
    'locked', false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_save_event_winning_digits_secure(text, jsonb, text, text, numeric, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_save_event_winning_digits_secure(text, jsonb, text, text, numeric, jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_delete_event_secure(
  p_event_id text,
  p_force_cancel boolean DEFAULT false,
  p_reason text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_event record;
  v_secret record;
  v_is_finalized boolean;
  v_ticket_count integer := 0;
  v_has_saved_digits boolean := false;
  v_now timestamptz := clock_timestamp();
BEGIN
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Admin privileges required.');
  END IF;

  SELECT * INTO v_event FROM public.lottery_events WHERE id = p_event_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Event not found.');
  END IF;

  IF COALESCE(v_event.is_deleted, false) OR v_event.status = 'deleted' THEN
    RETURN jsonb_build_object('success', true, 'already_deleted', true, 'event_id', p_event_id);
  END IF;

  SELECT * INTO v_secret FROM public.lottery_event_secrets WHERE event_id = p_event_id;

  v_is_finalized := (
    v_event.finalized_at IS NOT NULL
    OR (
      lower(COALESCE(v_event.status, '')) IN ('completed', 'settled')
      AND v_event.draw_executed_at IS NOT NULL
    )
  );
  v_has_saved_digits := (
    COALESCE(v_secret.preset_winning_digits, v_event.preset_winning_digits) IS NOT NULL
    OR (v_secret.winning_codes IS NOT NULL AND jsonb_typeof(v_secret.winning_codes) = 'array' AND jsonb_array_length(v_secret.winning_codes) > 0)
    OR (v_event.winning_codes IS NOT NULL AND jsonb_typeof(v_event.winning_codes) = 'array' AND jsonb_array_length(v_event.winning_codes) > 0)
  );
  SELECT COUNT(*)::integer INTO v_ticket_count FROM public.lottery_tickets WHERE event_id = p_event_id;

  IF NOT v_is_finalized AND NOT COALESCE(p_force_cancel, false) THEN
    RETURN jsonb_build_object(
      'success', false,
      'blocked_unfinalized', true,
      'has_saved_digits', v_has_saved_digits,
      'tickets_count', v_ticket_count,
      'error', 'Cannot delete an unfinalized event before final result processing completes. Use the Authorized Cancellation / Recovery workflow if aborting this draw.'
    );
  END IF;

  UPDATE public.lottery_events
  SET status = 'deleted',
      is_active = false,
      is_deleted = true,
      archived_at = COALESCE(archived_at, v_now),
      deleted_by = auth.uid(),
      deletion_reason = COALESCE(
        NULLIF(trim(COALESCE(p_reason, '')), ''),
        CASE WHEN v_is_finalized THEN 'Post-finalization admin cleanup' ELSE 'Authorized recovery cancellation' END
      )
  WHERE id = p_event_id;

  INSERT INTO public.admin_audit_logs (
    admin_id, action_type, target_type, target_id, changes
  ) VALUES (
    auth.uid(),
    CASE WHEN v_is_finalized THEN 'ARCHIVE_FINALIZED_EVENT' ELSE 'AUTHORIZED_CANCEL_EVENT' END,
    'lottery_events',
    p_event_id,
    jsonb_build_object(
      'was_finalized', v_is_finalized,
      'forced_recovery', COALESCE(p_force_cancel, false),
      'preserved_winning_digits', v_event.winning_digits,
      'preserved_preset_digits', COALESCE(v_secret.preset_winning_digits, v_event.preset_winning_digits),
      'preserved_tickets_count', v_ticket_count,
      'archived_at', v_now,
      'reason', p_reason
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'event_id', p_event_id,
    'was_finalized', v_is_finalized,
    'preserved_tickets_count', v_ticket_count,
    'archived_at', v_now
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_delete_event_secure(text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_event_secure(text, boolean, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.finalize_lottery_draw_secure(
  p_event_id text,
  p_winning_codes jsonb DEFAULT NULL::jsonb,
  p_draw_mode text DEFAULT NULL::text,
  p_custom_winner_count integer DEFAULT NULL::integer,
  p_custom_digits text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'extensions', 'pg_temp'
AS $$
DECLARE
  v_event record;
  v_secret record;
  v_codes_array text[] := ARRAY[]::text[];
  v_temp_code text;
  v_code_count integer := 1;
  v_winning_mode text;
  v_effective_draw_mode text;
  v_distribution jsonb;
  v_jackpot_mode text;
  v_min_jp numeric := 0;
  v_max_jp numeric := 0;
  v_event_prize_pool numeric := 0;
  v_actual_tickets_sold integer := 0;
  v_actual_collected numeric := 0;
  v_gross_pool numeric := 0;
  v_house_charge_total numeric := 0;
  v_net_funding_total numeric := 0;
  v_total_allocated numeric := 0;
  v_total_credited_now numeric := 0;
  v_primary_digits text;
  v_curr_code text;
  v_pos_share_percent numeric;
  v_pos_pool numeric;
  v_pos_matches text[];
  v_pos_match_count integer;
  v_payout_per_ticket numeric;
  v_matching_tkt record;
  v_resolved_uid uuid;
  v_resolved_username text;
  v_payout_id text;
  v_payout_ref text;
  v_credit_res jsonb;
  v_tx_id text;
  v_all_winning_tkt_ids text[] := ARRAY[]::text[];
  v_winning_tickets jsonb := '[]'::jsonb;
  v_finalized_at timestamptz;
  v_visibility_until timestamptz;
  v_audit_id text;
  v_revealed_seed text;
  v_client_seed text;
  v_commit_hash text;
  v_outcome_hash text;
  v_range_hash text;
  v_range_ratio numeric;
  v_temp_num integer;
  v_rand_u32 bigint;
  i integer;
BEGIN
  IF NOT (
    current_setting('role', true) = 'service_role'
    OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
    OR public.is_admin()
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Admin privileges required.');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('finalize_draw:' || p_event_id));
  PERFORM set_config('earnflow.internal_finalizing', 'true', true);

  SELECT * INTO v_event FROM public.lottery_events WHERE id = p_event_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Event not found: ' || p_event_id);
  END IF;

  IF COALESCE(v_event.is_deleted, false) OR v_event.status = 'deleted' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Deleted events cannot be finalized.');
  END IF;

  IF v_event.status IN ('completed', 'settled') THEN
    RETURN jsonb_build_object(
      'success', true,
      'already_finalized', true,
      'reconciled_stuck_status', false,
      'event_id', p_event_id,
      'winning_digits', v_event.winning_digits,
      'winning_codes', COALESCE(v_event.draw_result_codes, v_event.winning_codes),
      'finalized_at', v_event.finalized_at,
      'ticket_visibility_until', v_event.ticket_visibility_until,
      'result_published_at', v_event.result_published_at,
      'result_visible_until', v_event.result_visible_until,
      'audit_id', v_event.draw_audit_id,
      'message', 'Event is already finalized.'
    );
  END IF;

  IF v_event.finalized_at IS NOT NULL AND v_event.draw_audit_id IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.lottery_draw_audits WHERE id = v_event.draw_audit_id AND event_id = p_event_id)
       AND NOT EXISTS (SELECT 1 FROM public.lottery_tickets WHERE event_id = p_event_id AND status = 'active')
       AND NOT EXISTS (
         SELECT 1 FROM public.lottery_tickets
         WHERE event_id = p_event_id AND status = 'won' AND COALESCE(won_amount, 0) > 0 AND COALESCE(claimed, false) = false
       ) THEN
      UPDATE public.lottery_events
      SET status = 'completed',
          is_active = false,
          codes_locked = true,
          processing_error = NULL,
          processing_error_at = NULL
      WHERE id = p_event_id AND status <> 'completed';

      INSERT INTO public.admin_audit_logs (
        admin_id, action_type, target_type, target_id, changes
      ) VALUES (
        auth.uid(), 'RECOVER_FINALIZED_STATUS', 'lottery_events', p_event_id,
        jsonb_build_object(
          'previous_status', v_event.status,
          'recovered_status', 'completed',
          'draw_audit_id', v_event.draw_audit_id,
          'finalized_at', v_event.finalized_at,
          'zero_duplicate_payouts', true
        )
      );

      RETURN jsonb_build_object(
        'success', true,
        'already_finalized', true,
        'reconciled_stuck_status', true,
        'event_id', p_event_id,
        'winning_digits', v_event.winning_digits,
        'finalized_at', v_event.finalized_at,
        'audit_id', v_event.draw_audit_id,
        'message', 'Reconciled finalized event status to completed without duplicate payouts.'
      );
    END IF;
    RETURN jsonb_build_object(
      'success', false,
      'error', 'Event has finalized_at timestamp with incomplete settlement records. Manual investigation required.'
    );
  END IF;

  SELECT * INTO v_secret FROM public.lottery_event_secrets WHERE event_id = p_event_id FOR UPDATE;

  v_winning_mode := COALESCE(v_event.winner_mode, 'single');
  v_effective_draw_mode := lower(trim(COALESCE(NULLIF(trim(COALESCE(p_draw_mode, '')), ''), v_event.draw_mode, 'random')));
  v_distribution := COALESCE(v_event.winner_distribution, '[{"position": 1, "percent": 100}]'::jsonb);

  -- Prefer private lottery_event_secrets winning codes, then fallback safely
  IF v_secret.winning_codes IS NOT NULL AND jsonb_typeof(v_secret.winning_codes) = 'array' AND jsonb_array_length(v_secret.winning_codes) > 0 THEN
    FOR i IN 0..(jsonb_array_length(v_secret.winning_codes) - 1) LOOP
      v_temp_code := trim(COALESCE(v_secret.winning_codes->>i, ''));
      IF v_temp_code ~ '^\d{1,4}$' THEN
        v_temp_code := lpad(v_temp_code, 4, '0');
        IF NOT (v_temp_code = ANY(v_codes_array)) THEN
          v_codes_array := array_append(v_codes_array, v_temp_code);
        END IF;
      END IF;
    END LOOP;
  ELSIF v_secret.preset_winning_digits IS NOT NULL AND trim(v_secret.preset_winning_digits) ~ '^\d{1,4}$' THEN
    v_codes_array := ARRAY[lpad(trim(v_secret.preset_winning_digits), 4, '0')];
  ELSIF v_event.winning_codes IS NOT NULL AND jsonb_typeof(v_event.winning_codes) = 'array' AND jsonb_array_length(v_event.winning_codes) > 0 THEN
    FOR i IN 0..(jsonb_array_length(v_event.winning_codes) - 1) LOOP
      v_temp_code := trim(COALESCE(v_event.winning_codes->>i, ''));
      IF v_temp_code ~ '^\d{1,4}$' THEN
        v_temp_code := lpad(v_temp_code, 4, '0');
        IF NOT (v_temp_code = ANY(v_codes_array)) THEN
          v_codes_array := array_append(v_codes_array, v_temp_code);
        END IF;
      END IF;
    END LOOP;
  ELSIF v_event.preset_winning_digits IS NOT NULL AND trim(v_event.preset_winning_digits) ~ '^\d{1,4}$' THEN
    v_codes_array := ARRAY[lpad(trim(v_event.preset_winning_digits), 4, '0')];
  ELSIF p_winning_codes IS NOT NULL AND jsonb_typeof(p_winning_codes) = 'array' AND jsonb_array_length(p_winning_codes) > 0 THEN
    FOR i IN 0..(jsonb_array_length(p_winning_codes) - 1) LOOP
      v_temp_code := trim(COALESCE(p_winning_codes->>i, ''));
      IF v_temp_code ~ '^\d{1,4}$' THEN
        v_temp_code := lpad(v_temp_code, 4, '0');
        IF NOT (v_temp_code = ANY(v_codes_array)) THEN
          v_codes_array := array_append(v_codes_array, v_temp_code);
        END IF;
      END IF;
    END LOOP;
  ELSIF p_custom_digits IS NOT NULL AND trim(p_custom_digits) ~ '^\d{1,4}$' THEN
    v_codes_array := ARRAY[lpad(trim(p_custom_digits), 4, '0')];
  END IF;

  IF v_effective_draw_mode = 'preset' AND COALESCE(array_length(v_codes_array, 1), 0) = 0 THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', 'Winning digits have not been saved for this preset event. Cannot finalize without winning digits.'
    );
  END IF;

  v_finalized_at := clock_timestamp();
  v_visibility_until := v_finalized_at + (
    COALESCE(
      (SELECT NULLIF(trim(COALESCE(value->>'duration_hours', value->>'retention_duration_hours', '')), '')::numeric FROM public.platform_settings WHERE key = 'results_retention'),
      (SELECT NULLIF(trim(COALESCE(value->>'resultsRetentionHours', '')), '')::numeric FROM public.platform_settings WHERE key = 'global'),
      1.0
    ) * interval '1 hour'
  );

  v_revealed_seed := COALESCE(
    NULLIF(trim(COALESCE(v_event.revealed_seed, '')), ''),
    NULLIF(trim(COALESCE(v_secret.server_seed, '')), ''),
    NULLIF(trim(COALESCE(v_event.server_seed, '')), ''),
    'seed_' || encode(extensions.gen_random_bytes(32), 'hex')
  );
  v_client_seed := COALESCE(NULLIF(trim(COALESCE(v_event.client_seed, '')), ''), 'earnflow-official-draw');
  v_commit_hash := '0x' || encode(extensions.digest(v_revealed_seed, 'sha256'), 'hex');
  v_outcome_hash := encode(extensions.digest(v_revealed_seed || ':' || v_client_seed || ':' || p_event_id, 'sha256'), 'hex');

  v_code_count := CASE
    WHEN v_winning_mode = 'single' THEN 1
    ELSE GREATEST(2, COALESCE(v_event.winning_code_count, v_event.winner_count, p_custom_winner_count, 3))
  END;

  IF v_winning_mode = 'single' AND array_length(v_codes_array, 1) > 1 THEN
    v_codes_array := ARRAY[v_codes_array[1]];
  END IF;

  -- For random draws, derive first code from CSPRNG-backed outcome hash (matches verify_lottery_draw_result)
  -- and any additional distinct codes from CSPRNG extensions.gen_random_bytes(4).
  IF v_effective_draw_mode = 'random' AND COALESCE(array_length(v_codes_array, 1), 0) = 0 THEN
    v_temp_code := lpad((('x' || substr(v_outcome_hash, 1, 8))::bit(32)::bigint % 10000)::text, 4, '0');
    v_codes_array := array_append(v_codes_array, v_temp_code);
  END IF;

  WHILE COALESCE(array_length(v_codes_array, 1), 0) < v_code_count LOOP
    IF v_effective_draw_mode = 'preset' AND COALESCE(array_length(v_codes_array, 1), 0) >= 1 THEN
      EXIT;
    END IF;
    v_rand_u32 := ('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint;
    v_temp_num := abs(v_rand_u32 % 10000)::integer;
    v_temp_code := lpad(v_temp_num::text, 4, '0');
    IF NOT (v_temp_code = ANY(v_codes_array)) THEN
      v_codes_array := array_append(v_codes_array, v_temp_code);
    END IF;
  END LOOP;

  v_primary_digits := v_codes_array[1];

  -- Compute actual sales, house charge, and net funding from tickets (strict reconciliation)
  SELECT COUNT(*)::integer,
         COALESCE(SUM(COALESCE(price, 0)), 0)::numeric,
         COALESCE(SUM(COALESCE(house_charge_amount, 0)), 0)::numeric,
         COALESCE(SUM(COALESCE(net_prize_contribution, COALESCE(price, 0))), 0)::numeric
  INTO v_actual_tickets_sold, v_actual_collected, v_house_charge_total, v_net_funding_total
  FROM public.lottery_tickets
  WHERE event_id = p_event_id
    AND COALESCE(status, 'active') <> 'refunded';

  v_actual_tickets_sold := COALESCE(v_actual_tickets_sold, 0);
  v_gross_pool := ROUND(COALESCE(v_actual_collected, 0), 2);
  v_house_charge_total := ROUND(COALESCE(v_house_charge_total, 0), 2);
  v_net_funding_total := ROUND(COALESCE(v_net_funding_total, 0), 2);

  -- AUTHORITATIVE PRIZE RESOLUTION BY EVENT PRIZE MODEL (Fixed Jackpot vs Jackpot Range)
  v_jackpot_mode := lower(trim(COALESCE(v_event.jackpot_mode, 'fixed')));

  IF v_jackpot_mode = 'range' THEN
    v_min_jp := ROUND(GREATEST(0, COALESCE(v_event.min_jackpot, v_event.locked_jackpot, v_event.pool_prize, 0)), 2);
    v_max_jp := ROUND(GREATEST(v_min_jp, COALESCE(v_event.max_jackpot, v_min_jp)), 2);

    IF lower(COALESCE(v_event.jackpot_selection_method, 'manual')) = 'random' AND v_event.locked_jackpot IS NULL THEN
      v_range_hash := encode(extensions.digest(v_revealed_seed || ':' || v_client_seed || ':' || p_event_id || ':jackpot', 'sha256'), 'hex');
      v_range_ratio := (('x' || substr(v_range_hash, 1, 8))::bit(32)::bigint)::numeric / 4294967295.0;
      v_event_prize_pool := ROUND(v_min_jp + ((v_max_jp - v_min_jp) * v_range_ratio), 2);
      v_event_prize_pool := GREATEST(v_min_jp, LEAST(v_max_jp, v_event_prize_pool));
    ELSE
      v_event_prize_pool := ROUND(COALESCE(v_event.locked_jackpot, v_event.pool_prize, v_min_jp), 2);
      v_event_prize_pool := GREATEST(v_min_jp, LEAST(v_max_jp, v_event_prize_pool));
    END IF;
  ELSE
    v_event_prize_pool := ROUND(GREATEST(0, COALESCE(v_event.locked_jackpot, v_event.pool_prize, 0)), 2);
  END IF;

  -- Identify all eligible winning tickets, calculate payouts, and auto-credit winners
  FOR i IN 1..array_length(v_codes_array, 1) LOOP
    v_curr_code := v_codes_array[i];
    v_pos_matches := ARRAY[]::text[];

    IF jsonb_array_length(v_distribution) >= i THEN
      v_pos_share_percent := COALESCE((v_distribution->(i - 1)->>'percent')::numeric, (100.0 / array_length(v_codes_array, 1)));
    ELSE
      v_pos_share_percent := 100.0 / array_length(v_codes_array, 1);
    END IF;

    v_pos_pool := ROUND((v_event_prize_pool * v_pos_share_percent) / 100.0, 2);

    FOR v_matching_tkt IN
      SELECT t.id
      FROM public.lottery_tickets t
      WHERE t.event_id = p_event_id
        AND t.status = 'active'
        AND lpad(regexp_replace(t.ticket_number::text, '\D', '', 'g'), 4, '0') = v_curr_code
      ORDER BY t.created_at ASC
    LOOP
      v_pos_matches := array_append(v_pos_matches, v_matching_tkt.id);
    END LOOP;

    v_pos_match_count := COALESCE(array_length(v_pos_matches, 1), 0);

    IF v_pos_match_count > 0 THEN
      v_payout_per_ticket := ROUND(v_pos_pool / v_pos_match_count, 2);

      FOR v_matching_tkt IN
        SELECT t.id, t.user_id, t.user_address, t.username, t.ticket_number
        FROM public.lottery_tickets t
        WHERE t.id = ANY(v_pos_matches)
        ORDER BY t.created_at ASC
        FOR UPDATE
      LOOP
        SELECT COALESCE(
          v_matching_tkt.user_id,
          (SELECT lw.user_id FROM public.lottery_wallets lw WHERE v_matching_tkt.user_address IS NOT NULL AND lower(lw.address) = lower(v_matching_tkt.user_address) LIMIT 1),
          (SELECT p.id FROM public.profiles p WHERE p.trc20_address IS NOT NULL AND v_matching_tkt.user_address IS NOT NULL AND lower(p.trc20_address) = lower(v_matching_tkt.user_address) LIMIT 1)
        ) INTO v_resolved_uid;

        IF v_resolved_uid IS NULL AND (v_matching_tkt.user_address IS NULL OR trim(v_matching_tkt.user_address) = '') THEN
          RAISE EXCEPTION 'Unable to resolve authenticated winner owner for ticket % in event %.', v_matching_tkt.id, p_event_id;
        END IF;

        SELECT COALESCE(
          NULLIF(regexp_replace(COALESCE(
            (SELECT p.username FROM public.profiles p WHERE p.id = v_resolved_uid LIMIT 1),
            v_matching_tkt.username
          ), '^@+', ''), ''),
          CASE WHEN v_matching_tkt.user_address IS NOT NULL AND length(v_matching_tkt.user_address) > 10
            THEN left(v_matching_tkt.user_address, 6) || '...' || right(v_matching_tkt.user_address, 4)
            ELSE 'Player'
          END
        ) INTO v_resolved_username;

        v_payout_id := 'wp-' || p_event_id || '-' || v_matching_tkt.id;
        v_payout_ref := 'lottery-' || p_event_id || '-' || v_matching_tkt.id;
        v_tx_id := NULL;

        IF v_payout_per_ticket > 0 THEN
          v_credit_res := public._internal_credit_virtual_credits(
            v_payout_per_ticket,
            'lottery_win',
            v_payout_ref,
            'Four-Digit Lottery Winner Reward – #' || v_curr_code || ' (' || COALESCE(v_event.title, 'Lottery Draw') || ')',
            v_matching_tkt.user_address,
            v_resolved_uid,
            jsonb_build_object(
              'payout_id', v_payout_id,
              'payout_type', 'lottery_win',
              'payout_reference', v_payout_ref,
              'event_id', p_event_id,
              'event_title', v_event.title,
              'ticket_id', v_matching_tkt.id,
              'winning_digits', v_curr_code,
              'position', i,
              'auto_credited', true
            )
          );

          IF NOT COALESCE((v_credit_res->>'success')::boolean, false) THEN
            RAISE EXCEPTION 'Automatic winner wallet credit failed for ticket %: %',
              v_matching_tkt.id, COALESCE(v_credit_res->>'error', 'Unknown error');
          END IF;

          v_tx_id := v_credit_res->>'transaction_id';
          IF NOT COALESCE((v_credit_res->>'already_processed')::boolean, false) THEN
            v_total_credited_now := ROUND(v_total_credited_now + v_payout_per_ticket, 2);
          END IF;
        END IF;

        INSERT INTO public.winner_payouts (
          id, event_id, event_title, ticket_id, user_id,
          winner_address, winner_username, winning_digits,
          tickets_sold, ticket_price, total_pool_collected,
          winner_share_percent, calculated_amount, payout_amount, max_allowed_amount,
          status, tx_hash, approved_at, position, currency, payout_type, payout_reference, notes, created_at
        ) VALUES (
          v_payout_id, p_event_id, v_event.title, v_matching_tkt.id, v_resolved_uid,
          COALESCE(NULLIF(v_credit_res->>'wallet_address', ''), v_matching_tkt.user_address, ''),
          v_resolved_username, v_curr_code,
          v_actual_tickets_sold, COALESCE(v_event.ticket_price, 0), v_gross_pool,
          ROUND(v_pos_share_percent, 2),
          v_payout_per_ticket, v_payout_per_ticket, GREATEST(v_pos_pool, v_payout_per_ticket),
          'completed', COALESCE(v_tx_id, v_payout_ref), v_finalized_at,
          i, 'USDT', 'lottery_win', v_payout_ref,
          CASE WHEN v_pos_match_count > 1
            THEN 'Auto-credited directly to user wallet · Tie-split across ' || v_pos_match_count || ' matching tickets'
            ELSE 'Auto-credited directly to user wallet on draw settlement'
          END,
          v_finalized_at
        )
        ON CONFLICT (id) DO UPDATE SET
          status = 'completed',
          tx_hash = COALESCE(EXCLUDED.tx_hash, public.winner_payouts.tx_hash),
          approved_at = COALESCE(public.winner_payouts.approved_at, EXCLUDED.approved_at),
          failure_reason = NULL;

        UPDATE public.lottery_tickets
        SET status = 'won',
            won_amount = v_payout_per_ticket,
            claimed = true,
            match_tier = 'EXACT 4/4 MATCH (POS #' || i || ')'
        WHERE id = v_matching_tkt.id;

        v_all_winning_tkt_ids := array_append(v_all_winning_tkt_ids, v_matching_tkt.id);
        v_total_allocated := ROUND(v_total_allocated + v_payout_per_ticket, 2);

        v_winning_tickets := v_winning_tickets || jsonb_build_object(
          'ticket_id', v_matching_tkt.id,
          'user_id', v_resolved_uid,
          'position', i,
          'code', v_curr_code,
          'payout', v_payout_per_ticket,
          'ledger_tx_id', v_tx_id,
          'auto_credited', true
        );
      END LOOP;
    END IF;
  END LOOP;

  -- Mark remaining active tickets lost
  UPDATE public.lottery_tickets
  SET status = 'lost',
      match_tier = 'NO MATCH',
      won_amount = 0
  WHERE event_id = p_event_id AND status = 'active';

  v_audit_id := 'draw_audit_' || to_char(v_finalized_at, 'YYYYMMDDHH24MISS') || '_' || substr(encode(extensions.gen_random_bytes(3), 'hex'), 1, 6);

  INSERT INTO public.lottery_draw_audits (
    id, event_id, event_title, draw_timestamp, winning_digits,
    commit_hash, revealed_seed, client_seed, outcome_hash,
    tickets_snapshot_count, winner_count, total_payout_fc, verified, metadata, created_at
  ) VALUES (
    v_audit_id, p_event_id, v_event.title, v_finalized_at, v_primary_digits,
    v_commit_hash, v_revealed_seed, v_client_seed, v_outcome_hash,
    v_actual_tickets_sold, COALESCE(array_length(v_all_winning_tkt_ids, 1), 0), v_total_allocated,
    true,
    jsonb_build_object(
      'winning_codes', to_jsonb(v_codes_array),
      'draw_mode', v_effective_draw_mode,
      'prize_model', v_jackpot_mode,
      'configured_prize_pool', v_event_prize_pool,
      'gross_ticket_sales', v_gross_pool,
      'house_charge_collected', v_house_charge_total,
      'net_prize_funding', v_net_funding_total,
      'auto_credited_wallets', true,
      'ticket_visibility_until', v_visibility_until
    ),
    v_finalized_at
  );

  -- Mark Completed ONLY as the final atomic step
  UPDATE public.lottery_events
  SET status = 'completed',
      is_active = false,
      codes_locked = true,
      tickets_sold = v_actual_tickets_sold,
      gross_ticket_sales = v_gross_pool,
      house_charge_collected = v_house_charge_total,
      net_prize_funding = v_net_funding_total,
      pool_prize = v_event_prize_pool,
      locked_jackpot = v_event_prize_pool,
      winning_digits = v_primary_digits,
      winning_codes = to_jsonb(v_codes_array),
      draw_result_codes = to_jsonb(v_codes_array),
      draw_result_details = jsonb_build_object(
        'codes', to_jsonb(v_codes_array),
        'winning_tickets', v_winning_tickets,
        'tickets_sold', v_actual_tickets_sold,
        'gross_pool', v_gross_pool,
        'house_charge_collected', v_house_charge_total,
        'net_prize_funding', v_net_funding_total,
        'prize_model', v_jackpot_mode,
        'configured_prize_pool', v_event_prize_pool,
        'min_jackpot', v_event.min_jackpot,
        'max_jackpot', v_event.max_jackpot,
        'total_allocated', v_total_allocated,
        'distributable_pool', v_event_prize_pool,
        'auto_credited', true,
        'winner_count', COALESCE(array_length(v_all_winning_tkt_ids, 1), 0)
      ),
      sha256_seed = v_commit_hash,
      revealed_seed = v_revealed_seed,
      client_seed = v_client_seed,
      draw_audit_id = v_audit_id,
      draw_executed_at = v_finalized_at,
      finalized_at = v_finalized_at,
      ticket_visibility_until = v_visibility_until,
      result_published_at = v_finalized_at,
      result_visible_until = v_visibility_until,
      processing_error = NULL,
      processing_error_at = NULL
  WHERE id = p_event_id;

  INSERT INTO public.admin_audit_logs (
    admin_id, action_type, target_type, target_id, changes
  ) VALUES (
    auth.uid(), 'FINALIZE_LOTTERY_DRAW', 'lottery_events', p_event_id,
    jsonb_build_object(
      'winning_digits', v_primary_digits,
      'winning_codes', to_jsonb(v_codes_array),
      'prize_model', v_jackpot_mode,
      'configured_prize_pool', v_event_prize_pool,
      'gross_ticket_sales', v_gross_pool,
      'house_charge_collected', v_house_charge_total,
      'total_allocated', v_total_allocated,
      'total_credited_now', v_total_credited_now,
      'winner_count', COALESCE(array_length(v_all_winning_tkt_ids, 1), 0),
      'auto_credited', true,
      'ticket_visibility_until', v_visibility_until
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'event_id', p_event_id,
    'winning_digits', v_primary_digits,
    'winning_codes', to_jsonb(v_codes_array),
    'prize_model', v_jackpot_mode,
    'configured_prize_pool', v_event_prize_pool,
    'gross_pool', v_gross_pool,
    'house_charge_collected', v_house_charge_total,
    'net_prize_funding', v_net_funding_total,
    'distributable_pool', v_event_prize_pool,
    'total_allocated', v_total_allocated,
    'total_paid_out', v_total_allocated,
    'auto_credited', true,
    'winner_count', COALESCE(array_length(v_all_winning_tkt_ids, 1), 0),
    'finalized_at', v_finalized_at,
    'result_published_at', v_finalized_at,
    'result_visible_until', v_visibility_until,
    'ticket_visibility_until', v_visibility_until,
    'audit_id', v_audit_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.finalize_lottery_draw_secure(text, jsonb, text, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.finalize_lottery_draw_secure(text, jsonb, text, integer, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.process_lottery_lifecycle_tick()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'extensions', 'pg_temp'
AS $$
DECLARE
  v_now_ts timestamptz := clock_timestamp();
  v_now_ms bigint := (EXTRACT(EPOCH FROM v_now_ts) * 1000)::bigint;
  v_evt record;
  v_window_end bigint;
  v_dur_ms bigint;
  v_dur_num numeric;
  v_unit text;
  v_published_count integer := 0;
  v_expired_count integer := 0;
  v_finalized_count integer := 0;
  v_reconciled_count integer := 0;
  v_pending_count integer := 0;
  v_has_digits boolean;
  v_res jsonb;
BEGIN
  -- 0. Automatically expire elapsed time-based VIP memberships
  PERFORM public.expire_vip_memberships_tick();

  -- 1. Publish Scheduled events once their UTC scheduled_publish_at arrives
  FOR v_evt IN
    SELECT id, duration_value, duration_unit, scheduled_publish_at
    FROM public.lottery_events
    WHERE status = 'scheduled'
      AND published_at IS NULL
      AND scheduled_publish_at IS NOT NULL
      AND scheduled_publish_at <= v_now_ts
      AND COALESCE(is_deleted, false) = false
      AND COALESCE(is_paused, false) = false
  LOOP
    PERFORM pg_advisory_xact_lock(hashtext('publish_sched:' || v_evt.id));

    v_dur_num := GREATEST(1, COALESCE(v_evt.duration_value, 60));
    v_unit := lower(COALESCE(v_evt.duration_unit, 'minutes'));
    v_dur_ms := CASE
      WHEN v_unit LIKE 'min%' THEN (v_dur_num * 60 * 1000)::bigint
      WHEN v_unit LIKE 'day%' THEN (v_dur_num * 86400 * 1000)::bigint
      ELSE (v_dur_num * 3600 * 1000)::bigint
    END;

    UPDATE public.lottery_events
    SET status = 'active',
        is_active = true,
        published_at = v_now_ts,
        start_time = (EXTRACT(EPOCH FROM v_evt.scheduled_publish_at) * 1000)::bigint,
        draw_time = (EXTRACT(EPOCH FROM v_evt.scheduled_publish_at) * 1000)::bigint + v_dur_ms
    WHERE id = v_evt.id
      AND status = 'scheduled'
      AND published_at IS NULL;

    IF FOUND THEN
      INSERT INTO public.admin_audit_logs (
        admin_id, action_type, target_type, target_id, changes
      ) VALUES (
        NULL, 'AUTO_PUBLISH_SCHEDULED_EVENT', 'lottery_events', v_evt.id,
        jsonb_build_object('scheduled_publish_at', v_evt.scheduled_publish_at, 'published_at', v_now_ts)
      );
      v_published_count := v_published_count + 1;
    END IF;
  END LOOP;

  -- 2. Transition elapsed active events strictly to 'expired' & lock winning digits
  FOR v_evt IN
    SELECT id, start_time, draw_time, duration_value, duration_unit
    FROM public.lottery_events
    WHERE status = 'active'
      AND COALESCE(is_deleted, false) = false
      AND COALESCE(is_paused, false) = false
  LOOP
    v_window_end := public._compute_event_window_end(
      v_evt.start_time, v_evt.draw_time, v_evt.duration_value::text, v_evt.duration_unit
    );
    IF v_window_end > 0 AND v_now_ms >= v_window_end THEN
      UPDATE public.lottery_events
      SET status = 'expired',
          is_active = false,
          codes_locked = true
      WHERE id = v_evt.id AND status = 'active';
      v_expired_count := v_expired_count + 1;
    END IF;
  END LOOP;

  -- 3. Safely reconcile events stuck in processing/result_pending that already completed finalization
  FOR v_evt IN
    SELECT id
    FROM public.lottery_events
    WHERE status IN ('expired', 'processing', 'result_pending')
      AND finalized_at IS NOT NULL
      AND draw_audit_id IS NOT NULL
      AND COALESCE(is_deleted, false) = false
  LOOP
    BEGIN
      v_res := public.finalize_lottery_draw_secure(v_evt.id);
      IF COALESCE((v_res->>'reconciled_stuck_status')::boolean, false) THEN
        v_reconciled_count := v_reconciled_count + 1;
      ELSIF NOT COALESCE((v_res->>'success')::boolean, false) THEN
        UPDATE public.lottery_events
        SET processing_error = COALESCE(v_res->>'error', 'Reconciliation blocked for manual review'),
            processing_error_at = v_now_ts
        WHERE id = v_evt.id;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      UPDATE public.lottery_events
      SET processing_error = SQLERRM,
          processing_error_at = v_now_ts
      WHERE id = v_evt.id;
    END;
  END LOOP;

  -- 4. Process unfinalized Expired / Processing / Result Pending events automatically
  --    Read saved preset digits from private public.lottery_event_secrets
  FOR v_evt IN
    SELECT le.id, le.draw_mode,
           COALESCE(les.preset_winning_digits, le.preset_winning_digits) AS secret_preset_digits,
           COALESCE(les.winning_codes, le.winning_codes) AS secret_winning_codes
    FROM public.lottery_events le
    LEFT JOIN public.lottery_event_secrets les ON les.event_id = le.id
    WHERE le.status IN ('expired', 'processing', 'result_pending')
      AND COALESCE(le.is_deleted, false) = false
      AND COALESCE(le.is_paused, false) = false
      AND le.finalized_at IS NULL
  LOOP
    v_has_digits := (
      (v_evt.secret_preset_digits IS NOT NULL AND trim(v_evt.secret_preset_digits) ~ '^\d{1,4}$')
      OR (v_evt.secret_winning_codes IS NOT NULL AND jsonb_typeof(v_evt.secret_winning_codes) = 'array' AND jsonb_array_length(v_evt.secret_winning_codes) > 0)
    );

    IF lower(COALESCE(v_evt.draw_mode, 'random')) = 'random' OR v_has_digits THEN
      BEGIN
        UPDATE public.lottery_events
        SET status = 'processing',
            codes_locked = true,
            processing_started_at = COALESCE(processing_started_at, v_now_ts),
            processing_attempts = COALESCE(processing_attempts, 0) + 1
        WHERE id = v_evt.id AND finalized_at IS NULL;

        v_res := public.finalize_lottery_draw_secure(v_evt.id);
        IF COALESCE((v_res->>'success')::boolean, false) THEN
          v_finalized_count := v_finalized_count + 1;
        ELSE
          UPDATE public.lottery_events
          SET status = 'processing',
              processing_error = COALESCE(v_res->>'error', 'Finalization returned unsuccessful status'),
              processing_error_at = v_now_ts
          WHERE id = v_evt.id AND finalized_at IS NULL;
          v_pending_count := v_pending_count + 1;
        END IF;
      EXCEPTION WHEN OTHERS THEN
        UPDATE public.lottery_events
        SET status = 'processing',
            processing_error = SQLERRM,
            processing_error_at = v_now_ts
        WHERE id = v_evt.id AND finalized_at IS NULL;
        v_pending_count := v_pending_count + 1;
      END;
    ELSE
      UPDATE public.lottery_events
      SET status = 'result_pending',
          codes_locked = true,
          processing_error = 'Awaiting winning 4-digit code configuration before finalization.',
          processing_error_at = v_now_ts
      WHERE id = v_evt.id AND finalized_at IS NULL;
      v_pending_count := v_pending_count + 1;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'server_now_ms', v_now_ms,
    'auto_published', v_published_count,
    'transitioned_expired', v_expired_count,
    'reconciled_stuck', v_reconciled_count,
    'auto_finalized', v_finalized_count,
    'awaiting_or_errored', v_pending_count
  );
END;
$$;

REVOKE ALL ON FUNCTION public.process_lottery_lifecycle_tick() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_lottery_lifecycle_tick() TO service_role;

-- ----------------------------------------------------------------------------
-- 5. Security Advisor Remediations (Non-OTP; preserves 20261208 scope cleanly)
-- ----------------------------------------------------------------------------

-- 5A. Fix 4 mutable search_path WARN lints
ALTER FUNCTION public.get_server_time_ms() SET search_path TO 'public', 'pg_temp';
ALTER FUNCTION public._compute_event_window_end(bigint, bigint, text, text) SET search_path TO 'public', 'pg_temp';
ALTER FUNCTION public._resolve_vip_reward_amount(boolean, numeric, numeric, text) SET search_path TO 'public', 'pg_temp';
ALTER FUNCTION public._compute_vip_expiry(timestamptz, text) SET search_path TO 'public', 'pg_temp';

-- 5B. Fix 3 rls_enabled_no_policy tables & revoke excess anon/authenticated grants
REVOKE ALL ON TABLE public.archived_legacy_game_rounds FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.archived_legacy_game_rounds TO service_role;
DO $$ BEGIN
  CREATE POLICY "archived_legacy_game_rounds_service_only"
    ON public.archived_legacy_game_rounds FOR ALL TO service_role USING (true) WITH CHECK (true);
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

REVOKE ALL ON TABLE public.legacy_flo_reconciliation FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.legacy_flo_reconciliation TO service_role;
DO $$ BEGIN
  CREATE POLICY "legacy_flo_reconciliation_service_only"
    ON public.legacy_flo_reconciliation FOR ALL TO service_role USING (true) WITH CHECK (true);
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

REVOKE ALL ON TABLE public.security_rate_limits FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.security_rate_limits TO service_role;
DO $$ BEGIN
  CREATE POLICY "security_rate_limits_service_only"
    ON public.security_rate_limits FOR ALL TO service_role USING (true) WITH CHECK (true);
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- Clean excess anon/authenticated DML grants on admin_audit_logs
REVOKE ALL ON TABLE public.admin_audit_logs FROM PUBLIC, anon;
REVOKE UPDATE, DELETE, TRUNCATE, TRIGGER ON TABLE public.admin_audit_logs FROM authenticated;
GRANT SELECT, INSERT ON TABLE public.admin_audit_logs TO authenticated;
GRANT ALL ON TABLE public.admin_audit_logs TO service_role;

-- 5C. Harden _is_user_vip & split lottery_events_select_policy without breaking internal referrer VIP checks
--     (postgres-owned SECURITY DEFINER RPCs like buy_lottery_tickets_secure, process_referral_registration,
--     and process_confirmed_deposit_secure pass v_referrer_id <> auth.uid() internally)
CREATE OR REPLACE FUNCTION public._is_user_vip(p_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT CASE
    WHEN p_user_id IS NULL THEN false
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

REVOKE ALL ON FUNCTION public._is_user_vip(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._is_user_vip(uuid) TO service_role;

DROP POLICY IF EXISTS "lottery_events_select_policy" ON public.lottery_events;
DROP POLICY IF EXISTS "lottery_events_select_anon" ON public.lottery_events;
DROP POLICY IF EXISTS "lottery_events_select_authenticated" ON public.lottery_events;

CREATE POLICY "lottery_events_select_anon"
  ON public.lottery_events
  FOR SELECT
  TO anon
  USING (
    COALESCE(is_deleted, false) = false
    AND lower(COALESCE(status, ''::text)) <> ALL (ARRAY['draft'::text, 'scheduled'::text, 'deleted'::text])
    AND (
      published_at IS NOT NULL
      OR lower(COALESCE(status, ''::text)) = ANY (ARRAY['active'::text, 'completed'::text, 'ended'::text, 'settled'::text, 'expired'::text, 'processing'::text, 'result_pending'::text])
    )
    AND lower(COALESCE(event_category, 'normal'::text)) <> 'vip'::text
  );

CREATE POLICY "lottery_events_select_authenticated"
  ON public.lottery_events
  FOR SELECT
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      COALESCE(is_deleted, false) = false
      AND lower(COALESCE(status, ''::text)) <> ALL (ARRAY['draft'::text, 'scheduled'::text, 'deleted'::text])
      AND (
        published_at IS NOT NULL
        OR lower(COALESCE(status, ''::text)) = ANY (ARRAY['active'::text, 'completed'::text, 'ended'::text, 'settled'::text, 'expired'::text, 'processing'::text, 'result_pending'::text])
      )
      AND (
        lower(COALESCE(event_category, 'normal'::text)) <> 'vip'::text
        OR EXISTS (
          SELECT 1
          FROM public.profiles pr
          WHERE pr.id = (SELECT auth.uid())
            AND COALESCE(pr.player_type, 'normal'::text) = 'vip'::text
            AND COALESCE(pr.vip_status, 'inactive'::text) = 'active'::text
            AND (pr.vip_expires_at IS NULL OR pr.vip_expires_at > clock_timestamp())
        )
      )
    )
  );

-- 5D. Revoke unintended PUBLIC/anon/authenticated EXECUTE privileges on SECURITY DEFINER functions
-- (Leaving 20261208 OTP functions untouched)
REVOKE ALL ON FUNCTION public.protect_profile_sensitive_columns() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.protect_profile_sensitive_columns() TO service_role;

REVOKE ALL ON FUNCTION public.expire_vip_memberships_tick() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.expire_vip_memberships_tick() TO service_role;

REVOKE ALL ON FUNCTION public.get_authoritative_referral_settings() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_authoritative_referral_settings() TO service_role;

REVOKE ALL ON FUNCTION public.admin_process_withdrawal_secure(text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_process_withdrawal_secure(text, text, text, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.admin_update_referral_settings_secure(jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_referral_settings_secure(jsonb, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.get_user_tickets_with_events() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_user_tickets_with_events() TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.process_referral_registration(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.process_referral_registration(text, text, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.purchase_vip_membership_secure(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.purchase_vip_membership_secure(text, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.request_withdrawal_secure(numeric, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_withdrawal_secure(numeric, text, text, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.sync_my_vip_expiry_secure() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sync_my_vip_expiry_secure() TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.create_provably_fair_lottery_round(text, text, text, numeric, numeric, bigint, text, text, text, numeric, numeric, numeric, integer, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_provably_fair_lottery_round(text, text, text, numeric, numeric, bigint, text, text, text, numeric, numeric, numeric, integer, text) TO service_role;

-- ----------------------------------------------------------------------------
-- 6. Performance Advisor Remediations
-- ----------------------------------------------------------------------------

-- 6A. Drop duplicate identical unique indexes on public.wallet_ledger (keep uq_wallet_ledger_ref_type)
DROP INDEX IF EXISTS public.idx_wallet_ledger_idempotency;
DROP INDEX IF EXISTS public.idx_wallet_ledger_ref_type_unique;

-- 6B. Fix auth_rls_initplan on vip_membership_logs & otp_request_logs
DROP POLICY IF EXISTS "vip_membership_logs_select_own_or_admin" ON public.vip_membership_logs;
CREATE POLICY "vip_membership_logs_select_own_or_admin"
  ON public.vip_membership_logs
  FOR SELECT
  TO authenticated
  USING (
    (user_id = (SELECT auth.uid()))
    OR (SELECT public.is_admin())
  );

DROP POLICY IF EXISTS "Admins read otp_request_logs" ON public.otp_request_logs;
CREATE POLICY "Admins read otp_request_logs"
  ON public.otp_request_logs
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.profiles p
      WHERE p.id = (SELECT auth.uid())
        AND p.role IN ('admin', 'super_admin')
    )
  );

-- 6C. Add covering indexes for the 3 unindexed foreign keys on public.winner_payouts
CREATE INDEX IF NOT EXISTS idx_winner_payouts_cancelled_by
  ON public.winner_payouts (cancelled_by);

CREATE INDEX IF NOT EXISTS idx_winner_payouts_deleted_by
  ON public.winner_payouts (deleted_by);

CREATE INDEX IF NOT EXISTS idx_winner_payouts_processed_by
  ON public.winner_payouts (processed_by);
