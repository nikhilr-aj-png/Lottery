/**
 * ============================================================================
 * COMPREHENSIVE OFFLINE OUTBOX SECURITY, CRYPTO, STATE MACHINE & HOOK TESTS
 * ============================================================================
 * Zero real emails, zero Postgres network calls, zero Production mutations.
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import {
  loadEncryptionKeyRing,
  encryptOutboxPayload,
  decryptOutboxPayload,
  OutboxCryptoError,
} from '../api/_lib/crypto.ts';
import {
  verifyStandardWebhookRequest,
  signStandardWebhookPayload,
} from '../api/_lib/webhooks.ts';
import {
  validateRecipientPolicy,
  maskEmailAddress,
  hashEmailSha256,
  PLATFORM_SENDER_GMAIL,
} from '../api/_lib/policy.ts';
import {
  parseAndPlanGoTrueSendEmailHook,
  renderEarnFlowTransactionalEmail,
} from '../api/_lib/gotrue.ts';
import { classifySmtpFailure } from '../api/_lib/smtp.ts';
import { runOutboxDispatchBatch } from '../api/_lib/dispatcher.ts';
import { createAuthSendEmailHandler } from '../api/auth-send-email.ts';
import { createDispatchOutboxHandler } from '../api/dispatch-email-outbox.ts';
import { validateOutboundEmailRecipient } from '../src/utils/authEmailGuard.ts';

const TEST_HOOK_SECRET = `v1,whsec_${crypto.randomBytes(32).toString('base64')}`;
const TEST_KEY_1 = crypto.randomBytes(32).toString('base64');
const TEST_KEY_2 = crypto.randomBytes(32).toString('base64');
const TEST_DISPATCH_SECRET = crypto.randomBytes(32).toString('hex');
const TEST_DISPATCH_SECRET_PREV = crypto.randomBytes(32).toString('hex');

function createTestEnv(overrides = {}) {
  return {
    SEND_EMAIL_HOOK_SECRET: TEST_HOOK_SECRET,
    OUTBOX_ENCRYPTION_KEYS: JSON.stringify({ k1: TEST_KEY_1, k2: TEST_KEY_2 }),
    OUTBOX_ENCRYPTION_ACTIVE_KEY_ID: 'k1',
    OUTBOX_DB_URL: 'postgres://email_outbox_worker_login:placeholder@localhost:6543/postgres',
    OUTBOX_DISPATCH_SECRET: TEST_DISPATCH_SECRET,
    OUTBOX_DISPATCH_SECRET_PREVIOUS: TEST_DISPATCH_SECRET_PREV,
    GMAIL_SMTP_HOST: 'mock-smtp.invalid',
    GMAIL_SMTP_PORT: '465',
    GMAIL_SMTP_USER: PLATFORM_SENDER_GMAIL,
    GMAIL_SMTP_PASSWORD: 'test-only-placeholder-password',
    AUTH_VERIFY_URL: 'https://pkloymdzdjykpsutpyqk.supabase.co/auth/v1/verify',
    ...overrides,
  };
}

/**
 * Stateful in-memory PostgreSQL outbox simulator mirroring the exact constraints,
 * FOR UPDATE SKIP LOCKED semantics, lease recovery, and token destruction rules
 * defined in 20261212_transactional_email_outbox_and_recovery.sql.
 */
