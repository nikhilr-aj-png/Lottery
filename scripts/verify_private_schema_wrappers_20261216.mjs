/**
 * Phase 2 Verification Suite — `20261216_private_schema_invoker_wrappers.sql`
 * Covers all 38/38 Security Advisor function warnings (`0028` + `0029`):
 *  - private RLS helpers (`private.is_admin`, `private.is_super_admin`)
 *  - `public.is_admin` / `public.is_super_admin` + 8 admin RPCs -> SECURITY INVOKER
 *  - `_is_user_vip` & `credit_virtual_credits` revoked from PUBLIC, anon, authenticated
 *  - 22 privileged RPCs relocated into unexposed `private.*_impl` behind `public.*` SECURITY INVOKER wrappers
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const m20261216 = fs.readFileSync(
  path.join(process.cwd(), 'supabase', 'migrations', '20261216_private_schema_invoker_wrappers.sql'),
  'utf8'
);

const WRAPPED_RPCS = [
  'check_username_availability',
  'admin_adjust_user_wallet_secure',
  'admin_delete_event_secure',
  'admin_process_withdrawal_secure',
  'admin_save_event_winning_digits_secure',
  'admin_update_user_player_category_secure',
  'buy_lottery_tickets_secure',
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

const INVOKER_ADMINS = [
  'admin_get_otp_security_summary',
  'admin_get_users_with_wallets',
  'admin_update_reward_settings',
  'admin_update_event_settings_secure',
  'admin_manage_scheduled_event_secure',
  'admin_update_platform_settings_secure',
  'admin_update_referral_settings_secure',
  'admin_manage_monthly_leaderboard_announcement',
];

test('1. Unexposed private schema helpers and recursion-free RLS policies present', () => {
  assert.match(m20261216, /CREATE SCHEMA IF NOT EXISTS private;/);
  assert.match(m20261216, /CREATE OR REPLACE FUNCTION private\.is_admin\(\)/);
  assert.match(m20261216, /CREATE OR REPLACE FUNCTION private\.is_super_admin\(\)/);
  assert.match(m20261216, /CREATE POLICY "profiles_select_policy"[\s\S]*private\.is_admin\(\)/);
  assert.match(m20261216, /CREATE POLICY "platform_settings_select_anon"[\s\S]*TO anon/);
  assert.match(m20261216, /CREATE POLICY "lottery_events_select_anon"[\s\S]*TO anon/);
  assert.match(m20261216, /REVOKE ALL ON FUNCTION public\._is_user_vip\(uuid\) FROM PUBLIC, anon, authenticated;/);
  assert.match(m20261216, /REVOKE ALL ON FUNCTION public\.credit_virtual_credits\(/);
});

test('2. Public admin/super-admin helpers and 8 admin RPCs use SECURITY INVOKER with anon revoked', () => {
  assert.match(m20261216, /CREATE OR REPLACE FUNCTION public\.is_admin\(\)[\s\S]*SECURITY INVOKER/);
  assert.match(m20261216, /CREATE OR REPLACE FUNCTION public\.is_super_admin\(\)[\s\S]*SECURITY INVOKER/);
  assert.match(m20261216, /REVOKE ALL ON FUNCTION public\.is_admin\(\) FROM PUBLIC, anon;/);
  assert.match(m20261216, /REVOKE ALL ON FUNCTION public\.is_super_admin\(\) FROM PUBLIC, anon;/);

  for (const fn of INVOKER_ADMINS) {
    assert.match(m20261216, new RegExp(`ALTER FUNCTION public\\.${fn}\\([^)]*\\) SECURITY INVOKER;`));
    assert.match(m20261216, new RegExp(`REVOKE ALL ON FUNCTION public\\.${fn}\\([^)]*\\) FROM PUBLIC, anon;`));
  }
});

test('3. All 22 privileged RPCs have private SECDEF _impl + public SECURITY INVOKER wrapper with strict ACLs', () => {
  for (const fn of WRAPPED_RPCS) {
    assert.match(m20261216, new RegExp(`CREATE OR REPLACE FUNCTION private\\.${fn}_impl\\(`), `Missing private.${fn}_impl`);
    assert.match(m20261216, new RegExp(`CREATE OR REPLACE FUNCTION public\\.${fn}\\([\\s\\S]*?SECURITY INVOKER`), `Public ${fn} must be SECURITY INVOKER`);
    if (fn === 'check_username_availability') {
      assert.match(m20261216, /GRANT EXECUTE ON FUNCTION public\.check_username_availability\(p_username text\) TO anon, authenticated, service_role;/);
    } else {
      assert.match(m20261216, new RegExp(`REVOKE ALL ON FUNCTION public\\.${fn}\\([^)]*\\) FROM PUBLIC, anon;`), `Missing anon revoke on public.${fn}`);
      assert.match(m20261216, new RegExp(`REVOKE ALL ON FUNCTION private\\.${fn}_impl\\([^)]*\\) FROM PUBLIC, anon;`), `Missing anon revoke on private.${fn}_impl`);
    }
  }
});
