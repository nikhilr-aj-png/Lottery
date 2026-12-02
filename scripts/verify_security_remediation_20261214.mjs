/**
 * ============================================================================
 * SECURITY REMEDIATION & PERFORMANCE HARDENING REGRESSION TESTS (20261208-20261214)
 * ============================================================================
 * Strict offline / static / simulated behavioral verification.
 * Zero Production writes, zero real emails, zero real broadcasts.
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const rootDir = process.cwd();
const readMig = (file) => fs.readFileSync(path.join(rootDir, 'supabase', 'migrations', file), 'utf8');

const m20261208 = readMig('20261208_harden_otp_rpc_privileges_and_auth.sql');
const m20261209 = readMig('20261209_event_secret_isolation_and_advisor_fixes.sql');
const m20261210 = readMig('20261210_email_policy_and_delivery_status_hardening.sql');
const m20261211 = readMig('20261211_auth_users_direct_email_change_guard.sql');
const m20261212 = readMig('20261212_transactional_email_outbox_and_recovery.sql');
const m20261213 = readMig('20261213_notification_and_broadcast_center.sql');
const m20261214 = readMig('20261214_security_privilege_and_performance_hardening.sql');
const lotteryContextTsx = fs.readFileSync(path.join(rootDir, 'src', 'context', 'LotteryContext.tsx'), 'utf8');

test('1. CRITICAL — Lottery secret isolation (20261209): private table, sanitization, zero realtime exposure', () => {
  assert.match(m20261209, /CREATE TABLE IF NOT EXISTS public\.lottery_event_secrets/);
  assert.match(m20261209, /ALTER TABLE public\.lottery_event_secrets ENABLE ROW LEVEL SECURITY;\s*ALTER TABLE public\.lottery_event_secrets FORCE ROW LEVEL SECURITY;/);
  assert.match(m20261209, /REVOKE ALL ON TABLE public\.lottery_event_secrets FROM PUBLIC, anon, authenticated;/);
  assert.match(m20261209, /CREATE POLICY "lottery_event_secrets_service_only"[\s\S]*?TO service_role/);
  assert.match(m20261209, /CREATE TRIGGER trg_sanitize_lottery_events_public_row[\s\S]*?BEFORE INSERT OR UPDATE ON public\.lottery_events/);
  assert.match(m20261209, /NEW\.preset_winning_digits := NULL;\s*NEW\.server_seed := NULL;/);
  assert.doesNotMatch(m20261209, /ALTER PUBLICATION supabase_realtime ADD TABLE public\.lottery_event_secrets/i);
});

test('2. CRITICAL — OTP admin auth bypass closed (20261208 & 20261210): null-safe is_admin() and internal grants revoked', () => {
  for (const sql of [m20261208, m20261210]) {
    assert.match(sql, /CREATE OR REPLACE FUNCTION public\.admin_get_otp_security_summary\(\)[\s\S]*?IF NOT public\.is_admin\(\) THEN[\s\S]*?ERRCODE = '42501'/);
    assert.doesNotMatch(sql, /v_role NOT IN \('admin'/);
    assert.match(sql, /REVOKE ALL ON FUNCTION public\.admin_get_otp_security_summary\(\)\s*FROM PUBLIC, anon;/);
    assert.match(sql, /REVOKE ALL ON FUNCTION public\.request_otp_dispatch_guard\([\s\S]*?\)\s*FROM PUBLIC, anon, authenticated;/);
    assert.match(sql, /REVOKE ALL ON FUNCTION public\.finalize_otp_dispatch_log\([\s\S]*?\)\s*FROM PUBLIC, anon, authenticated;/);
  }
});

test('3. HIGH — VIP XP & Daily Streak manipulation blocked (20261214) while preserving legitimate SECURITY DEFINER RPCs', () => {
  assert.match(
    m20261214,
    /CREATE OR REPLACE FUNCTION public\.get_or_update_user_vip\([\s\S]*?SECURITY DEFINER[\s\S]*?SET search_path TO 'public', 'auth', 'pg_temp'/
  );
  assert.match(m20261214, /IF p_user_id IS NOT NULL AND v_caller_uid IS NOT NULL AND p_user_id <> v_caller_uid AND NOT v_is_trusted_admin THEN/);
  assert.match(m20261214, /REVOKE ALL ON FUNCTION public\.get_or_update_user_vip\(text, uuid\) FROM PUBLIC, anon;/);

  for (const tbl of ['user_vip_progress', 'user_daily_streaks']) {
    const insRe = new RegExp(`CREATE POLICY "${tbl}_insert_policy"[\\s\\S]*?TO authenticated[\\s\\S]*?WITH CHECK \\(\\(SELECT public\\.is_admin\\(\\)\\)\\);`);
    const updRe = new RegExp(`CREATE POLICY "${tbl}_update_policy"[\\s\\S]*?TO authenticated[\\s\\S]*?USING \\(\\(SELECT public\\.is_admin\\(\\)\\)\\)[\\s\\S]*?WITH CHECK \\(\\(SELECT public\\.is_admin\\(\\)\\)\\);`);
    const delRe = new RegExp(`CREATE POLICY "${tbl}_delete_policy"[\\s\\S]*?TO authenticated[\\s\\S]*?USING \\(\\(SELECT public\\.is_admin\\(\\)\\)\\);`);
    assert.match(m20261214, insRe, `${tbl} insert policy must require is_admin()`);
    assert.match(m20261214, updRe, `${tbl} update policy must require is_admin()`);
    assert.match(m20261214, delRe, `${tbl} delete policy must require is_admin()`);
  }

  // Verified server-write tables list includes both tables so direct table DML is also revoked
  assert.match(m20261214, /'user_vip_progress',\s*'user_daily_streaks'/);
  // Existing SECURITY DEFINER reward RPCs remain preserved cleanly
  assert.doesNotMatch(m20261214, /REVOKE ALL ON FUNCTION public\.claim_daily_bonus[\s\S]*?authenticated/);
  assert.doesNotMatch(m20261214, /REVOKE ALL ON FUNCTION public\.spin_lucky_wheel[\s\S]*?authenticated/);
});

test('4. HIGH — Notification & Broadcast security verified (20261213)', () => {
  assert.match(m20261213, /trg_protect_user_notification_immutable_cols/);
  assert.match(m20261213, /REVOKE ALL ON FUNCTION public\._deliver_admin_broadcast\(uuid, integer\) FROM PUBLIC, anon, authenticated;/);
  assert.match(m20261213, /broadcast_threads_select_own_or_admin[\s\S]*?auth\.uid\(\)/);
  assert.match(m20261213, /broadcast_messages_select_own_or_admin[\s\S]*?recipient_user_id/);
  assert.match(m20261213, /CREATE OR REPLACE FUNCTION public\._validate_broadcast_link/);
});

test('5. HIGH — Auth email change guard & Outbox privilege boundaries intact (20261210-20261212)', () => {
  assert.match(m20261210, /_validate_otp_recipient_email/);
  assert.match(m20261211, /CREATE TRIGGER trg_enforce_auth_users_email_policy[\s\S]*?BEFORE INSERT OR UPDATE ON auth\.users/);
  assert.match(m20261212, /ALTER TABLE outbox_private\.email_outbox FORCE ROW LEVEL SECURITY;/);
  assert.match(m20261212, /REVOKE ALL ON FUNCTION outbox_private\.enqueue_email_outbox_jobs\(jsonb\) FROM PUBLIC, anon, authenticated, service_role;/);
});

test('6. PERFORMANCE — Duplicate wallet indexes dropped, RLS initplan & FK indexes preserved (20261209 & 20261214)', () => {
  assert.match(m20261209, /DROP INDEX IF EXISTS public\.idx_wallet_ledger_idempotency;/);
  assert.match(m20261209, /DROP INDEX IF EXISTS public\.idx_wallet_ledger_ref_type_unique;/);
  assert.match(m20261214, /DROP INDEX IF EXISTS public\.idx_wallet_ledger_idempotency;/);
  assert.match(m20261214, /DROP INDEX IF EXISTS public\.idx_wallet_ledger_ref_type_unique;/);

  // Essential indexes are NOT dropped blindly
  for (const essential of [
    'idx_user_notif_created',
    'idx_lottery_withdrawals_user_id',
    'idx_lottery_deposits_user_id',
    'idx_admin_audit_logs_created',
    'idx_lottery_events_category_status',
    'idx_otp_request_logs_email_op_created',
    'idx_user_referrals_referral_code',
    'uq_wallet_ledger_ref_type',
  ]) {
    assert.doesNotMatch(m20261209, new RegExp(`DROP INDEX[^;]*${essential}`), `Must preserve ${essential}`);
    assert.doesNotMatch(m20261214, new RegExp(`DROP INDEX[^;]*${essential}`), `Must preserve ${essential}`);
  }

  assert.match(m20261209, /idx_winner_payouts_cancelled_by/);
  assert.match(m20261209, /idx_winner_payouts_deleted_by/);
  assert.match(m20261209, /idx_winner_payouts_processed_by/);
  assert.match(m20261209, /CREATE POLICY "vip_membership_logs_select_own_or_admin"[\s\S]*?\(SELECT auth\.uid\(\)\)/);
  assert.match(m20261209, /CREATE POLICY "Admins read otp_request_logs"[\s\S]*?\(SELECT auth\.uid\(\)\)/);
  assert.match(m20261214, /CREATE OR REPLACE FUNCTION public\.is_staff\(\)[\s\S]*?SET search_path TO 'public', 'auth', 'pg_temp'/);
  assert.match(m20261214, /CREATE POLICY "uploads_select"[\s\S]*?\(SELECT public\.is_admin\(\)\)[\s\S]*?\(SELECT public\.is_staff\(\)\)/);
  assert.match(m20261214, /DROP POLICY IF EXISTS "broadcast_threads_admin_write" ON public\.broadcast_threads;/);
  assert.match(m20261214, /CREATE POLICY "broadcast_threads_admin_insert"[\s\S]*?FOR INSERT TO authenticated/);
  assert.match(m20261214, /DROP POLICY IF EXISTS "broadcast_messages_admin_write" ON public\.broadcast_messages;/);
  assert.match(m20261214, /CREATE POLICY "broadcast_messages_admin_insert"[\s\S]*?FOR INSERT TO authenticated/);
  assert.match(m20261214, /idx_admin_broadcasts_created_by/);
  assert.match(m20261214, /idx_admin_broadcasts_updated_by/);
  assert.match(m20261214, /idx_broadcast_messages_sender_id/);
  assert.match(m20261214, /idx_user_notifications_thread_id/);
});

test('8. ADVISOR CATEGORIES A/B/C — 4 search_path fixes, 14 anon revokes, and 5 internal authenticated revokes verified', () => {
  for (const fn of ['get_server_time_ms', '_compute_event_window_end', '_resolve_vip_reward_amount', '_compute_vip_expiry']) {
    assert.match(m20261209, new RegExp(`ALTER FUNCTION public\\.${fn}\\([^)]*\\) SET search_path TO 'public', 'pg_temp';`));
  }

  const combinedAclSql = `${m20261208}\n${m20261209}\n${m20261210}\n${m20261214}`;
  const revokedFromAnon = [
    'admin_get_otp_security_summary',
    'request_otp_dispatch_guard',
    'finalize_otp_dispatch_log',
    'protect_profile_sensitive_columns',
    'expire_vip_memberships_tick',
    'get_authoritative_referral_settings',
    'admin_process_withdrawal_secure',
    'admin_update_referral_settings_secure',
    'get_user_tickets_with_events',
    'process_referral_registration',
    'purchase_vip_membership_secure',
    'request_withdrawal_secure',
    'sync_my_vip_expiry_secure',
    'verify_room_entry_secure',
  ];
  for (const fn of revokedFromAnon) {
    assert.match(combinedAclSql, new RegExp(`REVOKE ALL ON FUNCTION public\\.${fn}\\([^)]*\\)\\s*FROM PUBLIC, anon`), `Expected anon revoke on ${fn}`);
  }

  for (const fn of ['protect_profile_sensitive_columns', 'expire_vip_memberships_tick', 'get_authoritative_referral_settings', 'request_otp_dispatch_guard', 'finalize_otp_dispatch_log']) {
    assert.match(combinedAclSql, new RegExp(`REVOKE ALL ON FUNCTION public\\.${fn}\\([^)]*\\)\\s*FROM PUBLIC, anon, authenticated`), `Expected authenticated revoke on internal ${fn}`);
  }
});

test('7. PRIVILEGES & APP MISMATCH — TRUNCATE/TRIGGER/REFERENCES revoked, anon hardened, dead creditCredits removed', () => {
  assert.match(m20261214, /REVOKE TRUNCATE, TRIGGER, REFERENCES ON TABLE public\.%I FROM PUBLIC, anon, authenticated;/);
  assert.match(m20261214, /REVOKE INSERT, UPDATE, DELETE ON TABLE public\.%I FROM PUBLIC, anon;/);
  assert.match(m20261214, /REVOKE ALL ON FUNCTION public\.verify_room_entry_secure\(text\) FROM PUBLIC, anon;/);
  assert.match(m20261214, /REVOKE ALL ON FUNCTION public\.credit_virtual_credits\([\s\S]*?\) FROM PUBLIC, anon;/);
  assert.match(m20261214, /REVOKE ALL ON FUNCTION public\.debit_virtual_credits\([\s\S]*?\) FROM PUBLIC, anon;/);
  assert.match(m20261214, /CREATE OR REPLACE FUNCTION public\.verify_admin_operator_passkey[\s\S]*?IF NOT COALESCE\(public\.is_admin\(\), false\) THEN/);
  assert.match(m20261214, /REVOKE ALL ON FUNCTION public\.verify_admin_operator_passkey\(text\) FROM PUBLIC, anon;/);
  assert.match(m20261214, /REVOKE ALL ON FUNCTION public\.is_staff\(\) FROM PUBLIC, anon;/);
  assert.match(m20261214, /GRANT EXECUTE ON FUNCTION public\.is_staff\(\) TO authenticated, service_role;/);
  assert.match(m20261214, /REVOKE ALL ON FUNCTION public\.resolve_referrer_by_code\(text\) FROM PUBLIC, anon, authenticated;/);
  assert.match(m20261214, /CREATE OR REPLACE FUNCTION public\._is_user_vip\(p_user_id uuid\)/);

  // Dead/mismatched creditCredits wrapper removed while preserving debitCredits
  assert.ok(!lotteryContextTsx.includes('const creditCredits'), 'Obsolete creditCredits wrapper should be removed');
  assert.ok(!lotteryContextTsx.includes('credit_virtual_credits'), 'Frontend should not expose admin-only credit_virtual_credits wrapper');
  assert.ok(lotteryContextTsx.includes('debitCredits'), 'Legitimate debitCredits helper must remain preserved');
});