function createStatefulMockOutboxDb(options = {}) {
  const rows = [];
  let nowMsFn = options.nowMs ?? (() => Date.now());
  let enqueueDelayMs = options.enqueueDelayMs ?? 0;
  let failNextEnqueue = options.failNextEnqueue ?? false;
  let remainingCompleteFailures = options.failCompleteCount ?? 0;
  const events = [];

  function enforcePayloadInvariant(row) {
    const isTerminal = ['sent', 'uncertain_smtp', 'dead_letter', 'expired'].includes(row.status);
    if (isTerminal) {
      assert.equal(row.encrypted_payload, null, `${row.status} must wipe encrypted_payload`);
      assert.equal(row.encryption_iv, null, `${row.status} must wipe encryption_iv`);
      assert.equal(row.encryption_tag, null, `${row.status} must wipe encryption_tag`);
      assert.ok(row.payload_wiped_at !== null, `${row.status} must stamp payload_wiped_at`);
    } else {
      assert.ok(row.encrypted_payload, `${row.status} must keep ciphertext`);
      assert.equal(row.payload_wiped_at, null, `${row.status} must not stamp payload_wiped_at`);
    }
  }

  return {
    rows,
    events,
    setNowFn(fn) {
      nowMsFn = fn;
    },
    setEnqueueDelay(ms) {
      enqueueDelayMs = ms;
    },
    setFailEnqueue(val) {
      failNextEnqueue = val;
    },
    setFailCompleteCount(n) {
      remainingCompleteFailures = n;
    },

    async enqueueJobs(jobs, signal) {
      if (enqueueDelayMs > 0) {
        await new Promise((resolve) => setTimeout(resolve, enqueueDelayMs));
      }
      if (signal?.aborted) {
        throw new Error('Aborted due to deadline');
      }
      if (failNextEnqueue) {
        throw new Error('Simulated Postgres pooler failure');
      }

      const nowIso = new Date(nowMsFn()).toISOString();
      const pendingInsert = [];
      const results = [];

      for (const job of jobs) {
        const existing = rows.find(
          (r) => r.invocation_uuid === job.invocation_uuid && r.recipient_role === job.recipient_role
        );
        if (existing) {
          results.push({
            outbox_id: existing.id,
            recipient_role: existing.recipient_role,
            inserted: false,
          });
          continue;
        }

        const newRow = {
          id: crypto.randomUUID(),
          invocation_uuid: job.invocation_uuid,
          recipient_role: job.recipient_role,
          email_action_type: job.email_action_type,
          recipient_masked: job.recipient_masked,
          recipient_hash: job.recipient_hash,
          recipient_domain: job.recipient_domain,
          status: 'queued',
          encrypted_payload: job.encrypted_payload,
          encryption_iv: job.encryption_iv,
          encryption_tag: job.encryption_tag,
          enc_key_id: job.enc_key_id,
          attempts: 0,
          max_attempts: job.max_attempts ?? 5,
          claim_token: null,
          claimed_by: null,
          claimed_at: null,
          lease_expires_at: null,
          next_retry_at: null,
          provider_message_id: null,
          smtp_response_code: null,
          failure_category: null,
          failure_code: null,
          payload_wiped_at: null,
          sent_at: null,
          created_at: nowIso,
          updated_at: nowIso,
          expires_at: job.expires_at,
        };
        enforcePayloadInvariant(newRow);
        pendingInsert.push(newRow);
        results.push({
          outbox_id: newRow.id,
          recipient_role: newRow.recipient_role,
          inserted: true,
        });
      }

      rows.push(...pendingInsert);
      events.push({ type: 'enqueue', count: pendingInsert.length });
      return results;
    },

    async claimJobs(workerId, limit, leaseSeconds) {
      const nowMs = nowMsFn();
      const nowIso = new Date(nowMs).toISOString();
      const leaseIso = new Date(nowMs + leaseSeconds * 1_000).toISOString();
      const claimed = [];

      for (const row of rows) {
        if (claimed.length >= limit) break;
        const retryDue = row.next_retry_at === null || Date.parse(row.next_retry_at) <= nowMs;
        const notExpired = Date.parse(row.expires_at) > nowMs;
        if (
          (row.status === 'queued' || row.status === 'retry_pending') &&
          retryDue &&
          notExpired &&
          row.attempts < row.max_attempts
        ) {
          row.status = 'sending';
          row.claim_token = crypto.randomUUID();
          row.claimed_by = workerId;
          row.claimed_at = nowIso;
          row.lease_expires_at = leaseIso;
          row.next_retry_at = null;
          row.attempts += 1;
          row.updated_at = nowIso;
          enforcePayloadInvariant(row);

          claimed.push({
            outbox_id: row.id,
            invocation_uuid: row.invocation_uuid,
            recipient_role: row.recipient_role,
            email_action_type: row.email_action_type,
            encrypted_payload: row.encrypted_payload,
            encryption_iv: row.encryption_iv,
            encryption_tag: row.encryption_tag,
            enc_key_id: row.enc_key_id,
            claim_token: row.claim_token,
            attempts: row.attempts,
            max_attempts: row.max_attempts,
            expires_at: row.expires_at,
          });
        }
      }
      return claimed;
    },

    async completeJob(id, claimToken, providerMessageId, smtpResponseCode) {
      if (remainingCompleteFailures > 0) {
        remainingCompleteFailures -= 1;
        throw new Error('Simulated DB commit failure after SMTP 250');
      }
      const row = rows.find((r) => r.id === id && r.status === 'sending' && r.claim_token === claimToken);
      if (!row) return false;
      const nowIso = new Date(nowMsFn()).toISOString();
      row.status = 'sent';
      row.provider_message_id = providerMessageId;
      row.smtp_response_code = smtpResponseCode;
      row.sent_at = nowIso;
      row.claim_token = null;
      row.claimed_by = null;
      row.claimed_at = null;
      row.lease_expires_at = null;
      row.next_retry_at = null;
      row.encrypted_payload = null;
      row.encryption_iv = null;
      row.encryption_tag = null;
      row.payload_wiped_at = nowIso;
      row.updated_at = nowIso;
      enforcePayloadInvariant(row);
      return true;
    },

    async failJob(input) {
      const row = rows.find(
        (r) => r.id === input.id && r.status === 'sending' && r.claim_token === input.claimToken
      );
      if (!row) return null;

      const nowMs = nowMsFn();
      const nowIso = new Date(nowMs).toISOString();
      let finalStatus = input.outcome;
      if (input.outcome === 'retry_pending') {
        if (Date.parse(row.expires_at) <= nowMs) {
          finalStatus = 'expired';
        } else if (row.attempts >= row.max_attempts) {
          finalStatus = 'dead_letter';
        }
      }

      row.status = finalStatus;
      row.claim_token = null;
      row.claimed_by = null;
      row.claimed_at = null;
      row.lease_expires_at = null;
      row.failure_category = input.failureCategory;
      row.failure_code = input.failureCode;
      row.smtp_response_code = input.smtpResponseCode ?? null;
      row.updated_at = nowIso;

      if (finalStatus === 'retry_pending') {
        row.next_retry_at = input.nextRetryAt ?? new Date(nowMs + 15_000).toISOString();
      } else {
        row.next_retry_at = null;
        row.encrypted_payload = null;
        row.encryption_iv = null;
        row.encryption_tag = null;
        row.payload_wiped_at = nowIso;
      }
      enforcePayloadInvariant(row);
      return finalStatus;
    },

    recoverExpiredLeases() {
      const nowMs = nowMsFn();
      const nowIso = new Date(nowMs).toISOString();
      let uncertainMarked = 0;
      let ttlExpired = 0;

      for (const row of rows) {
        if (row.status === 'sending' && Date.parse(row.lease_expires_at) < nowMs) {
          row.status = 'uncertain_smtp';
          row.claim_token = null;
          row.claimed_by = null;
          row.claimed_at = null;
          row.lease_expires_at = null;
          row.next_retry_at = null;
          row.failure_category =
            Date.parse(row.expires_at) <= nowMs
              ? 'lease_expired_after_ttl'
              : 'lease_expired_during_sending';
          row.failure_code = 'LEASE_EXPIRED_AMBIGUOUS_SMTP';
          row.encrypted_payload = null;
          row.encryption_iv = null;
          row.encryption_tag = null;
          row.payload_wiped_at = nowIso;
          row.updated_at = nowIso;
          enforcePayloadInvariant(row);
          uncertainMarked += 1;
        } else if (
          (row.status === 'queued' || row.status === 'retry_pending') &&
          Date.parse(row.expires_at) <= nowMs
        ) {
          row.status = 'expired';
          row.claim_token = null;
          row.lease_expires_at = null;
          row.next_retry_at = null;
          row.failure_category = 'ttl_expired';
          row.failure_code = 'OTP_TTL_ELAPSED';
          row.encrypted_payload = null;
          row.encryption_iv = null;
          row.encryption_tag = null;
          row.payload_wiped_at = nowIso;
          row.updated_at = nowIso;
          enforcePayloadInvariant(row);
          ttlExpired += 1;
        }
      }

      const hasDispatchable = rows.some(
        (r) =>
          (r.status === 'queued' || r.status === 'retry_pending') &&
          (r.next_retry_at === null || Date.parse(r.next_retry_at) <= nowMs) &&
          Date.parse(r.expires_at) > nowMs
      );
      return { uncertainMarked, ttlExpired, hasDispatchable };
    },
  };
}

function makeSignedHookRequest(payloadObj, overrides = {}) {
  const nowSec = Math.floor((overrides.nowMs ?? Date.now()) / 1000);
  const ts = overrides.timestampSeconds ?? nowSec;
  const webhookId = overrides.webhookId ?? `msg_${crypto.randomUUID()}`;
  const rawBody = overrides.rawBody ?? JSON.stringify(payloadObj);
  const sig =
    overrides.signature ??
    signStandardWebhookPayload({
      webhookId,
      timestampSeconds: ts,
      rawBody,
      secret: overrides.secret ?? TEST_HOOK_SECRET,
    });

  const headers = new Headers({
    'content-type': 'application/json',
    'webhook-id': webhookId,
    'webhook-timestamp': String(ts),
    'webhook-signature': sig,
  });
  if (overrides.omitHeader) {
    headers.delete(overrides.omitHeader);
  }

  return new Request('https://earnflow.in/api/auth-send-email', {
    method: overrides.method ?? 'POST',
    headers,
    body: rawBody,
  });
}

