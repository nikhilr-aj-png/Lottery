/**
 * Verification suite for complete Security Advisor remediation (20261215 + secure-rpc gateway)
 * Covers all 38/38 SECURITY DEFINER function warnings, Edge Function auth/role gating,
 * and client RPC gateway routing.
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const root = process.cwd();
const m20261215 = fs.readFileSync(
  path.join(root, 'supabase', 'migrations', '20261215_security_advisor_warn_remediation.sql'),
  'utf8'
);
const edgeFn = fs.readFileSync(
  path.join(root, 'supabase', 'functions', 'secure-rpc', 'index.ts'),
  'utf8'
);
const supabaseTs = fs.readFileSync(
  path.join(root, 'src', 'lib', 'supabase.ts'),
  'utf8'
);

const GATEWAY_RPCS = [
  'admin_adjust_user_wallet_secure',
  'admin_delete_event_secure',
  'admin_process_withdrawal_secure',
  'admin_save_event_winning_digits_secure',
  'admin_update_user_player_category_secure',
  'buy_lottery_tickets_secure',
  'check_username_availability',
  'claim_daily_bonus',
  'debit_virtual_credits',
  'finalize_lottery_draw_secure',
  'finalize_monthly_leaderboard_competition',
  'get_daily_reward_status',
  'get_leaderboard_rankings',
  'get_published_monthly_leaderboard_announcement',
  'get_taken_ticket_numbers',
  'get_user_tickets_with_events',
  'process_referral_registration',
  'purchase_vip_membership_secure',
  'request_withdrawal_secure',
  'spin_lucky_wheel',
  'sync_my_vip_expiry_secure',
  'verify_room_entry_secure',
];

test('1. Eliminates all 38 SECURITY DEFINER Advisor warnings (private RLS + INVOKER + service_role gateway)', () => {
  assert.match(m20261215, /CREATE SCHEMA IF NOT EXISTS private;/);
  assert.match(m20261215, /CREATE OR REPLACE FUNCTION private\.is_admin\(\)/);
  assert.match(m20261215, /CREATE OR REPLACE FUNCTION private\.is_super_admin\(\)/);
  assert.match(m20261215, /CREATE OR REPLACE FUNCTION public\.is_admin\(\)[\s\S]*SECURITY INVOKER/);
  assert.match(m20261215, /CREATE OR REPLACE FUNCTION public\.is_super_admin\(\)[\s\S]*SECURITY INVOKER/);
  assert.match(m20261215, /REVOKE ALL ON FUNCTION public\._is_user_vip\(uuid\) FROM PUBLIC, anon, authenticated;/);
  assert.match(m20261215, /REVOKE ALL ON FUNCTION public\.credit_virtual_credits\(/);
  assert.match(m20261215, /REVOKE ALL ON FUNCTION public\.secure_rpc_dispatch\(uuid, text, text, jsonb\) FROM PUBLIC, anon, authenticated;/);

  for (const fn of GATEWAY_RPCS) {
    assert.match(m20261215, new RegExp(`REVOKE ALL ON FUNCTION public\\.${fn}\\([\\s\\S]*?FROM PUBLIC, anon, authenticated;`), `Missing revoke on ${fn}`);
    assert.match(m20261215, new RegExp(`WHEN '${fn}' THEN`), `Missing dispatch branch for ${fn}`);
  }
});

test('2. Edge Function secure-rpc and src/lib/supabase.ts agree on full 22-RPC allowlist and enforce auth/roles', () => {
  for (const fn of GATEWAY_RPCS) {
    assert.match(edgeFn, new RegExp(`"${fn}"`), `Edge Function missing ${fn}`);
    assert.match(supabaseTs, new RegExp(`'${fn}'`), `Frontend gateway missing ${fn}`);
  }
  // Only check_username_availability may run unauthenticated
  assert.match(edgeFn, /const ANON_ALLOWED_RPCS = new Set\(\["check_username_availability"\]\);/);
  assert.match(edgeFn, /supabaseAdmin\.auth\.getUser\(bearer\)/);
  assert.match(edgeFn, /if \(!callerUid && !ANON_ALLOWED_RPCS\.has\(rpcName\)\)/);
  assert.match(edgeFn, /ADMIN_RPCS\.has\(rpcName\)/);
  assert.match(edgeFn, /SUPER_ADMIN_RPCS\.has\(rpcName\)/);
});

test('3. Claim-aware sub check prevents service_role bypass when gateway forwards user sub claims', () => {
  assert.match(
    m20261215,
    /IF NULLIF\(current_setting\('request\.jwt\.claim\.sub', true\), ''\) IS NULL/,
    'is_admin/is_super_admin must check sub claim before service_role bypass'
  );
  assert.match(m20261215, /PERFORM set_config\('request\.jwt\.claim\.sub', COALESCE\(p_caller_uid::text, ''\), true\);/);
});
