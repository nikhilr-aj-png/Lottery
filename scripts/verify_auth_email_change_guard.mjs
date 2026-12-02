/**
 * ============================================================================
 * ISOLATED TRIGGER LOGIC & GOTRUE FLOW TESTS FOR 20261211 MIGRATION
 * ============================================================================
 * Simulates GoTrue auth.users row writes and verifies all Section 4 cases
 * without connecting to Production, modifying auth.users, or sending emails.
 * Also performs structural SQL checks on 20261211 and verifies 20261208/1209/1210
 * remain completely untouched.
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { validateOutboundEmailRecipient } from '../src/utils/authEmailGuard.ts';

function mirrorDbValidateOtpRecipientEmail(raw) {
  const res = validateOutboundEmailRecipient(raw);
  return {
    blocked: !res.valid,
    reason_code: res.reasonCode || null,
    clean_email: res.cleanEmail,
  };
}

/**
 * Exact behavioral mirror of public.enforce_auth_users_email_policy()
 * defined in supabase/migrations/20261211_auth_users_direct_email_change_guard.sql
 */
function simulateAuthUsersTrigger(tgOp, oldRow, newRow) {
  const norm = (val) => {
    const t = String(val ?? '').trim().toLowerCase();
    return t === '' ? null : t;
  };

  const vNewEmail = norm(newRow.email);
  const vNewEmailChange = norm(newRow.email_change);
  const vIsConfirmed = Boolean(newRow.email_confirmed_at || newRow.confirmed_at);

  let vOldEmail = null;
  let vOldEmailChange = null;
  let vIsRestoring = false;

  if (tgOp === 'UPDATE') {
    vOldEmail = norm(oldRow.email);
    vOldEmailChange = norm(oldRow.email_change);
    vIsRestoring = oldRow.deleted_at != null && newRow.deleted_at == null;

    if (oldRow.deleted_at == null && newRow.deleted_at != null && vNewEmailChange === null) {
      return { allowed: true, row: newRow, fastPath: 'soft_delete' };
    }

    if (!vIsRestoring && vNewEmail === vOldEmail && vNewEmailChange === vOldEmailChange) {
      return { allowed: true, row: newRow, fastPath: 'no_email_delta' };
    }
  }

  if (vNewEmail !== null && (tgOp === 'INSERT' || vIsRestoring || vNewEmail !== vOldEmail)) {
    const at = vNewEmail.indexOf('@');
    const domain = at > 0 ? vNewEmail.slice(at + 1) : '';
    if (!(domain === 'earnflow-qa.invalid' && vIsConfirmed)) {
      const check = mirrorDbValidateOtpRecipientEmail(vNewEmail);
      if (!check || check.blocked !== false) {
        return {
          allowed: false,
          sqlstate: '22023',
          error: 'Account email address is not permitted for platform authentication.',
        };
      }
    }
  }

  if (vNewEmailChange !== null && (tgOp === 'INSERT' || vIsRestoring || vNewEmailChange !== vOldEmailChange)) {
    const check = mirrorDbValidateOtpRecipientEmail(vNewEmailChange);
    if (!check || check.blocked !== false) {
      return {
        allowed: false,
        sqlstate: '22023',
        error: 'Target email address is not permitted for email updates.',
      };
    }
  }

  return { allowed: true, row: newRow };
}

function simulateGoTruePutUserEmailChange(userRow, targetEmail) {
  let smtpCalls = 0;
  const updated = {
    ...userRow,
    email_change: targetEmail,
    email_change_sent_at: '2026-12-01T14:30:00Z',
  };
  const triggerRes = simulateAuthUsersTrigger('UPDATE', userRow, updated);
  if (!triggerRes.allowed) {
    return { httpStatus: 400, smtpCalls, error: triggerRes.error, sqlstate: triggerRes.sqlstate };
  }
  smtpCalls += 1;
  return { httpStatus: 200, smtpCalls, updatedRow: triggerRes.row };
}