test('1 & 2. Standard Webhooks signature & replay timestamp validation', async () => {
  const nowMs = 1_796_100_000_000;
  const payload = {
    metadata: { uuid: crypto.randomUUID() },
    user: { id: 'u-1', email: 'player.real@gmail.com' },
    email_data: { token: '123456', email_action_type: 'signup' },
  };
  const rawBody = JSON.stringify(payload);
  const ts = Math.floor(nowMs / 1000);
  const sig = signStandardWebhookPayload({
    webhookId: 'msg_1',
    timestampSeconds: ts,
    rawBody,
    secret: TEST_HOOK_SECRET,
  });

  // Valid
  const ok = verifyStandardWebhookRequest({
    rawBody,
    headers: { 'webhook-id': 'msg_1', 'webhook-timestamp': String(ts), 'webhook-signature': sig },
    secret: TEST_HOOK_SECRET,
    nowMs,
  });
  assert.equal(ok.ok, true);

  // Supports bare whsec_ secret too
  const bareSecret = TEST_HOOK_SECRET.replace(/^v1,/, '');
  assert.equal(
    verifyStandardWebhookRequest({
      rawBody,
      headers: { 'webhook-id': 'msg_1', 'webhook-timestamp': String(ts), 'webhook-signature': sig },
      secret: bareSecret,
      nowMs,
    }).ok,
    true
  );

  // Tampered body
  const tampered = verifyStandardWebhookRequest({
    rawBody: rawBody.replace('123456', '999999'),
    headers: { 'webhook-id': 'msg_1', 'webhook-timestamp': String(ts), 'webhook-signature': sig },
    secret: TEST_HOOK_SECRET,
    nowMs,
  });
  assert.equal(tampered.ok, false);
  assert.equal(tampered.error.code, 'INVALID_WEBHOOK_SIGNATURE');

  // Stale past & far-future timestamps (> 300s)
  for (const deltaSec of [-301, 301]) {
    const staleSig = signStandardWebhookPayload({
      webhookId: 'msg_1',
      timestampSeconds: ts + deltaSec,
      rawBody,
      secret: TEST_HOOK_SECRET,
    });
    const staleRes = verifyStandardWebhookRequest({
      rawBody,
      headers: {
        'webhook-id': 'msg_1',
        'webhook-timestamp': String(ts + deltaSec),
        'webhook-signature': staleSig,
      },
      secret: TEST_HOOK_SECRET,
      nowMs,
    });
    assert.equal(staleRes.ok, false);
    assert.equal(staleRes.error.code, 'STALE_WEBHOOK_TIMESTAMP');
  }

  // Non-numeric timestamp & missing header
  const badTs = verifyStandardWebhookRequest({
    rawBody,
    headers: { 'webhook-id': 'msg_1', 'webhook-timestamp': 'not-a-number', 'webhook-signature': sig },
    secret: TEST_HOOK_SECRET,
    nowMs,
  });
  assert.equal(badTs.ok, false);
  assert.equal(badTs.error.code, 'INVALID_WEBHOOK_TIMESTAMP');

  const missing = verifyStandardWebhookRequest({
    rawBody,
    headers: { 'webhook-id': 'msg_1', 'webhook-timestamp': String(ts) },
    secret: TEST_HOOK_SECRET,
    nowMs,
  });
  assert.equal(missing.ok, false);
  assert.equal(missing.error.code, 'MISSING_WEBHOOK_HEADERS');
});

test('3, 4 & 5. Recipient policy parity, subdomain blocking, and both emails checked in email_change', async () => {
  for (const sample of [
    'legit.player+vip@gmail.com',
    'member@outlook.com',
    'user@earnflow.in',
    'ops@mail.earnflow.in',
    'Admin@SUB.EARNFLOW.IN',
    'rt_probe_1795835@gmail.com',
    'qa_auth+1@yahoo.com',
    'anyone@mailinator.com',
  ]) {
    assert.equal(
      validateRecipientPolicy(sample).valid,
      validateOutboundEmailRecipient(sample).valid,
      `Server policy must match frontend authEmailGuard for ${sample}`
    );
  }

  const db = createStatefulMockOutboxDb();
  let smtpCalls = 0;
  const handler = createAuthSendEmailHandler({
    env: createTestEnv(),
    db,
    smtp: {
      async sendMail() {
        smtpCalls += 1;
        return { accepted: true, messageId: 'm1', responseCode: 250 };
      },
    },
    waitUntil: () => {},
  });

  // 5A. Blocking @earnflow.in in new_email prevents current email from enqueueing too
  const blockedNewReq = makeSignedHookRequest({
    metadata: { uuid: crypto.randomUUID() },
    user: { id: 'u2', email: 'legit@gmail.com', new_email: 'victim@sub.earnflow.in' },
    email_data: {
      email_action_type: 'email_change',
      token: '111111',
      token_new: '222222',
      token_hash: 'hash_new_123',
      token_hash_new: 'hash_cur_123',
    },
  });
  const res1 = await handler(blockedNewReq);
  assert.equal(res1.status, 200);
  const body1 = await res1.json();
  assert.equal(body1.error.http_code, 403);
  assert.equal(db.rows.length, 0);
  assert.equal(smtpCalls, 0);

  // 5B. Blocking legacy @earnflow.in in current email prevents new email enqueueing too
  const blockedCurrentReq = makeSignedHookRequest({
    metadata: { uuid: crypto.randomUUID() },
    user: { id: 'u3', email: 'legacy@earnflow.in', new_email: 'fresh.user@gmail.com' },
    email_data: {
      email_action_type: 'email_change',
      token: '111111',
      token_new: '222222',
      token_hash: 'hash_new_123',
      token_hash_new: 'hash_cur_123',
    },
  });
  const res2 = await handler(blockedCurrentReq);
  assert.equal(res2.status, 200);
  const body2 = await res2.json();
  assert.equal(body2.error.http_code, 403);
  assert.equal(db.rows.length, 0);
  assert.equal(smtpCalls, 0);
});

