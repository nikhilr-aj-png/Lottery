-- ============================================================================
-- Migration: 20261213_notification_and_broadcast_center.sql
-- Purpose:
--   1. Implement the EarnFlow.in Notification & Broadcast Center:
--      - `public.admin_broadcasts` (draft, scheduled, sent; normal & special)
--      - `public.broadcast_threads` (strictly private per-user 1-to-1 threads)
--      - `public.broadcast_messages` (private user <-> admin conversation history)
--   2. Strictly validate optional Special Message links server-side against
--      the YouTube, Instagram, and Facebook HTTPS allowlist only.
--   3. Extend `public.user_notifications` with category, broadcast/thread links,
--      safe transaction/event references, and per-user idempotency keys.
--   4. Harden legacy `user_notifications` RPCs (strictly bound to `auth.uid()`)
--      and prevent users from tampering with immutable notification content.
--   5. Deliver automated idempotent notifications at genuine final/relevant
--      states for Lottery Events, Deposits, and Withdrawals.
--   6. Support safe scheduled broadcast delivery via existing lifecycle tick.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Strict Supported Link Validator (YouTube, Instagram, Facebook HTTPS ONLY)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._validate_broadcast_link(
  p_url text,
  p_platform text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_url text := trim(COALESCE(p_url, ''));
  v_plat text := NULLIF(lower(trim(COALESCE(p_platform, ''))), '');
  v_without_scheme text;
  v_authority text;
  v_host text;
  v_detected text;
BEGIN
  IF v_plat IS NOT NULL AND v_plat NOT IN ('youtube', 'instagram', 'facebook') THEN
    RETURN jsonb_build_object(
      'valid', false,
      'error', 'Unsupported link platform. Only YouTube, Instagram, and Facebook are allowed.'
    );
  END IF;

  IF v_url = '' THEN
    IF v_plat IS NOT NULL THEN
      RETURN jsonb_build_object(
        'valid', false,
        'error', 'A valid https:// URL is required when a link platform is selected.'
      );
    END IF;
    RETURN jsonb_build_object(
      'valid', true,
      'has_link', false,
      'platform', NULL,
      'clean_url', NULL
    );
  END IF;

  IF length(v_url) > 1000 THEN
    RETURN jsonb_build_object(
      'valid', false,
      'error', 'Link URL exceeds maximum length (1000 characters).'
    );
  END IF;

  -- Reject whitespace, control characters, and backslashes
  IF v_url ~ '[\x00-\x20\x7F\\]' THEN
    RETURN jsonb_build_object(
      'valid', false,
      'error', 'Malformed URL: whitespace, backslashes, or control characters are not permitted.'
    );
  END IF;

  -- Must start strictly with https:// (blocks http:, javascript:, data:, vbscript:, etc.)
  IF lower(left(v_url, 8)) <> 'https://' THEN
    RETURN jsonb_build_object(
      'valid', false,
      'error', 'Only secure https:// links from YouTube, Instagram, or Facebook are permitted.'
    );
  END IF;

  v_without_scheme := substr(v_url, 9);
  v_authority := split_part(split_part(split_part(v_without_scheme, '/', 1), '?', 1), '#', 1);

  IF v_authority = '' OR position('@' IN v_authority) > 0 OR position(':' IN v_authority) > 0 THEN
    RETURN jsonb_build_object(
      'valid', false,
      'error', 'Unsafe or malformed URL: credentials and custom ports are not permitted.'
    );
  END IF;

  v_host := lower(v_authority);

  IF v_host IN ('youtube.com', 'www.youtube.com', 'm.youtube.com', 'youtu.be') THEN
    v_detected := 'youtube';
  ELSIF v_host IN ('instagram.com', 'www.instagram.com', 'm.instagram.com') THEN
    v_detected := 'instagram';
  ELSIF v_host IN ('facebook.com', 'www.facebook.com', 'm.facebook.com', 'fb.com', 'www.fb.com', 'fb.watch') THEN
    v_detected := 'facebook';
  ELSE
    RETURN jsonb_build_object(
      'valid', false,
      'error', 'Unsupported domain. Only YouTube, Instagram, and Facebook URLs are allowed.'
    );
  END IF;

  IF v_plat IS NOT NULL AND v_plat <> v_detected THEN
    RETURN jsonb_build_object(
      'valid', false,
      'error', 'URL host does not match the selected platform (' || v_plat || ').'
    );
  END IF;

  RETURN jsonb_build_object(
    'valid', true,
    'has_link', true,
    'platform', v_detected,
    'clean_url', 'https://' || v_without_scheme
  );
END;
$$;

REVOKE ALL ON FUNCTION public._validate_broadcast_link(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._validate_broadcast_link(text, text) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Admin Broadcasts, Private Per-User Threads & Private Conversation Messages
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.admin_broadcasts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  message_type text NOT NULL CHECK (message_type IN ('normal', 'special')),
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 160),
  content text NOT NULL CHECK (length(trim(content)) BETWEEN 1 AND 4000),
  link_platform text CHECK (link_platform IS NULL OR link_platform IN ('youtube', 'instagram', 'facebook')),
  link_url text,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'scheduled', 'sending', 'sent', 'cancelled')),
  scheduled_for timestamptz,
  sent_at timestamptz,
  total_recipients integer NOT NULL DEFAULT 0 CHECK (total_recipients >= 0),
  delivered_count integer NOT NULL DEFAULT 0 CHECK (delivered_count >= 0),
  read_count integer NOT NULL DEFAULT 0 CHECK (read_count >= 0),
  reply_count integer NOT NULL DEFAULT 0 CHECK (reply_count >= 0),
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_admin_broadcasts_link_consistency CHECK (
    (link_url IS NULL AND link_platform IS NULL)
    OR (
      message_type = 'special'
      AND link_url IS NOT NULL
      AND link_platform IN ('youtube', 'instagram', 'facebook')
    )
  ),
  CONSTRAINT chk_admin_broadcasts_schedule_consistency CHECK (
    status <> 'scheduled' OR scheduled_for IS NOT NULL
  )
);