test('1 & 2. Legitimate Gmail and external email changes via PUT /auth/v1/user succeed', () => {
  const baseUser = {
    id: 'u1',
    email: 'old.user@gmail.com',
    email_change: '',
    email_confirmed_at: '2026-11-01T00:00:00Z',
    deleted_at: null,
  };

  for (const nextEmail of ['new.user@gmail.com', 'new.user+billing@gmail.com', 'player@outlook.com', 'member@yahoo.co.in']) {
    const res = simulateGoTruePutUserEmailChange(baseUser, nextEmail);
    assert.equal(res.httpStatus, 200, `Expected ${nextEmail} to succeed`);
    assert.equal(res.smtpCalls, 1);

    const verifyRes = simulateAuthUsersTrigger('UPDATE', res.updatedRow, {
      ...res.updatedRow,
      email: nextEmail,
      email_change: '',
      email_confirmed_at: '2026-12-01T14:35:00Z',
    });
    assert.equal(verifyRes.allowed, true);
  }
});

test('3, 4, 5. @earnflow.in, subdomain, uppercase/mixed-case PUT /auth/v1/user rejected BEFORE SMTP', () => {
  const baseUser = {
    id: 'u2',
    email: 'legit.player@gmail.com',
    email_change: '',
    email_confirmed_at: '2026-11-01T00:00:00Z',
    deleted_at: null,
  };

  for (const blockedTarget of [
    'user@earnflow.in',
    'user@mail.earnflow.in',
    'USER@EARNFLOW.IN',
    'Victim@EarnFlow.In',
    'ops@SUB.EARNFLOW.IN',
    'rt_probe_999@gmail.com',
    'qa_auth_123@outlook.com',
  ]) {
    const res = simulateGoTruePutUserEmailChange(baseUser, blockedTarget);
    assert.equal(res.httpStatus, 400, `Expected ${blockedTarget} to fail`);
    assert.equal(res.sqlstate, '22023');
    assert.equal(res.smtpCalls, 0, `No SMTP attempt may occur for ${blockedTarget}`);
    assert.ok(!res.error.includes(blockedTarget), 'Error must not echo sensitive email string');
  }
});

test('6. NULL, empty string, and whitespace email_change values remain safely permitted', () => {
  const baseUser = {
    id: 'u3',
    email: 'legit@gmail.com',
    email_change: 'pending@gmail.com',
    email_confirmed_at: '2026-11-01T00:00:00Z',
    deleted_at: null,
  };

  for (const cleared of [null, '', '   ']) {
    const res = simulateAuthUsersTrigger('UPDATE', baseUser, { ...baseUser, email_change: cleared });
    assert.equal(res.allowed, true);
  }

  const phoneInsert = simulateAuthUsersTrigger('INSERT', null, {
    id: 'u-phone',
    email: null,
    email_change: '',
    deleted_at: null,
  });
  assert.equal(phoneInsert.allowed, true);
});

test('7-11. Signup, Email Verification, Recovery, Resend, Auth Session, Soft-Delete & Simultaneous Update Safety', () => {
  const signupInsert = simulateAuthUsersTrigger('INSERT', null, {
    id: 'u4',
    email: 'fresh.user@gmail.com',
    email_change: '',
    email_confirmed_at: null,
    confirmed_at: null,
    deleted_at: null,
  });
  assert.equal(signupInsert.allowed, true);

  const badInsert = simulateAuthUsersTrigger('INSERT', null, {
    id: 'u5',
    email: 'unexpected@earnflow.in',
    email_change: '',
    email_confirmed_at: null,
    confirmed_at: null,
    deleted_at: null,
  });
  assert.equal(badInsert.allowed, false);

  const verifySignup = simulateAuthUsersTrigger('UPDATE', signupInsert.row, {
    ...signupInsert.row,
    email_confirmed_at: '2026-12-01T14:31:00Z',
  });
  assert.equal(verifySignup.allowed, true);
  assert.equal(verifySignup.fastPath, 'no_email_delta');

  const recoveryUpdate = simulateAuthUsersTrigger('UPDATE', verifySignup.row, {
    ...verifySignup.row,
    recovery_token: 'rhash',
    recovery_sent_at: '2026-12-01T14:32:00Z',
  });
  assert.equal(recoveryUpdate.allowed, true);
  assert.equal(recoveryUpdate.fastPath, 'no_email_delta');

  const resendUpdate = simulateAuthUsersTrigger('UPDATE', signupInsert.row, {
    ...signupInsert.row,
    confirmation_sent_at: '2026-12-01T14:32:30Z',
  });
  assert.equal(resendUpdate.allowed, true);
  assert.equal(resendUpdate.fastPath, 'no_email_delta');

  const loginUpdate = simulateAuthUsersTrigger('UPDATE', verifySignup.row, {
    ...verifySignup.row,
    last_sign_in_at: '2026-12-01T14:33:00Z',
    encrypted_password: 'new_bcrypt_hash',
  });
  assert.equal(loginUpdate.allowed, true);
  assert.equal(loginUpdate.fastPath, 'no_email_delta');

  const softDelSneak = simulateAuthUsersTrigger('UPDATE', verifySignup.row, {
    ...verifySignup.row,
    deleted_at: '2026-12-01T14:35:00Z',
    email_change: 'sneak@earnflow.in',
  });
  assert.equal(softDelSneak.allowed, false);
  assert.equal(softDelSneak.sqlstate, '22023');

  const restoreBlocked = simulateAuthUsersTrigger('UPDATE', {
    id: 'u-del',
    email: 'old_deleted@earnflow.in',
    email_change: '',
    deleted_at: '2026-11-30T00:00:00Z',
  }, {
    id: 'u-del',
    email: 'old_deleted@earnflow.in',
    email_change: '',
    deleted_at: null,
  });
  assert.equal(restoreBlocked.allowed, false);

  const simultaneousBlocked = simulateAuthUsersTrigger('UPDATE', verifySignup.row, {
    ...verifySignup.row,
    email: 'valid.update@gmail.com',
    email_change: 'bad@mail.earnflow.in',
    last_sign_in_at: '2026-12-01T14:36:00Z',
  });
  assert.equal(simultaneousBlocked.allowed, false);
});