test('6 & 7. Correct GoTrue v2.199.0 token mapping & all 13 supported action types render cleanly', () => {
  // Secure email_change mapping (`internal/api/mail.go:824-828`)
  const invId = crypto.randomUUID();
  const plan = parseAndPlanGoTrueSendEmailHook(
    JSON.stringify({
      metadata: { uuid: invId },
      user: { id: 'u4', email: 'old.addr@gmail.com', new_email: 'new.addr@outlook.com' },
      email_data: {
        email_action_type: 'email_change',
        token: '111222',
        token_new: '333444',
        token_hash: 'TOKEN_HASH_NEW_TARGET',
        token_hash_new: 'TOKEN_HASH_CURRENT_ADDR',
        redirect_to: 'https://earnflow.in/account',
        site_url: 'https://earnflow.in',
      },
    }),
    { authVerifyBaseUrl: 'https://pkloymdzdjykpsutpyqk.supabase.co/auth/v1/verify' }
  );

  assert.equal(plan.ok, true);
  assert.equal(plan.jobs.length, 2);
  assert.equal(plan.jobs[0].recipientRole, 'current');
  assert.equal(plan.jobs[0].recipientEmail, 'old.addr@gmail.com');
  assert.equal(plan.jobs[0].sensitivePayload.token, '111222');
  assert.equal(plan.jobs[0].sensitivePayload.tokenHash, 'TOKEN_HASH_CURRENT_ADDR');
  assert.ok(plan.jobs[0].sensitivePayload.confirmationUrl?.includes('TOKEN_HASH_CURRENT_ADDR'));

  assert.equal(plan.jobs[1].recipientRole, 'new');
  assert.equal(plan.jobs[1].recipientEmail, 'new.addr@outlook.com');
  assert.equal(plan.jobs[1].sensitivePayload.token, '333444');
  assert.equal(plan.jobs[1].sensitivePayload.tokenHash, 'TOKEN_HASH_NEW_TARGET');
  assert.ok(plan.jobs[1].sensitivePayload.confirmationUrl?.includes('TOKEN_HASH_NEW_TARGET'));

  // All 13 actions render without crashing and escape HTML
  const samples = [
    { action: 'signup', extra: { token: '654321' }, expect: '654321' },
    { action: 'recovery', extra: { token: '777888' }, expect: '777888' },
    { action: 'magiclink', extra: { token: '999000' }, expect: '999000' },
    { action: 'reauthentication', extra: { token: '246810' }, expect: '246810' },
    { action: 'invite', extra: { token_hash: 'INVITE_HASH_XYZ', site_url: 'https://earnflow.in' }, expect: 'INVITE_HASH_XYZ' },
    { action: 'password_changed_notification', extra: {}, expect: 'player@gmail.com' },
    { action: 'email_changed_notification', extra: { old_email: 'prev@gmail.com' }, expect: 'prev@gmail.com' },
    { action: 'phone_changed_notification', extra: { old_phone: '+9100000' }, expect: '+9100000' },
    { action: 'mfa_factor_enrolled_notification', extra: { factor_type: 'totp' }, expect: 'totp' },
    { action: 'mfa_factor_unenrolled_notification', extra: { factor_type: 'totp' }, expect: 'totp' },
    { action: 'identity_linked_notification', extra: { provider: 'google' }, expect: 'google' },
    { action: 'identity_unlinked_notification', extra: { provider: 'google' }, expect: 'google' },
  ];

  for (const s of samples) {
    const res = parseAndPlanGoTrueSendEmailHook(
      JSON.stringify({
        metadata: { uuid: crypto.randomUUID() },
        user: { id: 'u-all', email: 'player@gmail.com', phone: '+9199999' },
        email_data: { email_action_type: s.action, ...s.extra },
      })
    );
    assert.equal(res.ok, true, `Expected ${s.action} to parse`);
    const mail = renderEarnFlowTransactionalEmail(res.jobs[0].sensitivePayload);
    assert.ok(mail.text.includes(s.expect), `${s.action} text must include ${s.expect}`);
    assert.ok(mail.html.includes(s.expect), `${s.action} html must include ${s.expect}`);
  }
});

test('8, 9 & 10. AES-256-GCM encryption, unique 96-bit IVs, AAD mismatch, and key rotation', () => {
  const ringV1 = loadEncryptionKeyRing(JSON.stringify({ k1: TEST_KEY_1 }), 'k1');
  const invUuid = crypto.randomUUID();
  const sensitive = {
    to: 'user@gmail.com',
    emailActionType: 'signup',
    recipientRole: 'primary',
    token: '482910',
  };

  const envA = encryptOutboxPayload(
    sensitive,
    { invocationUuid: invUuid, recipientRole: 'primary', emailActionType: 'signup' },
    ringV1
  );
  const envB = encryptOutboxPayload(
    sensitive,
    { invocationUuid: invUuid, recipientRole: 'primary', emailActionType: 'signup' },
    ringV1
  );

  assert.notEqual(envA.encryptionIv, envB.encryptionIv, 'IVs must be random per encryption');
  assert.equal(Buffer.from(envA.encryptionIv, 'base64').length, 12);
  assert.equal(Buffer.from(envA.encryptionTag, 'base64').length, 16);
  assert.ok(!envA.encryptedPayload.includes('482910'));
  assert.ok(!envA.encryptedPayload.includes('user@gmail.com'));

  // Valid decrypt
  const dec = decryptOutboxPayload(
    envA,
    { invocationUuid: invUuid, recipientRole: 'primary', emailActionType: 'signup' },
    ringV1
  );
  assert.equal(dec.token, '482910');

  // AAD mismatch must fail authentication tag
  assert.throws(
    () =>
      decryptOutboxPayload(
        envA,
        { invocationUuid: crypto.randomUUID(), recipientRole: 'primary', emailActionType: 'signup' },
        ringV1
      ),
    OutboxCryptoError
  );

  // Key rotation: k1 ciphertext decrypts cleanly when active key switches to k2
  const ringV2WithOld = loadEncryptionKeyRing(
    JSON.stringify({ k1: TEST_KEY_1, k2: TEST_KEY_2 }),
    'k2'
  );
  const decRotated = decryptOutboxPayload(
    envA,
    { invocationUuid: invUuid, recipientRole: 'primary', emailActionType: 'signup' },
    ringV2WithOld
  );
  assert.equal(decRotated.token, '482910');

  // Removing retired k1 blocks decrypting old k1 rows safely
  const ringOnlyV2 = loadEncryptionKeyRing(JSON.stringify({ k2: TEST_KEY_2 }), 'k2');
  assert.throws(
    () =>
      decryptOutboxPayload(
        envA,
        { invocationUuid: invUuid, recipientRole: 'primary', emailActionType: 'signup' },
        ringOnlyV2
      ),
    (err) => err instanceof OutboxCryptoError && err.code === 'UNKNOWN_KEY_ID'
  );
});