CREATE INDEX IF NOT EXISTS idx_admin_broadcasts_status_created
  ON public.admin_broadcasts (status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_admin_broadcasts_scheduled_due
  ON public.admin_broadcasts (scheduled_for ASC)
  WHERE status = 'scheduled';

CREATE OR REPLACE FUNCTION public.enforce_admin_broadcast_policy()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_link jsonb;
BEGIN
  IF NEW.link_url IS NOT NULL OR NEW.link_platform IS NOT NULL THEN
    IF NEW.message_type <> 'special' THEN
      RAISE EXCEPTION 'External links are only supported on Special Messages.' USING ERRCODE = '22023';
    END IF;
    v_link := public._validate_broadcast_link(NEW.link_url, NEW.link_platform);
    IF NOT COALESCE((v_link->>'valid')::boolean, false) THEN
      RAISE EXCEPTION '%', COALESCE(v_link->>'error', 'Invalid broadcast link.') USING ERRCODE = '22023';
    END IF;
    NEW.link_url := v_link->>'clean_url';
    NEW.link_platform := v_link->>'platform';
  END IF;

  NEW.title := trim(NEW.title);
  NEW.content := trim(NEW.content);
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_admin_broadcast_policy() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_enforce_admin_broadcast_policy ON public.admin_broadcasts;
CREATE TRIGGER trg_enforce_admin_broadcast_policy
  BEFORE INSERT OR UPDATE ON public.admin_broadcasts
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_admin_broadcast_policy();

ALTER TABLE public.admin_broadcasts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_broadcasts FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "admin_broadcasts_admin_only" ON public.admin_broadcasts;
CREATE POLICY "admin_broadcasts_admin_only"
  ON public.admin_broadcasts
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

CREATE TABLE IF NOT EXISTS public.broadcast_threads (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  broadcast_id uuid NOT NULL REFERENCES public.admin_broadcasts(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'closed')),
  user_unread_count integer NOT NULL DEFAULT 0 CHECK (user_unread_count >= 0),
  admin_unread_count integer NOT NULL DEFAULT 0 CHECK (admin_unread_count >= 0),
  last_message_at timestamptz NOT NULL DEFAULT now(),
  last_message_preview text,
  last_sender_role text CHECK (last_sender_role IN ('admin', 'user')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_broadcast_threads_broadcast_user UNIQUE (broadcast_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_broadcast_threads_user_last
  ON public.broadcast_threads (user_id, last_message_at DESC);

CREATE INDEX IF NOT EXISTS idx_broadcast_threads_broadcast_admin_unread
  ON public.broadcast_threads (broadcast_id, admin_unread_count DESC, last_message_at DESC);

ALTER TABLE public.broadcast_threads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.broadcast_threads FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "broadcast_threads_select_own_or_admin" ON public.broadcast_threads;
DROP POLICY IF EXISTS "broadcast_threads_admin_write" ON public.broadcast_threads;

CREATE POLICY "broadcast_threads_select_own_or_admin"
  ON public.broadcast_threads
  FOR SELECT
  TO authenticated
  USING ((SELECT auth.uid()) = user_id OR (SELECT public.is_admin()));

CREATE POLICY "broadcast_threads_admin_write"
  ON public.broadcast_threads
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

CREATE TABLE IF NOT EXISTS public.broadcast_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  thread_id uuid NOT NULL REFERENCES public.broadcast_threads(id) ON DELETE CASCADE,
  broadcast_id uuid NOT NULL REFERENCES public.admin_broadcasts(id) ON DELETE CASCADE,
  recipient_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  sender_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  sender_role text NOT NULL CHECK (sender_role IN ('admin', 'user')),
  body text NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 2000),
  is_read_by_user boolean NOT NULL DEFAULT false,
  read_by_user_at timestamptz,
  is_read_by_admin boolean NOT NULL DEFAULT false,
  read_by_admin_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_broadcast_messages_thread_created
  ON public.broadcast_messages (thread_id, created_at ASC);

CREATE INDEX IF NOT EXISTS idx_broadcast_messages_recipient_unread
  ON public.broadcast_messages (recipient_user_id, is_read_by_user)
  WHERE is_read_by_user = false;

CREATE INDEX IF NOT EXISTS idx_broadcast_messages_broadcast_created
  ON public.broadcast_messages (broadcast_id, created_at DESC);

ALTER TABLE public.broadcast_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.broadcast_messages FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "broadcast_messages_select_own_or_admin" ON public.broadcast_messages;
DROP POLICY IF EXISTS "broadcast_messages_admin_write" ON public.broadcast_messages;

CREATE POLICY "broadcast_messages_select_own_or_admin"
  ON public.broadcast_messages
  FOR SELECT
  TO authenticated
  USING ((SELECT auth.uid()) = recipient_user_id OR (SELECT public.is_admin()));

CREATE POLICY "broadcast_messages_admin_write"
  ON public.broadcast_messages
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

-- ----------------------------------------------------------------------------
-- 3. Extend & Harden `public.user_notifications`
-- ----------------------------------------------------------------------------
ALTER TABLE public.user_notifications
  ADD COLUMN IF NOT EXISTS category text NOT NULL DEFAULT 'system',
  ADD COLUMN IF NOT EXISTS broadcast_id uuid REFERENCES public.admin_broadcasts(id) ON DELETE CASCADE,
  ADD COLUMN IF NOT EXISTS thread_id uuid REFERENCES public.broadcast_threads(id) ON DELETE CASCADE,
  ADD COLUMN IF NOT EXISTS link_url text,
  ADD COLUMN IF NOT EXISTS link_platform text,
  ADD COLUMN IF NOT EXISTS reference_id text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;

DO $$ BEGIN
  ALTER TABLE public.user_notifications
    ADD CONSTRAINT chk_user_notifications_link_platform
    CHECK (link_platform IS NULL OR link_platform IN ('youtube', 'instagram', 'facebook'));
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  ALTER TABLE public.user_notifications
    ADD CONSTRAINT chk_user_notifications_category
    CHECK (category IN ('normal_broadcast', 'special_broadcast', 'lottery', 'deposit', 'withdrawal', 'reward', 'security', 'system'));
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_user_notifications_user_idempotency
  ON public.user_notifications (user_id, idempotency_key)
  WHERE user_id IS NOT NULL AND idempotency_key IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_user_notifications_broadcast_read
  ON public.user_notifications (broadcast_id, is_read)
  WHERE broadcast_id IS NOT NULL;

-- Prevent authenticated non-admin users from altering immutable notification payload columns
CREATE OR REPLACE FUNCTION public.protect_user_notification_immutable_cols()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
  IF NOT (
    current_setting('role', true) = 'service_role'
    OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
    OR public.is_admin()
  ) THEN
    IF NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.wallet_address IS DISTINCT FROM OLD.wallet_address
       OR NEW.title IS DISTINCT FROM OLD.title
       OR NEW.message IS DISTINCT FROM OLD.message
       OR NEW.type IS DISTINCT FROM OLD.type
       OR NEW.category IS DISTINCT FROM OLD.category
       OR NEW.action_url IS DISTINCT FROM OLD.action_url
       OR NEW.broadcast_id IS DISTINCT FROM OLD.broadcast_id
       OR NEW.thread_id IS DISTINCT FROM OLD.thread_id
       OR NEW.link_url IS DISTINCT FROM OLD.link_url
       OR NEW.link_platform IS DISTINCT FROM OLD.link_platform
       OR NEW.reference_id IS DISTINCT FROM OLD.reference_id
       OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key THEN
      RAISE EXCEPTION 'Notification content and links are immutable.' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.protect_user_notification_immutable_cols() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_protect_user_notification_immutable_cols ON public.user_notifications;
CREATE TRIGGER trg_protect_user_notification_immutable_cols
  BEFORE UPDATE ON public.user_notifications
  FOR EACH ROW
  EXECUTE FUNCTION public.protect_user_notification_immutable_cols();

-- Keep legacy notification `category` synchronized automatically when category wasn't explicitly set
UPDATE public.user_notifications
SET category = CASE
  WHEN type = 'lottery' THEN 'lottery'
  WHEN type IN ('reward', 'bonus') THEN 'reward'
  WHEN type = 'security' THEN 'security'
  ELSE COALESCE(NULLIF(category, ''), 'system')
END
WHERE category = 'system' AND type <> 'system';

-- Internal idempotent notification creator (strictly not callable by end users)
CREATE OR REPLACE FUNCTION public._emit_user_notification(
  p_user_id uuid,
  p_title text,
  p_message text,
  p_type text DEFAULT 'system',
  p_category text DEFAULT 'system',
  p_action_url text DEFAULT NULL,
  p_reference_id text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL,
  p_broadcast_id uuid DEFAULT NULL,
  p_thread_id uuid DEFAULT NULL,
  p_link_url text DEFAULT NULL,
  p_link_platform text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_wallet text;
  v_notif_id uuid;
  v_clean_link jsonb;
  v_safe_url text := NULL;
  v_safe_plat text := NULL;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN NULL;
  END IF;

  IF p_link_url IS NOT NULL OR p_link_platform IS NOT NULL THEN
    v_clean_link := public._validate_broadcast_link(p_link_url, p_link_platform);
    IF NOT COALESCE((v_clean_link->>'valid')::boolean, false) THEN
      RAISE EXCEPTION '%', COALESCE(v_clean_link->>'error', 'Invalid link on notification.') USING ERRCODE = '22023';
    END IF;
    v_safe_url := v_clean_link->>'clean_url';
    v_safe_plat := v_clean_link->>'platform';
  END IF;

  SELECT COALESCE(lw.address, p.trc20_address)
  INTO v_wallet
  FROM public.profiles p
  LEFT JOIN public.lottery_wallets lw ON lw.user_id = p.id
  WHERE p.id = p_user_id
  ORDER BY lw.updated_at DESC NULLS LAST
  LIMIT 1;

  IF p_idempotency_key IS NOT NULL THEN
    INSERT INTO public.user_notifications (
      user_id, wallet_address, title, message, type, category, action_url,
      reference_id, idempotency_key, broadcast_id, thread_id, link_url, link_platform,
      is_read, is_cleared, created_at
    ) VALUES (
      p_user_id, v_wallet, left(trim(p_title), 200), left(trim(p_message), 4000),
      COALESCE(NULLIF(trim(p_type), ''), 'system'),
      COALESCE(NULLIF(trim(p_category), ''), 'system'),
      p_action_url, p_reference_id, p_idempotency_key, p_broadcast_id, p_thread_id,
      v_safe_url, v_safe_plat, false, false, now()
    )
    ON CONFLICT (user_id, idempotency_key) WHERE user_id IS NOT NULL AND idempotency_key IS NOT NULL DO NOTHING
    RETURNING id INTO v_notif_id;
  ELSE
    INSERT INTO public.user_notifications (
      user_id, wallet_address, title, message, type, category, action_url,
      reference_id, broadcast_id, thread_id, link_url, link_platform,
      is_read, is_cleared, created_at
    ) VALUES (
      p_user_id, v_wallet, left(trim(p_title), 200), left(trim(p_message), 4000),
      COALESCE(NULLIF(trim(p_type), ''), 'system'),
      COALESCE(NULLIF(trim(p_category), ''), 'system'),
      p_action_url, p_reference_id, p_broadcast_id, p_thread_id,
      v_safe_url, v_safe_plat, false, false, now()
    )
    RETURNING id INTO v_notif_id;
  END IF;

  RETURN v_notif_id;
END;
$$;

REVOKE ALL ON FUNCTION public._emit_user_notification(uuid, text, text, text, text, text, text, text, uuid, uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._emit_user_notification(uuid, text, text, text, text, text, text, text, uuid, uuid, text, text) TO service_role;

-- ----------------------------------------------------------------------------
-- 4. Harden Legacy User Notification RPCs (Strict `auth.uid()` Enforcement)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_user_notifications(
  p_user_address text DEFAULT NULL,
  p_user_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_res jsonb;
  v_unread_count integer := 0;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', true, 'notifications', '[]'::jsonb, 'unread_count', 0);
  END IF;

  SELECT COUNT(*)::integer INTO v_unread_count
  FROM public.user_notifications n
  WHERE n.user_id = v_uid
    AND n.is_cleared = false
    AND n.is_read = false;

  SELECT jsonb_agg(
    jsonb_build_object(
      'id', sub.id,
      'title', sub.title,
      'message', sub.message,
      'type', sub.type,
      'category', sub.category,
      'action_url', sub.action_url,
      'broadcast_id', sub.broadcast_id,
      'thread_id', sub.thread_id,
      'link_url', sub.link_url,
      'link_platform', sub.link_platform,
      'reference_id', sub.reference_id,
      'thread_unread_count', sub.thread_unread_count,
      'thread_status', sub.thread_status,
      'is_read', sub.is_read,
      'read_at', sub.read_at,
      'created_at', sub.created_at
    ) ORDER BY GREATEST(sub.created_at, COALESCE(sub.last_message_at, sub.created_at)) DESC
  ) INTO v_res
  FROM (
    SELECT
      n.id, n.title, n.message, n.type, n.category, n.action_url,
      n.broadcast_id, n.thread_id, n.link_url, n.link_platform, n.reference_id,
      COALESCE(bt.user_unread_count, 0) AS thread_unread_count,
      bt.status AS thread_status,
      bt.last_message_at,
      n.is_read, n.read_at, n.created_at
    FROM public.user_notifications n
    LEFT JOIN public.broadcast_threads bt ON bt.id = n.thread_id AND bt.user_id = v_uid
    WHERE n.user_id = v_uid
      AND n.is_cleared = false
    ORDER BY GREATEST(n.created_at, COALESCE(bt.last_message_at, n.created_at)) DESC
    LIMIT 100
  ) sub;

  RETURN jsonb_build_object(
    'success', true,
    'notifications', COALESCE(v_res, '[]'::jsonb),
    'unread_count', v_unread_count
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_user_notifications(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_user_notifications(text, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.mark_notification_read(
  p_notification_id uuid,
  p_user_address text DEFAULT NULL,
  p_user_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_updated integer := 0;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required.');
  END IF;

  UPDATE public.user_notifications
  SET is_read = true, read_at = COALESCE(read_at, now())
  WHERE id = p_notification_id
    AND user_id = v_uid
    AND is_read = false;

  GET DIAGNOSTICS v_updated = ROW_COUNT;
  RETURN jsonb_build_object('success', true, 'updated_count', v_updated);
END;
$$;

REVOKE ALL ON FUNCTION public.mark_notification_read(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_notification_read(uuid, text, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.mark_all_notifications_read(
  p_user_address text DEFAULT NULL,
  p_user_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_updated integer := 0;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required.');
  END IF;

  UPDATE public.user_notifications
  SET is_read = true, read_at = COALESCE(read_at, now())
  WHERE user_id = v_uid
    AND is_read = false
    AND is_cleared = false;

  GET DIAGNOSTICS v_updated = ROW_COUNT;
  RETURN jsonb_build_object('success', true, 'updated_count', v_updated);
END;
$$;

REVOKE ALL ON FUNCTION public.mark_all_notifications_read(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_all_notifications_read(text, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.clear_user_notifications(
  p_user_address text DEFAULT NULL,
  p_user_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_cleared integer := 0;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required.');
  END IF;

  UPDATE public.user_notifications
  SET is_cleared = true, cleared_at = now()
  WHERE user_id = v_uid
    AND is_cleared = false;

  GET DIAGNOSTICS v_cleared = ROW_COUNT;
  RETURN jsonb_build_object('success', true, 'cleared_count', v_cleared);
END;
$$;

REVOKE ALL ON FUNCTION public.clear_user_notifications(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.clear_user_notifications(text, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_user_notification(
  p_user_address text,
  p_user_id uuid DEFAULT NULL,
  p_title text DEFAULT 'Notification',
  p_message text DEFAULT '',
  p_type text DEFAULT 'info',
  p_action_url text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_notif_id uuid;
BEGIN
  IF NOT (
    current_setting('role', true) = 'service_role'
    OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
    OR public.is_admin()
  ) THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  v_notif_id := public._emit_user_notification(
    p_user_id,
    p_title,
    p_message,
    COALESCE(NULLIF(trim(p_type), ''), 'system'),
    CASE WHEN p_type = 'lottery' THEN 'lottery' WHEN p_type IN ('reward', 'bonus') THEN 'reward' WHEN p_type = 'security' THEN 'security' ELSE 'system' END,
    p_action_url,
    NULL,
    NULL
  );

  RETURN jsonb_build_object('success', true, 'id', v_notif_id);
END;
$$;

REVOKE ALL ON FUNCTION public.create_user_notification(text, uuid, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_user_notification(text, uuid, text, text, text, text) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Batched Server-Side Broadcast Delivery Engine
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._deliver_admin_broadcast(
  p_broadcast_id uuid,
  p_batch_size integer DEFAULT 500
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_bcast record;
  v_link jsonb;
  v_batch integer := LEAST(GREATEST(COALESCE(p_batch_size, 500), 10), 2000);
  v_last_uid uuid := '00000000-0000-0000-0000-000000000000'::uuid;
  v_batch_ids uuid[];
  v_uid uuid;
  v_thread_id uuid;
  v_msg_id uuid;
  v_notif_id uuid;
  v_total_eligible integer := 0;
  v_newly_delivered integer := 0;
  v_already_delivered integer := 0;
  v_now timestamptz := now();
BEGIN
  IF NOT (
    current_setting('role', true) = 'service_role'
    OR (current_setting('request.jwt.claims', true) IS NULL AND session_user IN ('postgres', 'supabase_admin'))
    OR public.is_admin()
  ) THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bcast
  FROM public.admin_broadcasts
  WHERE id = p_broadcast_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Broadcast message not found.');
  END IF;

  IF v_bcast.status = 'cancelled' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Cancelled broadcasts cannot be delivered.');
  END IF;

  IF v_bcast.status IN ('sent', 'sending') THEN
    RETURN jsonb_build_object(
      'success', true,
      'already_sent', true,
      'broadcast_id', v_bcast.id,
      'status', v_bcast.status
    );
  END IF;

  IF v_bcast.link_url IS NOT NULL OR v_bcast.link_platform IS NOT NULL THEN
    v_link := public._validate_broadcast_link(v_bcast.link_url, v_bcast.link_platform);
    IF NOT COALESCE((v_link->>'valid')::boolean, false) THEN
      RETURN jsonb_build_object('success', false, 'error', COALESCE(v_link->>'error', 'Invalid link on broadcast.'));
    END IF;
  END IF;

  UPDATE public.admin_broadcasts
  SET status = 'sending',
      updated_at = v_now
  WHERE id = v_bcast.id;

  -- Keyset-batched recipient fanout across eligible registered users
  LOOP
    SELECT array_agg(u.id ORDER BY u.id)
    INTO v_batch_ids
    FROM (
      SELECT p.id
      FROM public.profiles p
      WHERE p.id > v_last_uid
        AND lower(COALESCE(p.status, 'active')) <> 'deleted'
      ORDER BY p.id ASC
      LIMIT v_batch
    ) u;

    EXIT WHEN v_batch_ids IS NULL OR COALESCE(array_length(v_batch_ids, 1), 0) = 0;

    FOREACH v_uid IN ARRAY v_batch_ids LOOP
      v_last_uid := v_uid;
      v_total_eligible := v_total_eligible + 1;
      v_thread_id := NULL;

      IF v_bcast.message_type = 'special' THEN
        INSERT INTO public.broadcast_threads (
          broadcast_id, user_id, status, user_unread_count, admin_unread_count,
          last_message_at, last_message_preview, last_sender_role, created_at, updated_at
        ) VALUES (
          v_bcast.id, v_uid, 'open', 1, 0,
          v_now, left(v_bcast.content, 140), 'admin', v_now, v_now
        )
        ON CONFLICT (broadcast_id, user_id) DO NOTHING
        RETURNING id INTO v_thread_id;

        IF v_thread_id IS NOT NULL THEN
          INSERT INTO public.broadcast_messages (
            thread_id, broadcast_id, recipient_user_id, sender_id, sender_role,
            body, is_read_by_user, is_read_by_admin, read_by_admin_at, created_at
          ) VALUES (
            v_thread_id, v_bcast.id, v_uid, v_bcast.created_by, 'admin',
            v_bcast.content, false, true, v_now, v_now
          )
          RETURNING id INTO v_msg_id;
        ELSE
          SELECT id INTO v_thread_id
          FROM public.broadcast_threads
          WHERE broadcast_id = v_bcast.id AND user_id = v_uid;
        END IF;
      END IF;

      v_notif_id := public._emit_user_notification(
        v_uid,
        v_bcast.title,
        v_bcast.content,
        'system',
        CASE WHEN v_bcast.message_type = 'special' THEN 'special_broadcast' ELSE 'normal_broadcast' END,
        CASE
          WHEN v_bcast.message_type = 'special' AND v_thread_id IS NOT NULL
            THEN 'notifications:thread:' || v_thread_id::text
          ELSE 'notifications:broadcast:' || v_bcast.id::text
        END,
        v_bcast.id::text,
        'bcast:' || v_bcast.id::text || ':' || v_uid::text,
        v_bcast.id,
        v_thread_id,
        v_bcast.link_url,
        v_bcast.link_platform
      );

      IF v_notif_id IS NOT NULL THEN
        v_newly_delivered := v_newly_delivered + 1;
      ELSE
        v_already_delivered := v_already_delivered + 1;
      END IF;
    END LOOP;
  END LOOP;

  UPDATE public.admin_broadcasts
  SET status = 'sent',
      sent_at = COALESCE(sent_at, v_now),
      total_recipients = v_total_eligible,
      delivered_count = (
        SELECT count(*)::integer FROM public.user_notifications n
        WHERE n.broadcast_id = v_bcast.id
      ),
      updated_at = v_now
  WHERE id = v_bcast.id;

  INSERT INTO public.admin_audit_logs (
    admin_id, action_type, target_type, target_id, changes
  ) VALUES (
    auth.uid(), 'SEND_ADMIN_BROADCAST', 'admin_broadcasts', v_bcast.id::text,
    jsonb_build_object(
      'message_type', v_bcast.message_type,
      'title', v_bcast.title,
      'total_eligible', v_total_eligible,
      'newly_delivered', v_newly_delivered,
      'already_delivered', v_already_delivered,
      'has_link', (v_bcast.link_url IS NOT NULL),
      'link_platform', v_bcast.link_platform
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'broadcast_id', v_bcast.id,
    'status', 'sent',
    'total_recipients', v_total_eligible,
    'newly_delivered', v_newly_delivered,
    'already_delivered', v_already_delivered
  );
END;
$$;

REVOKE ALL ON FUNCTION public._deliver_admin_broadcast(uuid, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._deliver_admin_broadcast(uuid, integer) TO service_role;

-- ----------------------------------------------------------------------------
-- 6. Admin Broadcast Center Management RPCs (Strict Admin Enforcement)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_save_broadcast(p_payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_admin_uid uuid := auth.uid();
  v_id uuid;
  v_type text;
  v_title text;
  v_content text;
  v_link_url text;
  v_link_platform text;
  v_link_check jsonb;
  v_mode text;
  v_sched timestamptz;
  v_next_status text;
  v_existing record;
  v_send_res jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid broadcast payload.');
  END IF;

  v_type := lower(trim(COALESCE(p_payload->>'message_type', 'normal')));
  IF v_type NOT IN ('normal', 'special') THEN
    RETURN jsonb_build_object('success', false, 'error', 'message_type must be normal or special.');
  END IF;

  v_title := trim(COALESCE(p_payload->>'title', ''));
  IF length(v_title) < 1 OR length(v_title) > 160 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Title must be between 1 and 160 characters.');
  END IF;

  v_content := trim(COALESCE(p_payload->>'content', ''));
  IF length(v_content) < 1 OR length(v_content) > 4000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Message content must be between 1 and 4000 characters.');
  END IF;

  v_link_url := NULLIF(trim(COALESCE(p_payload->>'link_url', '')), '');
  v_link_platform := NULLIF(lower(trim(COALESCE(p_payload->>'link_platform', ''))), '');

  IF (v_link_url IS NOT NULL OR v_link_platform IS NOT NULL) THEN
    IF v_type <> 'special' THEN
      RETURN jsonb_build_object('success', false, 'error', 'External links are supported only for Special Messages.');
    END IF;
    v_link_check := public._validate_broadcast_link(v_link_url, v_link_platform);
    IF NOT COALESCE((v_link_check->>'valid')::boolean, false) THEN
      RETURN jsonb_build_object('success', false, 'error', COALESCE(v_link_check->>'error', 'Invalid link.'));
    END IF;
    v_link_url := v_link_check->>'clean_url';
    v_link_platform := v_link_check->>'platform';
  END IF;

  v_mode := lower(trim(COALESCE(p_payload->>'action', 'draft')));
  IF v_mode NOT IN ('draft', 'schedule', 'send_now') THEN
    RETURN jsonb_build_object('success', false, 'error', 'Unsupported action. Use draft, schedule, or send_now.');
  END IF;

  IF v_mode = 'schedule' THEN
    IF NULLIF(trim(COALESCE(p_payload->>'scheduled_for', '')), '') IS NULL THEN
      RETURN jsonb_build_object('success', false, 'error', 'scheduled_for timestamp is required to schedule a broadcast.');
    END IF;
    v_sched := (p_payload->>'scheduled_for')::timestamptz;
    IF v_sched <= now() + interval '30 seconds' THEN
      RETURN jsonb_build_object('success', false, 'error', 'Scheduled delivery time must be at least 30 seconds in the future.');
    END IF;
    v_next_status := 'scheduled';
  ELSIF v_mode = 'send_now' THEN
    v_sched := NULL;
    v_next_status := 'draft';
  ELSE
    v_sched := NULL;
    v_next_status := 'draft';
  END IF;

  IF NULLIF(trim(COALESCE(p_payload->>'id', '')), '') IS NOT NULL THEN
    v_id := (p_payload->>'id')::uuid;
    SELECT * INTO v_existing FROM public.admin_broadcasts WHERE id = v_id FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'error', 'Broadcast not found.');
    END IF;
    IF v_existing.status IN ('sent', 'sending') THEN
      RETURN jsonb_build_object('success', false, 'error', 'Sent broadcasts cannot be edited after delivery.');
    END IF;

    UPDATE public.admin_broadcasts
    SET message_type = v_type,
        title = v_title,
        content = v_content,
        link_url = v_link_url,
        link_platform = v_link_platform,
        status = v_next_status,
        scheduled_for = v_sched,
        updated_by = v_admin_uid,
        updated_at = now()
    WHERE id = v_id;
  ELSE
    INSERT INTO public.admin_broadcasts (
      message_type, title, content, link_platform, link_url,
      status, scheduled_for, created_by, updated_by
    ) VALUES (
      v_type, v_title, v_content, v_link_platform, v_link_url,
      v_next_status, v_sched, v_admin_uid, v_admin_uid
    )
    RETURNING id INTO v_id;
  END IF;

  IF v_mode = 'send_now' THEN
    v_send_res := public._deliver_admin_broadcast(v_id, 500);
    RETURN v_send_res;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'broadcast_id', v_id,
    'status', v_next_status,
    'scheduled_for', v_sched
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_save_broadcast(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_save_broadcast(jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_send_broadcast(p_broadcast_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;
  RETURN public._deliver_admin_broadcast(p_broadcast_id, 500);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_send_broadcast(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_send_broadcast(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_get_broadcasts()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_rows jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  SELECT jsonb_agg(
    jsonb_build_object(
      'id', b.id,
      'message_type', b.message_type,
      'title', b.title,
      'content', b.content,
      'link_platform', b.link_platform,
      'link_url', b.link_url,
      'status', b.status,
      'scheduled_for', b.scheduled_for,
      'sent_at', b.sent_at,
      'total_recipients', b.total_recipients,
      'delivered_count', (
        SELECT count(*)::integer FROM public.user_notifications n WHERE n.broadcast_id = b.id
      ),
      'read_count', (
        SELECT count(*)::integer FROM public.user_notifications n WHERE n.broadcast_id = b.id AND n.is_read = true
      ),
      'reply_count', (
        SELECT count(*)::integer FROM public.broadcast_messages m WHERE m.broadcast_id = b.id AND m.sender_role = 'user'
      ),
      'unread_reply_count', (
        SELECT COALESCE(sum(t.admin_unread_count), 0)::integer FROM public.broadcast_threads t WHERE t.broadcast_id = b.id
      ),
      'thread_count', (
        SELECT count(*)::integer FROM public.broadcast_threads t WHERE t.broadcast_id = b.id
      ),
      'created_at', b.created_at,
      'updated_at', b.updated_at
    ) ORDER BY b.created_at DESC
  ) INTO v_rows
  FROM public.admin_broadcasts b;

  RETURN jsonb_build_object('success', true, 'broadcasts', COALESCE(v_rows, '[]'::jsonb));
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_broadcasts() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_broadcasts() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_get_broadcast_threads(p_broadcast_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_rows jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  SELECT jsonb_agg(
    jsonb_build_object(
      'id', t.id,
      'broadcast_id', t.broadcast_id,
      'user_id', t.user_id,
      'username', COALESCE(NULLIF(p.username, ''), 'player_' || left(t.user_id::text, 6)),
      'email', p.email,
      'status', t.status,
      'user_unread_count', t.user_unread_count,
      'admin_unread_count', t.admin_unread_count,
      'last_message_at', t.last_message_at,
      'last_message_preview', t.last_message_preview,
      'last_sender_role', t.last_sender_role,
      'user_reply_count', (
        SELECT count(*)::integer FROM public.broadcast_messages m
        WHERE m.thread_id = t.id AND m.sender_role = 'user'
      ),
      'has_read_broadcast', COALESCE((
        SELECT n.is_read FROM public.user_notifications n
        WHERE n.thread_id = t.id ORDER BY n.created_at DESC LIMIT 1
      ), false),
      'created_at', t.created_at
    ) ORDER BY (t.admin_unread_count > 0) DESC, t.last_message_at DESC
  ) INTO v_rows
  FROM public.broadcast_threads t
  LEFT JOIN public.profiles p ON p.id = t.user_id
  WHERE t.broadcast_id = p_broadcast_id;

  RETURN jsonb_build_object('success', true, 'threads', COALESCE(v_rows, '[]'::jsonb));
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_broadcast_threads(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_broadcast_threads(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_get_thread_messages(p_thread_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_thread record;
  v_bcast record;
  v_profile record;
  v_msgs jsonb;
  v_now timestamptz := now();
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_thread FROM public.broadcast_threads WHERE id = p_thread_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Conversation thread not found.');
  END IF;

  SELECT id, title, message_type, link_platform, link_url, sent_at
  INTO v_bcast
  FROM public.admin_broadcasts WHERE id = v_thread.broadcast_id;

  SELECT id, username, email
  INTO v_profile
  FROM public.profiles WHERE id = v_thread.user_id;

  -- Mark user replies as read by admin
  UPDATE public.broadcast_messages
  SET is_read_by_admin = true, read_by_admin_at = v_now
  WHERE thread_id = p_thread_id
    AND sender_role = 'user'
    AND is_read_by_admin = false;

  UPDATE public.broadcast_threads
  SET admin_unread_count = 0, updated_at = v_now
  WHERE id = p_thread_id;

  SELECT jsonb_agg(
    jsonb_build_object(
      'id', m.id,
      'thread_id', m.thread_id,
      'sender_role', m.sender_role,
      'body', m.body,
      'is_read_by_user', m.is_read_by_user,
      'is_read_by_admin', m.is_read_by_admin,
      'created_at', m.created_at
    ) ORDER BY m.created_at ASC
  ) INTO v_msgs
  FROM public.broadcast_messages m
  WHERE m.thread_id = p_thread_id;

  RETURN jsonb_build_object(
    'success', true,
    'thread', jsonb_build_object(
      'id', v_thread.id,
      'broadcast_id', v_thread.broadcast_id,
      'user_id', v_thread.user_id,
      'username', COALESCE(NULLIF(v_profile.username, ''), 'player_' || left(v_thread.user_id::text, 6)),
      'email', v_profile.email,
      'status', v_thread.status
    ),
    'broadcast', to_jsonb(v_bcast),
    'messages', COALESCE(v_msgs, '[]'::jsonb)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_thread_messages(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_thread_messages(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_reply_broadcast_thread(
  p_thread_id uuid,
  p_body text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_admin_uid uuid := auth.uid();
  v_body text := trim(COALESCE(p_body, ''));
  v_thread record;
  v_bcast record;
  v_msg_id uuid;
  v_now timestamptz := now();
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  IF length(v_body) < 1 OR length(v_body) > 2000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Reply must be between 1 and 2000 characters.');
  END IF;

  SELECT * INTO v_thread FROM public.broadcast_threads WHERE id = p_thread_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Conversation thread not found.');
  END IF;

  SELECT * INTO v_bcast FROM public.admin_broadcasts WHERE id = v_thread.broadcast_id;
  IF v_bcast.message_type <> 'special' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Replies are allowed only for Special Messages.');
  END IF;

  INSERT INTO public.broadcast_messages (
    thread_id, broadcast_id, recipient_user_id, sender_id, sender_role,
    body, is_read_by_user, is_read_by_admin, read_by_admin_at, created_at
  ) VALUES (
    v_thread.id, v_thread.broadcast_id, v_thread.user_id, v_admin_uid, 'admin',
    v_body, false, true, v_now, v_now
  )
  RETURNING id INTO v_msg_id;

  UPDATE public.broadcast_threads
  SET user_unread_count = user_unread_count + 1,
      admin_unread_count = 0,
      last_message_at = v_now,
      last_message_preview = left(v_body, 140),
      last_sender_role = 'admin',
      updated_at = v_now
  WHERE id = v_thread.id;

  -- Re-open/mark user's Special Message notification unread & refresh timestamp so user sees unread reply
  UPDATE public.user_notifications
  SET is_read = false,
      read_at = NULL,
      is_cleared = false,
      cleared_at = NULL
  WHERE thread_id = v_thread.id
    AND user_id = v_thread.user_id;

  IF NOT FOUND THEN
    PERFORM public._emit_user_notification(
      v_thread.user_id,
      'Admin Reply: ' || v_bcast.title,
      left(v_body, 220),
      'system',
      'special_broadcast',
      'notifications:thread:' || v_thread.id::text,
      v_bcast.id::text,
      'thread_reply:' || v_msg_id::text,
      v_bcast.id,
      v_thread.id,
      v_bcast.link_url,
      v_bcast.link_platform
    );
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'message_id', v_msg_id,
    'thread_id', v_thread.id,
    'created_at', v_now
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_reply_broadcast_thread(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reply_broadcast_thread(uuid, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_delete_broadcast(p_broadcast_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_bcast record;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bcast FROM public.admin_broadcasts WHERE id = p_broadcast_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Broadcast not found.');
  END IF;

  DELETE FROM public.admin_broadcasts WHERE id = p_broadcast_id;

  INSERT INTO public.admin_audit_logs (
    admin_id, action_type, target_type, target_id, changes
  ) VALUES (
    auth.uid(), 'DELETE_ADMIN_BROADCAST', 'admin_broadcasts', p_broadcast_id::text,
    jsonb_build_object('title', v_bcast.title, 'status', v_bcast.status)
  );

  RETURN jsonb_build_object('success', true);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_delete_broadcast(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_broadcast(uuid) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 7. User Conversation Access & Reply RPCs (Strict Isolation by `auth.uid()`)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_broadcast_thread_detail(p_thread_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_thread record;
  v_bcast record;
  v_msgs jsonb;
  v_now timestamptz := now();
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required.');
  END IF;

  SELECT * INTO v_thread
  FROM public.broadcast_threads
  WHERE id = p_thread_id
  FOR UPDATE;

  IF NOT FOUND OR (v_thread.user_id <> v_uid AND NOT public.is_admin()) THEN
    RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
  END IF;

  SELECT id, title, content, message_type, link_platform, link_url, sent_at
  INTO v_bcast
  FROM public.admin_broadcasts
  WHERE id = v_thread.broadcast_id;

  IF v_thread.user_id = v_uid THEN
    UPDATE public.broadcast_messages
    SET is_read_by_user = true, read_by_user_at = v_now
    WHERE thread_id = v_thread.id
      AND is_read_by_user = false;

    UPDATE public.broadcast_threads
    SET user_unread_count = 0, updated_at = v_now
    WHERE id = v_thread.id;

    UPDATE public.user_notifications
    SET is_read = true, read_at = COALESCE(read_at, v_now)
    WHERE thread_id = v_thread.id
      AND user_id = v_uid
      AND is_read = false;
  END IF;

  SELECT jsonb_agg(
    jsonb_build_object(
      'id', m.id,
      'thread_id', m.thread_id,
      'sender_role', m.sender_role,
      'body', m.body,
      'is_read_by_user', m.is_read_by_user,
      'created_at', m.created_at
    ) ORDER BY m.created_at ASC
  ) INTO v_msgs
  FROM public.broadcast_messages m
  WHERE m.thread_id = v_thread.id;

  RETURN jsonb_build_object(
    'success', true,
    'thread', jsonb_build_object(
      'id', v_thread.id,
      'broadcast_id', v_thread.broadcast_id,
      'status', v_thread.status,
      'created_at', v_thread.created_at
    ),
    'broadcast', to_jsonb(v_bcast),
    'messages', COALESCE(v_msgs, '[]'::jsonb)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_broadcast_thread_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_broadcast_thread_detail(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reply_to_special_broadcast(
  p_thread_id uuid,
  p_body text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_body text := trim(COALESCE(p_body, ''));
  v_thread record;
  v_bcast record;
  v_rate jsonb;
  v_msg_id uuid;
  v_now timestamptz := now();
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Authentication required.');
  END IF;

  IF length(v_body) < 1 OR length(v_body) > 2000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Reply must be between 1 and 2000 characters.');
  END IF;

  SELECT * INTO v_thread
  FROM public.broadcast_threads
  WHERE id = p_thread_id
  FOR UPDATE;

  IF NOT FOUND OR v_thread.user_id <> v_uid THEN
    RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
  END IF;

  IF v_thread.status <> 'open' THEN
    RETURN jsonb_build_object('success', false, 'error', 'This conversation has been closed by administrators.');
  END IF;

  SELECT * INTO v_bcast FROM public.admin_broadcasts WHERE id = v_thread.broadcast_id;
  IF NOT FOUND OR v_bcast.message_type <> 'special' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Replies are only supported on Special Messages.');
  END IF;

  -- Rate limit user replies cleanly (max 10 replies per 60 seconds per user)
  v_rate := public._check_rate_limit('bcast_reply_' || v_uid::text, 10, 60);
  IF NOT COALESCE((v_rate->>'allowed')::boolean, true) THEN
    RETURN jsonb_build_object('success', false, 'error', 'You are sending messages too quickly. Please wait a moment.');
  END IF;

  INSERT INTO public.broadcast_messages (
    thread_id, broadcast_id, recipient_user_id, sender_id, sender_role,
    body, is_read_by_user, read_by_user_at, is_read_by_admin, created_at
  ) VALUES (
    v_thread.id, v_thread.broadcast_id, v_uid, v_uid, 'user',
    v_body, true, v_now, false, v_now
  )
  RETURNING id INTO v_msg_id;

  UPDATE public.broadcast_threads
  SET admin_unread_count = admin_unread_count + 1,
      user_unread_count = 0,
      last_message_at = v_now,
      last_message_preview = left(v_body, 140),
      last_sender_role = 'user',
      updated_at = v_now
  WHERE id = v_thread.id;

  UPDATE public.admin_broadcasts
  SET reply_count = reply_count + 1,
      updated_at = v_now
  WHERE id = v_bcast.id;

  RETURN jsonb_build_object(
    'success', true,
    'message_id', v_msg_id,
    'thread_id', v_thread.id,
    'created_at', v_now
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reply_to_special_broadcast(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reply_to_special_broadcast(uuid, text) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 8. Safe Scheduled Broadcast Dispatcher (Hooks Into Existing 1-min Tick)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_scheduled_broadcasts_tick()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_bcast record;
  v_count integer := 0;
BEGIN
  FOR v_bcast IN
    SELECT id
    FROM public.admin_broadcasts
    WHERE status = 'scheduled'
      AND scheduled_for IS NOT NULL
      AND scheduled_for <= now()
    ORDER BY scheduled_for ASC
    LIMIT 10
    FOR UPDATE SKIP LOCKED
  LOOP
    PERFORM public._deliver_admin_broadcast(v_bcast.id, 500);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.process_scheduled_broadcasts_tick() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_scheduled_broadcasts_tick() TO service_role;

-- Wire `process_scheduled_broadcasts_tick()` into existing `process_lottery_lifecycle_tick()` safely
-- Placed right before RETURN jsonb_build_object so critical lottery draws never fail or roll back on broadcast errors.
DO $$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'process_lottery_lifecycle_tick';

  IF v_def IS NOT NULL AND position('process_scheduled_broadcasts_tick' in v_def) = 0 THEN
    v_def := replace(
      v_def,
      'RETURN jsonb_build_object(',
      E'BEGIN\n    PERFORM public.process_scheduled_broadcasts_tick();\n  EXCEPTION WHEN OTHERS THEN\n    RAISE WARNING ''process_scheduled_broadcasts_tick failed: %'', SQLERRM;\n  END;\n\n  RETURN jsonb_build_object('
    );
    EXECUTE v_def;
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 9. Automatic Workflow Notification Triggers (Idempotent, Genuine States Only)
-- ----------------------------------------------------------------------------

-- 9A. Lottery / Event Lifecycle Notifications
CREATE OR REPLACE FUNCTION public.trg_fn_notify_lottery_event_lifecycle()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_new_status text := lower(COALESCE(NEW.status, ''));
  v_old_status text := CASE WHEN TG_OP = 'UPDATE' THEN lower(COALESCE(OLD.status, '')) ELSE '' END;
  v_is_vip_only boolean := (lower(COALESCE(NEW.event_category, 'normal')) = 'vip');
  v_prize_label text := to_char(COALESCE(NEW.locked_jackpot, NEW.pool_prize, 0), 'FM999999990.00');
  v_price_label text := to_char(COALESCE(NEW.ticket_price, 0), 'FM999999990.00');
BEGIN
  IF COALESCE(NEW.is_deleted, false) OR v_new_status = 'deleted' THEN
    RETURN NEW;
  END IF;

  -- 1. Event Created / Became Live (`active` with `published_at IS NOT NULL`)
  IF v_new_status = 'active'
     AND NEW.published_at IS NOT NULL
     AND NOT COALESCE(NEW.is_paused, false)
     AND (TG_OP = 'INSERT' OR v_old_status = 'scheduled' OR (TG_OP = 'UPDATE' AND OLD.published_at IS NULL)) THEN
    INSERT INTO public.user_notifications (
      user_id, wallet_address, title, message, type, category,
      action_url, reference_id, idempotency_key, is_read, is_cleared, created_at
    )
    SELECT
      p.id,
      COALESCE(
        (SELECT lw.address FROM public.lottery_wallets lw WHERE lw.user_id = p.id ORDER BY lw.updated_at DESC NULLS LAST LIMIT 1),
        p.trc20_address
      ),
      left('New Lottery Draw Open: ' || NEW.title, 200),
      left(NEW.title || ' is now open! Ticket Price: ' || v_price_label || ' USDT · Prize Pool: ' || v_prize_label || ' USDT.', 4000),
      'lottery',
      'lottery',
      'lottery:' || NEW.id,
      NEW.id,
      'evt_avail:' || NEW.id || ':' || p.id::text,
      false,
      false,
      now()
    FROM public.profiles p
    WHERE lower(COALESCE(p.status, 'active')) <> 'deleted'
      AND (
        NOT v_is_vip_only
        OR (
          COALESCE(p.player_type, 'normal') = 'vip'
          AND COALESCE(p.vip_status, 'inactive') = 'active'
          AND (p.vip_expires_at IS NULL OR p.vip_expires_at > now())
        )
      )
    ON CONFLICT (user_id, idempotency_key) WHERE user_id IS NOT NULL AND idempotency_key IS NOT NULL DO NOTHING;
  END IF;

  -- 2. Draw Closed / Result Upcoming (`expired` or `result_pending`, prior to finalization)
  IF TG_OP = 'UPDATE'
     AND v_new_status IN ('expired', 'result_pending')
     AND v_old_status = 'active'
     AND NEW.finalized_at IS NULL THEN
    INSERT INTO public.user_notifications (
      user_id, wallet_address, title, message, type, category,
      action_url, reference_id, idempotency_key, is_read, is_cleared, created_at
    )
    SELECT DISTINCT
      t.user_id,
      COALESCE(
        (SELECT lw.address FROM public.lottery_wallets lw WHERE lw.user_id = t.user_id ORDER BY lw.updated_at DESC NULLS LAST LIMIT 1),
        (SELECT p.trc20_address FROM public.profiles p WHERE p.id = t.user_id)
      ),
      left('Draw Entries Locked: ' || NEW.title, 200),
      left('Ticket sales have closed for ' || NEW.title || '. Official draw results will be published shortly.', 4000),
      'lottery',
      'lottery',
      'results:' || NEW.id,
      NEW.id,
      'evt_upcoming:' || NEW.id || ':' || t.user_id::text,
      false,
      false,
      now()
    FROM public.lottery_tickets t
    WHERE t.event_id = NEW.id
      AND t.user_id IS NOT NULL
    ON CONFLICT (user_id, idempotency_key) WHERE user_id IS NOT NULL AND idempotency_key IS NOT NULL DO NOTHING;
  END IF;

  -- 3. Official Result Published (`completed` AND `finalized_at IS NOT NULL` AND `result_published_at IS NOT NULL`)
  IF v_new_status = 'completed'
     AND NEW.finalized_at IS NOT NULL
     AND NEW.result_published_at IS NOT NULL
     AND (TG_OP = 'INSERT' OR v_old_status <> 'completed' OR OLD.result_published_at IS NULL) THEN
    INSERT INTO public.user_notifications (
      user_id, wallet_address, title, message, type, category,
      action_url, reference_id, idempotency_key, is_read, is_cleared, created_at
    )
    SELECT
      p.id,
      COALESCE(
        (SELECT lw.address FROM public.lottery_wallets lw WHERE lw.user_id = p.id ORDER BY lw.updated_at DESC NULLS LAST LIMIT 1),
        p.trc20_address
      ),
      left('Official Result Published: ' || NEW.title, 200),
      left('Draw results for ' || NEW.title || ' are live (Winning Digits: ' || COALESCE(NULLIF(trim(NEW.winning_digits), ''), 'Published') || '). Open Results to verify.', 4000),
      'lottery',
      'lottery',
      'results:' || NEW.id,
      NEW.id,
      'evt_result:' || NEW.id || ':' || p.id::text,
      false,
      false,
      now()
    FROM public.profiles p
    WHERE lower(COALESCE(p.status, 'active')) <> 'deleted'
      AND (
        NOT v_is_vip_only
        OR (
          COALESCE(p.player_type, 'normal') = 'vip'
          AND COALESCE(p.vip_status, 'inactive') = 'active'
          AND (p.vip_expires_at IS NULL OR p.vip_expires_at > now())
        )
        OR EXISTS (
          SELECT 1 FROM public.lottery_tickets t
          WHERE t.event_id = NEW.id AND t.user_id = p.id
        )
      )
    ON CONFLICT (user_id, idempotency_key) WHERE user_id IS NOT NULL AND idempotency_key IS NOT NULL DO NOTHING;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.trg_fn_notify_lottery_event_lifecycle() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notify_lottery_event_lifecycle ON public.lottery_events;
CREATE TRIGGER trg_notify_lottery_event_lifecycle
  AFTER INSERT OR UPDATE ON public.lottery_events
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_fn_notify_lottery_event_lifecycle();

-- 9B. Deposit Outcome Notifications (Genuine Confirmed/Failed States Only)
CREATE OR REPLACE FUNCTION public.trg_fn_notify_deposit_outcome()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_new_status text := lower(trim(COALESCE(NEW.status, '')));
  v_old_status text := lower(trim(COALESCE(OLD.status, '')));
  v_amt_label text := to_char(COALESCE(NEW.amount, 0), 'FM999999990.00');
BEGIN
  IF NEW.user_id IS NULL OR v_new_status = v_old_status THEN
    RETURN NEW;
  END IF;

  IF v_new_status IN ('finished', 'confirmed') THEN
    PERFORM public._emit_user_notification(
      NEW.user_id,
      'Deposit Confirmed (' || v_amt_label || ' USDT)',
      'Your ' || v_amt_label || ' USDT (TRC-20) deposit has been confirmed and credited to your wallet.',
      'reward',
      'deposit',
      'wallet:deposits:' || NEW.id,
      NEW.id,
      'dep_ok:' || NEW.id
    );
  ELSIF v_new_status IN ('failed', 'expired', 'refunded', 'partially_paid') THEN
    PERFORM public._emit_user_notification(
      NEW.user_id,
      CASE
        WHEN v_new_status = 'expired' THEN 'Deposit Order Expired'
        WHEN v_new_status = 'partially_paid' THEN 'Deposit Underpaid — Review Required'
        WHEN v_new_status = 'refunded' THEN 'Deposit Refunded'
        ELSE 'Deposit Failed'
      END,
      CASE
        WHEN v_new_status = 'expired' THEN 'Your ' || v_amt_label || ' USDT (TRC-20) deposit order expired before confirmation.'
        WHEN v_new_status = 'partially_paid' THEN 'Received deposit amount for your ' || v_amt_label || ' USDT order was below expected value and requires reconciliation.'
        WHEN v_new_status = 'refunded' THEN 'Your ' || v_amt_label || ' USDT deposit order was marked as refunded.'
        ELSE 'Your ' || v_amt_label || ' USDT (TRC-20) deposit did not complete. Please verify status in your Wallet.'
      END,
      'security',
      'deposit',
      'wallet:deposits:' || NEW.id,
      NEW.id,
      'dep_fail:' || NEW.id || ':' || v_new_status
    );
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.trg_fn_notify_deposit_outcome() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notify_deposit_outcome ON public.lottery_deposits;
CREATE TRIGGER trg_notify_deposit_outcome
  AFTER UPDATE OF status ON public.lottery_deposits
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_fn_notify_deposit_outcome();

-- 9C. Withdrawal Outcome Notifications (Never On Initial Request; Only Final States)
CREATE OR REPLACE FUNCTION public.trg_fn_notify_withdrawal_outcome()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $$
DECLARE
  v_new_status text := lower(trim(COALESCE(NEW.status, '')));
  v_old_status text := lower(trim(COALESCE(OLD.status, '')));
  v_amt_label text := to_char(COALESCE(NEW.amount, 0), 'FM999999990.00');
  v_net_label text := to_char(COALESCE(NEW.net_disbursal, 0), 'FM999999990.00');
BEGIN
  IF NEW.user_id IS NULL OR v_new_status = v_old_status THEN
    RETURN NEW;
  END IF;

  IF v_new_status = 'completed' THEN
    PERFORM public._emit_user_notification(
      NEW.user_id,
      'Withdrawal Approved (' || v_amt_label || ' USDT)',
      'Your withdrawal of ' || v_amt_label || ' USDT (Net ' || v_net_label || ' USDT TRC-20) has been approved and processed.',
      'reward',
      'withdrawal',
      'wallet:withdrawals:' || NEW.id,
      NEW.id,
      'wd_ok:' || NEW.id
    );
  ELSIF v_new_status IN ('flagged', 'rejected', 'failed') THEN
    PERFORM public._emit_user_notification(
      NEW.user_id,
      'Withdrawal Rejected & Refunded',
      'Your withdrawal request of ' || v_amt_label || ' USDT was not approved and the full amount has been refunded to your wallet.',
      'security',
      'withdrawal',
      'wallet:withdrawals:' || NEW.id,
      NEW.id,
      'wd_fail:' || NEW.id || ':' || v_new_status
    );
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.trg_fn_notify_withdrawal_outcome() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notify_withdrawal_outcome ON public.lottery_withdrawals;
CREATE TRIGGER trg_notify_withdrawal_outcome
  AFTER UPDATE OF status ON public.lottery_withdrawals
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_fn_notify_withdrawal_outcome();

-- ----------------------------------------------------------------------------
-- 10. Enable Realtime Publication for Per-User Broadcast Threads & Messages
-- ----------------------------------------------------------------------------
DO $$
DECLARE
  v_tbl text;
  v_tables text[] := ARRAY['broadcast_threads', 'broadcast_messages'];
BEGIN
  FOREACH v_tbl IN ARRAY v_tables LOOP
    EXECUTE format('ALTER TABLE public.%I REPLICA IDENTITY FULL;', v_tbl);
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
       AND NOT EXISTS (
         SELECT 1 FROM pg_publication_tables
         WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = v_tbl
       ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I;', v_tbl);
    END IF;
  END LOOP;
END $$;