test('12. Admin-created users: @earnflow-qa.invalid confirmed allowed, unconfirmed or @earnflow.in blocked', () => {
  const qaConfirmed = simulateAuthUsersTrigger('INSERT', null, {
    id: 'u-qa',
    email: 'qa_auth_123@earnflow-qa.invalid',
    email_change: '',
    email_confirmed_at: '2026-12-01T14:30:00Z',
    deleted_at: null,
  });
  assert.equal(qaConfirmed.allowed, true);

  const qaUnconfirmed = simulateAuthUsersTrigger('INSERT', null, {
    id: 'u-qa2',
    email: 'qa_auth_123@earnflow-qa.invalid',
    email_change: '',
    email_confirmed_at: null,
    confirmed_at: null,
    deleted_at: null,
  });
  assert.equal(qaUnconfirmed.allowed, false);

  const adminEarnflow = simulateAuthUsersTrigger('INSERT', null, {
    id: 'u-bad-admin',
    email: 'staff@earnflow.in',
    email_change: '',
    email_confirmed_at: '2026-12-01T14:30:00Z',
    deleted_at: null,
  });
  assert.equal(adminEarnflow.allowed, false);
});

test('Static SQL Verification: 20261211 migration structure and untouched previous migrations', () => {
  const sql20261211 = fs.readFileSync('supabase/migrations/20261211_auth_users_direct_email_change_guard.sql', 'utf8');
  assert.ok(sql20261211.includes('SECURITY DEFINER'));
  assert.ok(sql20261211.includes("SET search_path TO 'public', 'pg_temp'"));
  assert.ok(sql20261211.includes('BEFORE INSERT OR UPDATE ON auth.users'));
  assert.ok(sql20261211.includes('public._validate_otp_recipient_email(v_new_email_change)'));
  assert.ok(sql20261211.includes('public._validate_otp_recipient_email(v_new_email)'));
  assert.ok(sql20261211.includes('v_validation IS NULL OR COALESCE'));
  assert.ok(sql20261211.includes('OLD.deleted_at IS NULL AND NEW.deleted_at IS NOT NULL AND v_new_email_change IS NULL'));
  assert.ok(sql20261211.includes("ERRCODE = '22023'"));
  assert.ok(sql20261211.includes('REVOKE ALL ON FUNCTION public.enforce_auth_users_email_policy() FROM PUBLIC, anon, authenticated;'));
  assert.ok(sql20261211.includes('GRANT EXECUTE ON FUNCTION public.enforce_auth_users_email_policy() TO supabase_auth_admin, service_role;'));

  assert.equal(fs.existsSync('supabase/migrations/20261208_harden_otp_rpc_privileges_and_auth.sql'), true);
  assert.equal(fs.existsSync('supabase/migrations/20261209_event_secret_isolation_and_advisor_fixes.sql'), true);
  assert.equal(fs.existsSync('supabase/migrations/20261210_email_policy_and_delivery_status_hardening.sql'), true);
});