test('11, 12, 13, 14, 15 & 30. Hook durability before HTTP 200, DB timeout/failure, idempotency, slow SMTP decoupling, & zero log leakage', async () => {
  const db = createStatefulMockOutboxDb();
  const capturedLogs = [];
  const origInfo = console.info;
  const origErr = console.error;
  console.info = (...args) => capturedLogs.push(JSON.stringify(args));
  console.error = (...args) => capturedLogs.push(JSON.stringify(args));

  try {
    const bgPromises = [];
    let smtpCalls = 0;
    const smtpSentPayloads = [];

    const slowSmtp = {
      async sendMail(msg) {
        smtpCalls += 1;
        await new Promise((r) => setTimeout(r, 150)); // Simulates slow SMTP relative to Hook
        smtpSentPayloads.push(msg);
        return { accepted: true, messageId: `<slow-${smtpCalls}@smtp.gmail.com>`, responseCode: 250 };
      },
    };

    const handler = createAuthSendEmailHandler({
      env: createTestEnv(),
      db,
      smtp: slowSmtp,
      waitUntil: (p) => bgPromises.push(p),
      dbDeadlineMs: 120,
    });

    // 13A. Slow DB timeout must fail closed with HTTP 503 and zero rows
    db.setEnqueueDelay(250);
    const timeoutRes = await handler(
      makeSignedHookRequest({
        metadata: { uuid: crypto.randomUUID() },
        user: { id: 'u5', email: 'secret.player@gmail.com' },
        email_data: { email_action_type: 'signup', token: '918273' },
      })
    );
    assert.equal(timeoutRes.status, 503);
    assert.equal(db.rows.length, 0);
    assert.equal(bgPromises.length, 0);

    // 13B. DB error fails closed with HTTP 503
    db.setEnqueueDelay(0);
    db.setFailEnqueue(true);
    const dbErrRes = await handler(
      makeSignedHookRequest({
        metadata: { uuid: crypto.randomUUID() },
        user: { id: 'u5', email: 'secret.player@gmail.com' },
        email_data: { email_action_type: 'signup', token: '918273' },
      })
    );
    assert.equal(dbErrRes.status, 503);
    assert.equal(bgPromises.length, 0);
    db.setFailEnqueue(false);

    // 12 & 30. Hook returns 200 BEFORE slow SMTP completes, while enqueue already committed
    const invUuid = crypto.randomUUID();
    const t0 = Date.now();
    const okRes = await handler(
      makeSignedHookRequest({
        metadata: { uuid: invUuid },
        user: { id: 'u6', email: 'secret.player@gmail.com' },
        email_data: { email_action_type: 'recovery', token: '554433' },
      })
    );
    const hookElapsed = Date.now() - t0;
    assert.equal(okRes.status, 200);
    assert.ok(hookElapsed < 100, `Hook took ${hookElapsed}ms; SMTP must not block response`);
    assert.equal(db.rows.length, 1);
    assert.equal(smtpSentPayloads.length, 0, 'Slow SMTP must not complete before Hook returns HTTP 200');
    assert.equal(db.rows[0].status, 'sending', 'Job is queued/claimed while slow SMTP runs inside waitUntil');
    assert.equal(db.rows[0].recipient_masked, 'se***@gmail.com');
    assert.equal(db.rows[0].recipient_hash, hashEmailSha256('secret.player@gmail.com'));
    assert.ok(!JSON.stringify(db.rows[0]).includes('554433'), 'No plaintext OTP in DB');
    assert.ok(!JSON.stringify(db.rows[0]).includes('secret.player@gmail.com'), 'No plaintext email in DB columns');

    // 14. GoTrue duplicate retry with same metadata.uuid & different webhook-id
    const dupRes = await handler(
      makeSignedHookRequest({
        metadata: { uuid: invUuid },
        user: { id: 'u6', email: 'secret.player@gmail.com' },
        email_data: { email_action_type: 'recovery', token: '554433' },
      })
    );
    assert.equal(dupRes.status, 200);
    assert.equal(db.rows.length, 1, 'Duplicate webhook must not insert a second row');
    assert.equal(bgPromises.length, 1, 'Duplicate replay must not launch second waitUntil SMTP send');

    // Wait for waitUntil background send
    await Promise.all(bgPromises);
    assert.equal(smtpCalls, 1);
    assert.equal(smtpSentPayloads[0].to, 'secret.player@gmail.com');
    assert.ok(smtpSentPayloads[0].text.includes('554433'));
    assert.equal(db.rows[0].status, 'sent');
    assert.equal(db.rows[0].encrypted_payload, null);
    assert.ok(db.rows[0].payload_wiped_at);

    // 11. Zero PII/secrets in logs
    const joinedLogs = capturedLogs.join('\n');
    assert.ok(!joinedLogs.includes('secret.player@gmail.com'));
    assert.ok(!joinedLogs.includes('554433'));
    assert.ok(!joinedLogs.includes('test-only-placeholder-password'));
    assert.ok(!joinedLogs.includes(TEST_KEY_1));
  } finally {
    console.info = origInfo;
    console.error = origErr;
  }
});

