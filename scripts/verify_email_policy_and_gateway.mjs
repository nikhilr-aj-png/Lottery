/**
 * ============================================================================
 * ISOLATED EMAIL POLICY, GATEWAY & SUPPORT REGRESSION TESTS (OFFLINE / MOCKED)
 * ============================================================================
 * Zero real emails, zero production API/RPC calls, zero DNS/SMTP mutations.
 * Tests all 14 scenarios requested in STRICT EMAIL ARCHITECTURE HARDENING.
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
  PLATFORM_SENDER_GMAIL,
  normalizeAuthEmail,
  validateOtpRecipientEmail,
  validateOutboundEmailRecipient,
  validatePlatformSupportEmail,
  validateSignupPassword,
  createOtpIdempotencyKey,
  getRemainingOtpCooldown,
  setOtpCooldown,
  clearOtpCooldown,
} from '../src/utils/authEmailGuard.ts';

function mirrorSqlValidateRecipientEmail(rawEmail) {
  const clean = normalizeAuthEmail(rawEmail);
  const regex =
    /^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/;
  if (!clean || !regex.test(clean)) {
    return { blocked: true, reason_code: 'INVALID_EMAIL_FORMAT' };
  }
  const atIdx = clean.indexOf('@');
  const local = clean.slice(0, atIdx);
  const baseLocal = local.split('+')[0] || local;
  const domain = clean.slice(atIdx + 1);
  if (domain === 'earnflow.in' || domain.endsWith('.earnflow.in')) {
    return { blocked: true, reason_code: 'UNROUTABLE_PLATFORM_DOMAIN' };
  }
  const prefixRe = /^(qa_auth|rt_probe|e2e_|test_probe|probe_|synthetic_)/;
  if (prefixRe.test(local) || prefixRe.test(baseLocal)) {
    return { blocked: true, reason_code: 'SYNTHETIC_QA_PREFIX_BLOCKED' };
  }
  const blockedDomains = new Set([
    'example.com',
    'example.org',
    'example.net',
    'earnflow.test',
    'earnflow-e2e.test',
    'mailinator.com',
    'yopmail.com',
    'guerrillamail.com',
    '10minutemail.com',
  ]);
  if (blockedDomains.has(domain) || /\.(test|invalid|local|localhost|example)$/.test(domain)) {
    return { blocked: true, reason_code: 'RESERVED_OR_DISPOSABLE_DOMAIN' };
  }
  return { blocked: false, clean_email: clean };
}

function createMockOtpGatewayHarness() {
  const logs = [];
  const rateLimits = new Map();
  const existingUsers = new Set(['legit.user@gmail.com', 'legacy.test@earnflow.in']);
  let outboundEmailAttempts = 0;

  function mockBeforeUserCreatedHook(email) {
    const check = mirrorSqlValidateRecipientEmail(email);
    if (check.blocked) {
      logs.push({
        email,
        triggering_service: 'supabase_hook_before_user_created',
        delivery_status: 'blocked_synthetic',
        delivery_stage: 'blocked_before_dispatch',
        reason_code: check.reason_code,
      });
      return { status: 403, blocked: true, reasonCode: check.reason_code };
    }
    return { status: 200, blocked: false };
  }

  function mockGatewayRequest({
    action,
    email,
    password = 'StrongPassword123!',
    idempotencyKey = '',
    dryRun = false,
    nowMs = Date.now(),
  }) {
    const cleanEmail = normalizeAuthEmail(email);
    const validation = mirrorSqlValidateRecipientEmail(cleanEmail);
    if (validation.blocked) {
      logs.push({
        email: cleanEmail,
        operation_type: action,
        delivery_status: 'blocked_synthetic',
        delivery_stage: 'blocked_before_dispatch',
        reason_code: validation.reason_code,
      });
      return {
        status: 400,
        body: { success: false, blocked: true, reasonCode: validation.reason_code },
      };
    }

    if (dryRun) {
      logs.push({
        email: cleanEmail,
        operation_type: action,
        delivery_status: 'dry_run_sandbox',
        delivery_stage: 'dry_run_sandbox',
      });
      return {
        status: 200,
        body: { success: false, blocked: true, sandbox: true, reasonCode: 'QA_SANDBOX_ISOLATED' },
      };
    }

    if (
      idempotencyKey &&
      logs.some(
        (l) =>
          l.idempotency_key === idempotencyKey &&
          l.delivery_status === 'allowed_dispatched' &&
          nowMs - l.created_at < 180_000
      )
    ) {
      logs.push({
        email: cleanEmail,
        operation_type: action,
        delivery_status: 'dedup_replayed',
        delivery_stage: 'blocked_before_dispatch',
      });
      return {
        status: 400,
        body: { success: false, blocked: true, deduplicated: true, reasonCode: 'DUPLICATE_REQUEST_IDEMPOTENT' },
      };
    }

    const group = action === 'recovery' ? 'recovery' : 'signup_otp';
    const cooldownKey = `${group}:${cleanEmail}`;
    const lastSent = rateLimits.get(cooldownKey) || 0;
    if (nowMs - lastSent < 60_000) {
      const retryAfterSeconds = Math.ceil((60_000 - (nowMs - lastSent)) / 1000);
      logs.push({
        email: cleanEmail,
        operation_type: action,
        delivery_status: 'blocked_cooldown',
        delivery_stage: 'blocked_before_dispatch',
      });
      return {
        status: 429,
        body: { success: false, blocked: true, reasonCode: 'COOLDOWN_ACTIVE', retryAfterSeconds },
      };
    }

    rateLimits.set(cooldownKey, nowMs);
    if (action === 'signup' && password.length < 8) {
      return { status: 400, body: { success: false, reasonCode: 'INVALID_PASSWORD' } };
    }

    // Simulated GoTrue call (in-memory only, zero network)
    if (action === 'signup') {
      existingUsers.add(cleanEmail);
    }
    outboundEmailAttempts += 1;

    const entry = {
      id: `log_${logs.length + 1}`,
      email: cleanEmail,
      operation_type: action,
      idempotency_key: idempotencyKey || null,
      delivery_status: 'allowed_dispatched',
      delivery_stage: 'delivery_status_unknown',
      created_at: nowMs,
    };
    logs.push(entry);

    return {
      status: 200,
      body: {
        success: true,
        cooldownSeconds: 60,
        logId: entry.id,
        deliveryState: {
          requestAccepted: true,
          authProviderAccepted: true,
          smtpHandoffAttempted: true,
          actualDeliveryConfirmed: false,
          bounceReceived: false,
          stage: 'delivery_status_unknown',
          smtpProvider: 'gmail_smtp',
          senderEmail: PLATFORM_SENDER_GMAIL,
        },
      },
    };
  }

  return {
    mockGatewayRequest,
    mockBeforeUserCreatedHook,
    getLogs: () => logs,
    getOutboundAttempts: () => outboundEmailAttempts,
  };
}

test('1 & 2. Legitimate Gmail and external recipients remain allowed (including Gmail +tags)', () => {
  for (const validAddr of [
    'player.one@gmail.com',
    'player.one+vip@gmail.com',
    'alice@outlook.com',
    'bob.smith@yahoo.co.in',
    'user@proton.me',
  ]) {
    const res = validateOtpRecipientEmail(validAddr);
    assert.equal(res.valid, true, `Expected ${validAddr} to be allowed`);
    assert.equal(res.cleanEmail, validAddr.toLowerCase());
    assert.equal(mirrorSqlValidateRecipientEmail(validAddr).blocked, false);
  }
});

test('3. @earnflow.in and subdomains are strictly blocked across frontend & SQL mirror', () => {
  for (const addr of ['user@earnflow.in', 'admin@earnflow.in', 'ops@mail.earnflow.in', 'support@sub.earnflow.in']) {
    const res = validateOtpRecipientEmail(addr);
    assert.equal(res.valid, false);
    assert.equal(res.reasonCode, 'UNROUTABLE_PLATFORM_DOMAIN');
    const sqlRes = mirrorSqlValidateRecipientEmail(addr);
    assert.equal(sqlRes.blocked, true);
    assert.equal(sqlRes.reason_code, 'UNROUTABLE_PLATFORM_DOMAIN');
  }
});

test('4 & 5. Synthetic RT_PROBE and qa_auth variants (+tags, mixed case) are blocked', () => {
  const cases = [
    ['RT_PROBE_123@earnflow.in', 'UNROUTABLE_PLATFORM_DOMAIN'],
    ['rt_probe_1795835821501@earnflow.in', 'UNROUTABLE_PLATFORM_DOMAIN'],
    ['rt_probe_123@gmail.com', 'SYNTHETIC_QA_PREFIX_BLOCKED'],
    ['RT_PROBE+ci@gmail.com', 'SYNTHETIC_QA_PREFIX_BLOCKED'],
    ['qa_auth_123@earnflow.in', 'UNROUTABLE_PLATFORM_DOMAIN'],
    ['qa_auth_123@outlook.com', 'SYNTHETIC_QA_PREFIX_BLOCKED'],
    ['e2e_user@yahoo.com', 'SYNTHETIC_QA_PREFIX_BLOCKED'],
  ];
  for (const [addr, expectedCode] of cases) {
    const res = validateOtpRecipientEmail(addr);
    assert.equal(res.valid, false, `Expected ${addr} to be blocked`);
    assert.equal(res.reasonCode, expectedCode);
    assert.equal(mirrorSqlValidateRecipientEmail(addr).blocked, true);
  }
});

test('6 & 7. Uppercase, whitespace, mixed-case, and malformed email normalization', () => {
  const okMixed = validateOtpRecipientEmail('  Player.Two@GMAIL.COM  ');
  assert.equal(okMixed.valid, true);
  assert.equal(okMixed.cleanEmail, 'player.two@gmail.com');

  assert.equal(validateOtpRecipientEmail('User@EarnFlow.IN').reasonCode, 'UNROUTABLE_PLATFORM_DOMAIN');
  assert.equal(validateOtpRecipientEmail('USER@MAIL.EARNFLOW.IN').reasonCode, 'UNROUTABLE_PLATFORM_DOMAIN');

  for (const malformed of ['', '   ', 'not-an-email', 'a@b', 'a@b.', '@gmail.com', 'user@.com', 'user@domain..com']) {
    const res = validateOtpRecipientEmail(malformed);
    assert.equal(res.valid, false, `Expected malformed "${malformed}" to fail`);
    assert.equal(mirrorSqlValidateRecipientEmail(malformed).blocked, true);
  }
});

test('8, 9, 10, 11, 12, 14. Mocked Gateway + Auth Hook: delivery semantics, signup, recovery, cooldown, idempotency, audit logging', () => {
  const harness = createMockOtpGatewayHarness();
  const t0 = 1_800_000_000_000;

  // Direct GoTrue signup bypass blocked at Postgres before_user_created hook
  assert.equal(harness.mockBeforeUserCreatedHook('RT_PROBE_123@earnflow.in').status, 403);
  assert.equal(harness.mockBeforeUserCreatedHook('user@earnflow.in').status, 403);
  assert.equal(harness.mockBeforeUserCreatedHook('legit.user@gmail.com').status, 200);

  // Blocked synthetic & @earnflow.in never trigger SMTP dispatch
  const blocked1 = harness.mockGatewayRequest({ action: 'signup', email: 'rt_probe_1795835821501@earnflow.in', nowMs: t0 });
  const blocked2 = harness.mockGatewayRequest({ action: 'recovery', email: 'user@earnflow.in', nowMs: t0 });
  assert.equal(blocked1.status, 400);
  assert.equal(blocked2.status, 400);
  assert.equal(harness.getOutboundAttempts(), 0);

  // Legitimate Gmail signup -> HTTP 200 reports unknown final delivery (NOT confirmed) & sender = earnflow.user@gmail.com
  const idemKey = createOtpIdempotencyKey('signup', 'legit.user@gmail.com');
  const signupOk = harness.mockGatewayRequest({
    action: 'signup',
    email: 'legit.user@gmail.com',
    idempotencyKey: idemKey,
    nowMs: t0,
  });
  assert.equal(signupOk.status, 200);
  assert.equal(signupOk.body.deliveryState.requestAccepted, true);
  assert.equal(signupOk.body.deliveryState.authProviderAccepted, true);
  assert.equal(signupOk.body.deliveryState.smtpHandoffAttempted, true);
  assert.equal(signupOk.body.deliveryState.actualDeliveryConfirmed, false);
  assert.equal(signupOk.body.deliveryState.bounceReceived, false);
  assert.equal(signupOk.body.deliveryState.stage, 'delivery_status_unknown');
  assert.equal(signupOk.body.deliveryState.senderEmail, 'earnflow.user@gmail.com');
  assert.equal(harness.getOutboundAttempts(), 1);

  // Idempotency duplicate within 180s does not re-dispatch SMTP
  const dup = harness.mockGatewayRequest({
    action: 'resend_signup',
    email: 'legit.user@gmail.com',
    idempotencyKey: idemKey,
    nowMs: t0 + 10_000,
  });
  assert.equal(dup.body.deduplicated, true);
  assert.equal(harness.getOutboundAttempts(), 1);

  // 60s cooldown blocks rapid resend_signup
  const cooldownBlocked = harness.mockGatewayRequest({
    action: 'resend_signup',
    email: 'legit.user@gmail.com',
    idempotencyKey: 'different_key',
    nowMs: t0 + 15_000,
  });
  assert.equal(cooldownBlocked.status, 429);
  assert.equal(cooldownBlocked.body.reasonCode, 'COOLDOWN_ACTIVE');
  assert.equal(harness.getOutboundAttempts(), 1);

  // Password recovery is a separate cooldown group and succeeds for legitimate external email
  const recOk = harness.mockGatewayRequest({
    action: 'recovery',
    email: 'player.ext@outlook.com',
    idempotencyKey: 'rec_1',
    nowMs: t0 + 20_000,
  });
  assert.equal(recOk.status, 200);
  assert.equal(recOk.body.deliveryState.actualDeliveryConfirmed, false);
  assert.equal(harness.getOutboundAttempts(), 2);

  // Sandbox dryRun never triggers outbound SMTP
  const dryRun = harness.mockGatewayRequest({
    action: 'signup',
    email: 'sandbox.tester@gmail.com',
    dryRun: true,
    nowMs: t0 + 25_000,
  });
  assert.equal(dryRun.body.sandbox, true);
  assert.equal(harness.getOutboundAttempts(), 2);

  // Audit log assertions
  const logs = harness.getLogs();
  assert.ok(logs.some((l) => l.delivery_status === 'blocked_synthetic' && l.delivery_stage === 'blocked_before_dispatch'));
  assert.ok(logs.some((l) => l.delivery_status === 'allowed_dispatched' && l.delivery_stage === 'delivery_status_unknown'));
  assert.ok(logs.some((l) => l.delivery_status === 'dedup_replayed'));
  assert.ok(logs.some((l) => l.delivery_status === 'blocked_cooldown'));
  assert.ok(logs.some((l) => l.delivery_status === 'dry_run_sandbox'));
});

test('13 & Static Policy Checks: Single Gmail identity, Support/Admin mailto & no client GoTrue bypass', () => {
  assert.equal(PLATFORM_SENDER_GMAIL, 'earnflow.user@gmail.com');
  assert.equal(validatePlatformSupportEmail('earnflow.user@gmail.com').valid, true);
  assert.equal(validatePlatformSupportEmail('support@earnflow.in').valid, false);
  assert.equal(validateOutboundEmailRecipient('rt_probe_123@earnflow.in').valid, false);

  const lotteryCtx = fs.readFileSync('src/context/LotteryContext.tsx', 'utf8');
  assert.ok(!lotteryCtx.includes('supabase.auth.signUp('), 'Client must not bypass auth-otp-gateway with direct signUp');
  assert.ok(!lotteryCtx.includes('resetPasswordForEmail('), 'Client must not bypass auth-otp-gateway with direct resetPasswordForEmail');
  assert.ok(!lotteryCtx.includes('signInWithOtp('), 'Client must not bypass auth-otp-gateway with direct signInWithOtp');
  assert.ok(!lotteryCtx.includes('supabase.auth.resend('), 'Client must not bypass auth-otp-gateway with direct resend');

  const gatewaySrc = fs.readFileSync('supabase/functions/auth-otp-gateway/index.ts', 'utf8');
  assert.ok(gatewaySrc.includes('actualDeliveryConfirmed: false'), 'Gateway must not mark GoTrue HTTP 200 as confirmed delivery');
  assert.ok(gatewaySrc.includes('stage: "delivery_status_unknown"'), 'Gateway must report delivery_status_unknown');

  const supportSrc = fs.readFileSync('src/components/SupportView.tsx', 'utf8');
  assert.ok(supportSrc.includes('validateOutboundEmailRecipient'), 'SupportView must reuse centralized email guard');

  const contactSrc = fs.readFileSync('src/pages/ContactPage.tsx', 'utf8');
  assert.ok(contactSrc.includes('validateOutboundEmailRecipient'), 'ContactPage must reuse centralized email guard');

  const adminSrc = fs.readFileSync('admin/src/console/AdminConsole.tsx', 'utf8');
  assert.ok(adminSrc.includes('validateOutboundEmailRecipient'), 'AdminConsole support reply must validate recipient');

  const gateSrc = fs.readFileSync('admin/src/console/AdminAuthGate.tsx', 'utf8');
  assert.ok(!gateSrc.includes('admin@earnflow.in'), 'AdminAuthGate placeholder should not suggest @earnflow.in mailbox');

  const mig20261210 = fs.readFileSync('supabase/migrations/20261210_email_policy_and_delivery_status_hardening.sql', 'utf8');
  assert.ok(mig20261210.includes('enforce_support_ticket_email_policy'));
  assert.ok(mig20261210.includes('enforce_platform_support_email_policy'));
  assert.ok(mig20261210.includes("delivery_stage = 'delivery_status_unknown'") || mig20261210.includes("THEN 'delivery_status_unknown'"));
});

test('15. Password validation & zero-cooldown on non-delivery rejections', () => {
  // Too short & trivial weak passwords rejected without error masking
  assert.equal(validateSignupPassword('short'), 'Password must be at least 8 characters long.');
  assert.ok(validateSignupPassword('12345678'));
  assert.ok(validateSignupPassword('password'));
  assert.ok(validateSignupPassword('aaaaaaaa'));

  // Valid >= 8 char passwords pass
  assert.equal(validateSignupPassword('Nikhil123'), null);
  assert.equal(validateSignupPassword('StrongPassword123!'), null);

  // Per-email cooldown storage does not leak across different emails
  const store = new Map();
  const prevWindow = globalThis.window;
  globalThis.window = {
    localStorage: {
      getItem: (k) => (store.has(k) ? store.get(k) : null),
      setItem: (k, v) => store.set(k, String(v)),
      removeItem: (k) => store.delete(k),
    },
  };
  try {
    setOtpCooldown('signup', 60, 'first.user@gmail.com');
    assert.ok(getRemainingOtpCooldown('signup', 'first.user@gmail.com') > 0);
    assert.equal(getRemainingOtpCooldown('signup', 'second.user@gmail.com'), 0);
    clearOtpCooldown('signup', 'first.user@gmail.com');
    assert.equal(getRemainingOtpCooldown('signup', 'first.user@gmail.com'), 0);
  } finally {
    globalThis.window = prevWindow;
  }

  // Gateway must not force 60s retryAfterSeconds on validation/already_registered errors
  const gatewaySrc = fs.readFileSync('supabase/functions/auth-otp-gateway/index.ts', 'utf8');
  assert.ok(!gatewaySrc.includes('mapped.retryAfterSeconds || 60'), 'Gateway must not default validation errors to 60s cooldown');
  assert.ok(gatewaySrc.includes('isAlreadyRegisteredObfuscated'));
  assert.ok(gatewaySrc.includes('validateSignupPassword'));

  // Migration 20261217 releases cooldown & refunds hourly/IP counters on validation/already_registered failures
  const mig20261217 = fs.readFileSync('supabase/migrations/20261217_fix_otp_validation_cooldown_rollback.sql', 'utf8');
  assert.match(mig20261217, /DELETE FROM public\.security_rate_limits/);
  assert.match(mig20261217, /'validation_error', 'already_registered', 'permanent_auth_error'/);
  assert.match(mig20261217, /REVOKE ALL ON FUNCTION public\.finalize_otp_dispatch_log[\s\S]*FROM PUBLIC, anon, authenticated;/);
});