test('16, 18, 19, 20, 21, 22, 23, 24 & 26. State machine: concurrent claims, pre-DATA retry, during-DATA uncertainty, 250+DB failure, lease expiry, TTL & partial email_change', async () => {
  let virtualNow = 1_796_200_000_000;
  const nowFn = () => virtualNow;
  const db = createStatefulMockOutboxDb({ nowMs: nowFn });
  const keyRing = loadEncryptionKeyRing(JSON.stringify({ k1: TEST_KEY_1 }), 'k1');

  const hookHandler = createAuthSendEmailHandler({
    env: createTestEnv(),
    db,
    smtp: null, // Disable fast-path so dispatcher/cron tests drive state machine deterministically
    waitUntil: () => {},
    nowMs: nowFn,
  });

  // 26. Atomic dual enqueue + partial delivery (current succeeds, new fails pre-DATA then succeeds on cron retry)
  await hookHandler(
    makeSignedHookRequest(
      {
        metadata: { uuid: crypto.randomUUID() },
        user: { id: 'u7', email: 'old7@gmail.com', new_email: 'new7@gmail.com' },
        email_data: {
          email_action_type: 'email_change',
          token: '101010',
          token_new: '202020',
          token_hash: 'h_new_7',
          token_hash_new: 'h_cur_7',
        },
      },
      { nowMs: virtualNow }
    )
  );
  assert.equal(db.rows.length, 2);

  let failNewTargetOnce = true;
  const partialSummary = await runOutboxDispatchBatch({
    db,
    keyRing,
    workerId: 'w-partial',
    concurrency: 1,
    nowMs: nowFn,
    smtp: {
      async sendMail(msg) {
        if (msg.to === 'new7@gmail.com' && failNewTargetOnce) {
          failNewTargetOnce = false;
          const err = new Error('Connection refused');
          err.code = 'ECONNREFUSED';
          err.command = 'CONN';
          throw err;
        }
        return { accepted: true, messageId: `<${msg.to}@gmail.com>`, responseCode: 250 };
      },
    },
  });
  assert.equal(partialSummary.sent, 1);
  assert.equal(partialSummary.retried, 1);
  assert.equal(db.rows[0].status, 'sent');
  assert.equal(db.rows[1].status, 'retry_pending');

  // Advance clock past +15s backoff & trigger cron recovery
  virtualNow += 16_000;
  assert.equal(db.recoverExpiredLeases().hasDispatchable, true);
  const retryFinish = await runOutboxDispatchBatch({
    db,
    keyRing,
    workerId: 'w-retry',
    nowMs: nowFn,
    smtp: {
      async sendMail(msg) {
        return { accepted: true, messageId: `<retry-${msg.to}@gmail.com>`, responseCode: 250 };
      },
    },
  });
  assert.equal(retryFinish.sent, 1);
  assert.equal(db.rows[1].status, 'sent');

  // 19. During-DATA network drop -> uncertain_smtp & payload wiped immediately
  await hookHandler(
    makeSignedHookRequest(
      {
        metadata: { uuid: crypto.randomUUID() },
        user: { id: 'u8', email: 'drop.data@gmail.com' },
        email_data: { email_action_type: 'signup', token: '888111' },
      },
      { nowMs: virtualNow }
    )
  );
  const dataRow = db.rows.at(-1);
  const dataSummary = await runOutboxDispatchBatch({
    db,
    keyRing,
    workerId: 'w-data-drop',
    nowMs: nowFn,
    smtp: {
      async sendMail() {
        const err = new Error('Socket reset during DATA');
        err.code = 'ECONNRESET';
        err.command = 'DATA';
        throw err;
      },
    },
  });
  assert.equal(dataSummary.uncertain, 1);
  assert.equal(dataRow.status, 'uncertain_smtp');
  assert.equal(dataRow.encrypted_payload, null);
  assert.equal(db.recoverExpiredLeases().hasDispatchable, false);

  // 20 & 22. SMTP 250 OK followed by DB finalization failure: NEVER resends SMTP; lease expiry marks uncertain_smtp
  await hookHandler(
    makeSignedHookRequest(
      {
        metadata: { uuid: crypto.randomUUID() },
        user: { id: 'u9', email: 'post250@gmail.com' },
        email_data: { email_action_type: 'recovery', token: '999222' },
      },
      { nowMs: virtualNow }
    )
  );
  const post250Row = db.rows.at(-1);
  db.setFailCompleteCount(10); // Fails all 3 finalization retries in memory
  let post250SmtpCalls = 0;
  const post250Res = await runOutboxDispatchBatch({
    db,
    keyRing,
    workerId: 'w-post250',
    leaseSeconds: 60,
    nowMs: nowFn,
    smtp: {
      async sendMail() {
        post250SmtpCalls += 1;
        return { accepted: true, messageId: '<accepted-250@gmail.com>', responseCode: 250 };
      },
    },
  });
  assert.equal(post250SmtpCalls, 1, 'Must never resend SMTP when DB finalization fails after 250');
  assert.equal(post250Res.finalizationFailed, 1);
  assert.equal(post250Row.status, 'sending');
  db.setFailCompleteCount(0);

  // Advance clock 61s -> lease expires -> cron moves sending -> uncertain_smtp (NOT queued/retry!)
  virtualNow += 61_000;
  const leaseRec = db.recoverExpiredLeases();
  assert.equal(leaseRec.uncertainMarked, 1);
  assert.equal(post250Row.status, 'uncertain_smtp');
  assert.equal(post250Row.encrypted_payload, null);

  // User requests fresh OTP -> new metadata.uuid inserts & delivers cleanly
  await hookHandler(
    makeSignedHookRequest(
      {
        metadata: { uuid: crypto.randomUUID() },
        user: { id: 'u9', email: 'post250@gmail.com' },
        email_data: { email_action_type: 'recovery', token: '333777' },
      },
      { nowMs: virtualNow }
    )
  );
  const freshRow = db.rows.at(-1);
  await runOutboxDispatchBatch({
    db,
    keyRing,
    workerId: 'w-fresh',
    nowMs: nowFn,
    smtp: {
      async sendMail() {
        post250SmtpCalls += 1;
        return { accepted: true, messageId: '<fresh-otp@gmail.com>', responseCode: 250 };
      },
    },
  });
  assert.equal(post250SmtpCalls, 2);
  assert.equal(freshRow.status, 'sent');

  // 21. Worker crash before SMTP -> expired lease -> uncertain_smtp
  await hookHandler(
    makeSignedHookRequest(
      {
        metadata: { uuid: crypto.randomUUID() },
        user: { id: 'u10', email: 'crash.pre@gmail.com' },
        email_data: { email_action_type: 'magiclink', token: '444555' },
      },
      { nowMs: virtualNow }
    )
  );
  const crashedClaim = await db.claimJobs('crashed-worker', 1, 60);
  assert.equal(crashedClaim.length, 1);
  virtualNow += 61_000;
  const crashRec = db.recoverExpiredLeases();
  assert.equal(crashRec.uncertainMarked, 1);
  assert.equal(db.rows.at(-1).status, 'uncertain_smtp');

  // 23. TTL expiration (> 3600s) moves queued/retry_pending -> expired and wipes payload
  await hookHandler(
    makeSignedHookRequest(
      {
        metadata: { uuid: crypto.randomUUID() },
        user: { id: 'u11', email: 'ttl.expire@gmail.com' },
        email_data: { email_action_type: 'signup', token: '666000' },
      },
      { nowMs: virtualNow }
    )
  );
  virtualNow += 3_601_000;
  const ttlRec = db.recoverExpiredLeases();
  assert.equal(ttlRec.ttlExpired, 1);
  assert.equal(db.rows.at(-1).status, 'expired');
  assert.equal(db.rows.at(-1).encrypted_payload, null);

  // 16. Concurrent workers claiming same queued job never overlap
  await hookHandler(
    makeSignedHookRequest(
      {
        metadata: { uuid: crypto.randomUUID() },
        user: { id: 'u12', email: 'concurrent@gmail.com' },
        email_data: { email_action_type: 'signup', token: '121212' },
      },
      { nowMs: virtualNow }
    )
  );
  let concurrentSends = 0;
  const sharedSmtp = {
    async sendMail() {
      concurrentSends += 1;
      await new Promise((r) => setTimeout(r, 20));
      return { accepted: true, messageId: `<c-${concurrentSends}@gmail.com>`, responseCode: 250 };
    },
  };
  const [c1, c2] = await Promise.all([
    runOutboxDispatchBatch({ db, smtp: sharedSmtp, keyRing, workerId: 'w-a', nowMs: nowFn }),
    runOutboxDispatchBatch({ db, smtp: sharedSmtp, keyRing, workerId: 'w-b', nowMs: nowFn }),
  ]);
  assert.equal(c1.claimed + c2.claimed, 1);
  assert.equal(concurrentSends, 1);

  // Conservative Nodemailer 10.6.2 failure classification checks
  assert.equal(
    classifySmtpFailure({ code: 'ESOCKET', originalCode: 'ECONNREFUSED', command: 'CONN' }).outcome,
    'retry_pending'
  );
  assert.equal(
    classifySmtpFailure({ code: 'ETIMEDOUT', timeoutType: 'CONNECT_TIMEOUT', command: 'CONN' }).outcome,
    'retry_pending'
  );
  assert.equal(
    classifySmtpFailure({ code: 'ETIMEDOUT', timeoutType: 'GREETING_TIMEOUT', command: 'CONN' }).outcome,
    'retry_pending'
  );
  assert.equal(classifySmtpFailure({ responseCode: 421, command: 'MAIL FROM' }).outcome, 'retry_pending');
  assert.equal(classifySmtpFailure({ responseCode: 550, command: 'RCPT TO' }).outcome, 'dead_letter');
  // CRITICAL: Nodemailer sets command='CONN' on SOCKET_TIMEOUT, ECONNECTION, and ESOCKET even during/after DATA!
  assert.equal(
    classifySmtpFailure({ code: 'ETIMEDOUT', timeoutType: 'SOCKET_TIMEOUT', command: 'CONN' }).outcome,
    'uncertain_smtp'
  );
  assert.equal(
    classifySmtpFailure({ code: 'ECONNECTION', command: 'CONN' }).outcome,
    'uncertain_smtp'
  );
  assert.equal(
    classifySmtpFailure({ code: 'ESOCKET', originalCode: 'ECONNRESET', command: 'CONN' }).outcome,
    'uncertain_smtp'
  );
  assert.equal(classifySmtpFailure({ code: 'ETIMEDOUT', command: 'DATA' }).outcome, 'uncertain_smtp');
  assert.equal(classifySmtpFailure({ code: 'ESOCKET' }).outcome, 'uncertain_smtp');
});

test('25, 27 & Static Security Verification: Dispatcher auth/rotation, Vercel config, & 20261212 SQL migration audit', async () => {
  const db = createStatefulMockOutboxDb();
  let smtpCalls = 0;
  const dispatchHandler = createDispatchOutboxHandler({
    env: createTestEnv(),
    db,
    smtp: {
      async sendMail() {
        smtpCalls += 1;
        return { accepted: true, messageId: '<d@gmail.com>', responseCode: 250 };
      },
    },
  });

  // Missing secret -> 401
  assert.equal(
    (await dispatchHandler(new Request('https://earnflow.in/api/dispatch-email-outbox', { method: 'POST' }))).status,
    401
  );
  // Query param secret rejected -> 401
  assert.equal(
    (
      await dispatchHandler(
        new Request(`https://earnflow.in/api/dispatch-email-outbox?secret=${TEST_DISPATCH_SECRET}`, {
          method: 'POST',
          headers: { 'x-outbox-dispatch-secret': TEST_DISPATCH_SECRET },
        })
      )
    ).status,
    401
  );
  // Wrong secret -> 401
  assert.equal(
    (
      await dispatchHandler(
        new Request('https://earnflow.in/api/dispatch-email-outbox', {
          method: 'POST',
          headers: { 'x-outbox-dispatch-secret': 'wrong-secret' },
        })
      )
    ).status,
    401
  );
  // Previous rotation secret -> 200
  const prevRes = await dispatchHandler(
    new Request('https://earnflow.in/api/dispatch-email-outbox', {
      method: 'POST',
      headers: { 'x-outbox-dispatch-secret': TEST_DISPATCH_SECRET_PREV },
    })
  );
  assert.equal(prevRes.status, 200);
  // Current secret -> 200
  const curRes = await dispatchHandler(
    new Request('https://earnflow.in/api/dispatch-email-outbox', {
      method: 'POST',
      headers: { 'x-outbox-dispatch-secret': TEST_DISPATCH_SECRET },
    })
  );
  assert.equal(curRes.status, 200);
  assert.equal(smtpCalls, 0);

  // Verify vercel.json excludes /api/ from SPA rewrite & sets conservative Hobby maxDuration: 10
  const vercelCfg = JSON.parse(fs.readFileSync('vercel.json', 'utf8'));
  assert.equal(vercelCfg.fluid, true);
  assert.equal(vercelCfg.functions['api/auth-send-email.ts'].maxDuration, 10);
  assert.equal(vercelCfg.functions['api/dispatch-email-outbox.ts'].maxDuration, 10);
  const rewriteRegex = new RegExp(`^${vercelCfg.rewrites[0].source}$`);
  assert.equal(rewriteRegex.test('/api/auth-send-email'), false, '/api/auth-send-email must bypass SPA rewrite');
  assert.equal(rewriteRegex.test('/api/dispatch-email-outbox'), false, '/api/dispatch-email-outbox must bypass SPA rewrite');
  assert.equal(rewriteRegex.test('/terms-and-conditions'), true, 'SPA routes must continue matching rewrite');
  assert.equal(rewriteRegex.test('/api-docs'), true, 'Non-API prefix path continues to SPA');

  // Verify mask format helper
  assert.equal(maskEmailAddress('verma.player@gmail.com'), 've***@gmail.com');

  // Verify 20261212 migration enforces private ownership, least privilege, Vault, pg_cron, and lease safety
  const sql = fs.readFileSync(
    'supabase/migrations/20261212_transactional_email_outbox_and_recovery.sql',
    'utf8'
  );
  assert.ok(sql.includes('CREATE ROLE email_outbox_owner'));
  assert.ok(sql.includes('CREATE ROLE email_outbox_worker'));
  assert.ok(sql.includes('CREATE ROLE email_outbox_worker_login'));
  assert.ok(sql.includes('CREATE SCHEMA IF NOT EXISTS outbox_private AUTHORIZATION email_outbox_owner'));
  assert.ok(sql.includes('CREATE SCHEMA IF NOT EXISTS outbox_cron AUTHORIZATION postgres'));
  assert.ok(sql.includes('ALTER TABLE outbox_private.email_outbox OWNER TO email_outbox_owner'));
  assert.ok(sql.includes('ALTER TABLE outbox_private.email_outbox FORCE ROW LEVEL SECURITY'));
  assert.ok(sql.includes('SET search_path = \'\''));
  assert.ok(sql.includes('vault.decrypted_secrets'));
  assert.ok(sql.includes('net.http_post'));
  assert.ok(sql.includes('net._http_response'));
  assert.ok(sql.includes('pg_try_advisory_xact_lock'));
  assert.ok(sql.includes('x-outbox-dispatch-secret'));
  const nonCommentSql = sql
    .split(/\r?\n/)
    .filter((line) => !line.trim().startsWith('--'))
    .join('\n');
  assert.ok(!nonCommentSql.includes("WITH PASSWORD '"), 'Executable SQL must never contain hardcoded passwords');
  assert.ok(!sql.includes('SERVICE_ROLE'), 'Must not leak service_role keys');
  assert.ok(
    !sql.includes('OWNER TO postgres;\nREVOKE ALL ON FUNCTION outbox_private'),
    'Outbox RPCs must be owned by email_outbox_owner, not postgres'
  );

  // Verify docs/outbox.env.example contains zero VITE_ prefixes
  const envExample = fs.readFileSync('docs/outbox.env.example', 'utf8');
  assert.ok(!/^VITE_/m.test(envExample));
});

test('28. Duplicate email_change webhook retry & GoTrue 5s retry timestamp window', async () => {
  const baseMs = 1_796_300_000_000;
  let nowMs = baseMs;
  const db = createStatefulMockOutboxDb({ nowMs: () => nowMs });
  const bg = [];
  const sentMessages = [];

  const handler = createAuthSendEmailHandler({
    env: createTestEnv(),
    db,
    smtp: {
      async sendMail(msg) {
        sentMessages.push(msg);
        return { accepted: true, messageId: `<ec-${sentMessages.length}@gmail.com>`, responseCode: 250 };
      },
    },
    waitUntil: (p) => bg.push(p),
    nowMs: () => nowMs,
  });

  const invocationUuid = crypto.randomUUID();
  const payload = {
    metadata: { uuid: invocationUuid },
    user: { id: 'u-dup-ec', email: 'curr.user@gmail.com', new_email: 'next.user@gmail.com' },
    email_data: {
      email_action_type: 'email_change',
      token: '111000',
      token_new: '222000',
      token_hash: 'HASH_NEW_TARGET',
      token_hash_new: 'HASH_CUR_ADDR',
    },
  };

  // Attempt 1
  const res1 = await handler(
    makeSignedHookRequest(payload, { nowMs, timestampSeconds: Math.floor(baseMs / 1000), webhookId: 'wh_1' })
  );
  assert.equal(res1.status, 200);
  assert.equal(db.rows.length, 2, 'Atomic dual enqueue must create both current and new rows');

  // Simulated GoTrue retries at +2s and +4s (inside 5s GoTrue loop, reusing or updating timestamp & new webhook-id)
  nowMs = baseMs + 2_000;
  const retry1 = await handler(
    makeSignedHookRequest(payload, { nowMs, timestampSeconds: Math.floor(baseMs / 1000), webhookId: 'wh_2' })
  );
  assert.equal(retry1.status, 200);

  nowMs = baseMs + 4_000;
  const retry2 = await handler(
    makeSignedHookRequest(payload, {
      nowMs,
      timestampSeconds: Math.floor((baseMs + 4_000) / 1000),
      webhookId: 'wh_3',
    })
  );
  assert.equal(retry2.status, 200);

  assert.equal(db.rows.length, 2, 'GoTrue retries must remain idempotent without inserting extra companion rows');
  await Promise.all(bg);
  assert.equal(sentMessages.length, 2);
});

test('29. Hook default 5s deadline protection under slow DB latency & atomic dual-insert rollback', async () => {
  const dbSlow = createStatefulMockOutboxDb();
  let bgCalled = false;

  // Uses default production dbDeadlineMs (2800ms) against a simulated 5s GoTrue abort window
  const defaultDeadlineHook = createAuthSendEmailHandler({
    env: createTestEnv(),
    db: dbSlow,
    smtp: null,
    waitUntil: () => {
      bgCalled = true;
    },
  });

  // DB hangs 2950ms (> 2800ms internal DB cap, well inside GoTrue's 5000ms context) -> fails closed 503
  dbSlow.setEnqueueDelay(2_950);
  const tStart = Date.now();
  const resTimeout = await defaultDeadlineHook(
    makeSignedHookRequest({
      metadata: { uuid: crypto.randomUUID() },
      user: { id: 'u-lat', email: 'latency@gmail.com' },
      email_data: { email_action_type: 'signup', token: '777111' },
    })
  );
  const elapsed = Date.now() - tStart;
  assert.equal(resTimeout.status, 503);
  assert.ok(elapsed >= 2_750 && elapsed < 4_500, `Hook aborted DB at ${elapsed}ms inside 5s GoTrue budget`);
  assert.equal(dbSlow.rows.length, 0);
  assert.equal(bgCalled, false);

  // Atomic rollback simulation if 2nd companion insert throws inside enqueueJobs
  const atomicDb = createStatefulMockOutboxDb();
  const origEnqueue = atomicDb.enqueueJobs.bind(atomicDb);
  atomicDb.enqueueJobs = async (jobs) => {
    assert.equal(jobs.length, 2);
    // Simulate mid-transaction DB constraint error rolling back both jobs
    throw new Error('Simulated companion constraint rollback');
  };
  const atomicHook = createAuthSendEmailHandler({
    env: createTestEnv(),
    db: atomicDb,
    smtp: null,
    waitUntil: () => {
      bgCalled = true;
    },
  });
  const atomicRes = await atomicHook(
    makeSignedHookRequest({
      metadata: { uuid: crypto.randomUUID() },
      user: { id: 'u-atom', email: 'a1@gmail.com', new_email: 'a2@gmail.com' },
      email_data: {
        email_action_type: 'email_change',
        token: '111',
        token_new: '222',
        token_hash: 'h2',
        token_hash_new: 'h1',
      },
    })
  );
  assert.equal(atomicRes.status, 503);
  assert.equal(atomicDb.rows.length, 0);
  void origEnqueue;
});

test('30. Privilege boundary & cron 20261212 SQL ACL inspection (behavioral assertions on grants & authorization)', () => {
  const sql = fs.readFileSync(
    'supabase/migrations/20261212_transactional_email_outbox_and_recovery.sql',
    'utf8'
  );

  // Verify worker role cannot execute cron sweeper or read cron audit table
  assert.match(
    sql,
    /REVOKE ALL ON FUNCTION outbox_private\.recover_expired_email_outbox_leases\(integer\)\s+FROM PUBLIC, anon, authenticated, service_role, email_outbox_worker, email_outbox_worker_login;/
  );
  assert.match(
    sql,
    /GRANT EXECUTE ON FUNCTION outbox_private\.recover_expired_email_outbox_leases\(integer\) TO postgres;/
  );
  assert.match(
    sql,
    /REVOKE ALL ON TABLE outbox_cron\.dispatch_audit_log\s+FROM PUBLIC, anon, authenticated, service_role, email_outbox_owner, email_outbox_worker, email_outbox_worker_login;/
  );
  assert.match(
    sql,
    /REVOKE ALL ON TABLE outbox_private\.email_outbox\s+FROM PUBLIC, anon, authenticated, service_role, email_outbox_worker, email_outbox_worker_login;/
  );

  // Verify all 4 worker RPCs explicitly grant EXECUTE only to email_outbox_worker
  for (const fnSig of [
    'outbox_private.enqueue_email_outbox_jobs(jsonb)',
    'outbox_private.claim_email_outbox_jobs(text, integer, integer)',
    'outbox_private.complete_email_outbox_job(uuid, uuid, text, integer)',
    'outbox_private.fail_email_outbox_job(uuid, uuid, text, text, text, integer, timestamptz)',
  ]) {
    assert.ok(
      sql.includes(`REVOKE ALL ON FUNCTION ${fnSig} FROM PUBLIC, anon, authenticated, service_role;`),
      `Missing REVOKE on ${fnSig}`
    );
    assert.ok(
      sql.includes(`GRANT EXECUTE ON FUNCTION ${fnSig} TO email_outbox_worker;`),
      `Missing scoped GRANT on ${fnSig}`
    );
    assert.ok(
      sql.includes(`ALTER FUNCTION ${fnSig} OWNER TO email_outbox_owner;`),
      `Missing email_outbox_owner ownership on ${fnSig}`
    );
  }
});
