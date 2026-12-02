import { decryptOutboxPayload, OutboxCryptoError, type EncryptionKeyRing } from './crypto.ts';
import { renderEarnFlowTransactionalEmail } from './gotrue.ts';
import { classifySmtpFailure } from './smtp.ts';
import type { ClaimedOutboxJob, OutboxDatabase, SmtpSender } from './types.ts';

const RETRY_BACKOFF_SECONDS = [15, 45, 120, 300];
const DEFAULT_BATCH_LIMIT = 3;
const DEFAULT_LEASE_SECONDS = 60;
const DEFAULT_CONCURRENCY = 3;
const DEFAULT_BATCH_DEADLINE_MS = 7_000;

export interface DispatchSummary {
  claimed: number;
  sent: number;
  retried: number;
  uncertain: number;
  deadLettered: number;
  expired: number;
  finalizationFailed: number;
  stoppedByDeadline: boolean;
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/**
 * Retries Postgres completion after SMTP 250 OK without ever re-invoking SMTP.
 */
async function persistCompletionWithRetry(
  db: OutboxDatabase,
  jobId: string,
  claimToken: string,
  messageId: string | null,
  responseCode: number
): Promise<boolean> {
  const retryDelaysMs = [100, 300, 800];

  for (let i = 0; i <= retryDelaysMs.length; i += 1) {
    try {
      return await db.completeJob(jobId, claimToken, messageId, responseCode);
    } catch {
      if (i < retryDelaysMs.length) {
        await sleep(retryDelaysMs[i]);
      }
    }
  }
  return false;
}

function computeNextRetryIso(attempts: number, nowMs: number): string {
  const idx = Math.min(Math.max(attempts - 1, 0), RETRY_BACKOFF_SECONDS.length - 1);
  return new Date(nowMs + RETRY_BACKOFF_SECONDS[idx] * 1_000).toISOString();
}

async function processClaimedJob(params: {
  job: ClaimedOutboxJob;
  db: OutboxDatabase;
  smtp: SmtpSender;
  keyRing: EncryptionKeyRing;
  summary: DispatchSummary;
  nowMs: () => number;
}): Promise<void> {
  const { job, db, smtp, keyRing, summary, nowMs } = params;

  if (Date.parse(job.expires_at) <= nowMs()) {
    await db.failJob({
      id: job.outbox_id,
      claimToken: job.claim_token,
      outcome: 'expired',
      failureCategory: 'ttl_expired',
      failureCode: 'OTP_TTL_ELAPSED',
    });
    summary.expired += 1;
    return;
  }

  let decryptedPayload;
  try {
    decryptedPayload = decryptOutboxPayload(
      {
        encryptedPayload: job.encrypted_payload,
        encryptionIv: job.encryption_iv,
        encryptionTag: job.encryption_tag,
        encKeyId: job.enc_key_id,
      },
      {
        invocationUuid: job.invocation_uuid,
        recipientRole: job.recipient_role,
        emailActionType: job.email_action_type,
      },
      keyRing
    );
  } catch (err) {
    const code = err instanceof OutboxCryptoError ? err.code : 'DECRYPT_ERROR';
    await db.failJob({
      id: job.outbox_id,
      claimToken: job.claim_token,
      outcome: 'dead_letter',
      failureCategory: 'crypto_or_payload_error',
      failureCode: code,
    });
    summary.deadLettered += 1;
    return;
  }

  const renderedEmail = renderEarnFlowTransactionalEmail(decryptedPayload);

  try {
    const smtpRes = await smtp.sendMail(renderedEmail);
    const saved = await persistCompletionWithRetry(
      db,
      job.outbox_id,
      job.claim_token,
      smtpRes.messageId,
      smtpRes.responseCode
    );
    if (saved) {
      summary.sent += 1;
    } else {
      // SMTP 250 OK already occurred; do NOT re-call SMTP or downgrade to retry_pending.
      // Lease expiry will conservatively resolve the row to uncertain_smtp.
      summary.finalizationFailed += 1;
    }
  } catch (smtpErr) {
    const classified = classifySmtpFailure(smtpErr);

    if (classified.outcome === 'retry_pending') {
      const nextRetryAt = computeNextRetryIso(job.attempts, nowMs());
      const finalStatus = await db.failJob({
        id: job.outbox_id,
        claimToken: job.claim_token,
        outcome: 'retry_pending',
        failureCategory: classified.category,
        failureCode: classified.code,
        smtpResponseCode: classified.smtpResponseCode,
        nextRetryAt,
      });
      if (finalStatus === 'dead_letter') {
        summary.deadLettered += 1;
      } else if (finalStatus === 'expired') {
        summary.expired += 1;
      } else {
        summary.retried += 1;
      }
      return;
    }

    await db.failJob({
      id: job.outbox_id,
      claimToken: job.claim_token,
      outcome: classified.outcome,
      failureCategory: classified.category,
      failureCode: classified.code,
      smtpResponseCode: classified.smtpResponseCode,
    });

    if (classified.outcome === 'uncertain_smtp') {
      summary.uncertain += 1;
    } else {
      summary.deadLettered += 1;
    }
  }
}

/**
 * Claims and dispatches a bounded batch of due email outbox jobs with concurrency control
 * and strict wall-clock cutoffs aligned below the 25s Vercel maxDuration & 60s DB lease.
 */
export async function runOutboxDispatchBatch(params: {
  db: OutboxDatabase;
  smtp: SmtpSender;
  keyRing: EncryptionKeyRing;
  workerId: string;
  batchLimit?: number;
  leaseSeconds?: number;
  concurrency?: number;
  batchDeadlineMs?: number;
  nowMs?: () => number;
}): Promise<DispatchSummary> {
  const nowFn = params.nowMs ?? (() => Date.now());
  const startedAt = nowFn();
  const deadlineAt = startedAt + (params.batchDeadlineMs ?? DEFAULT_BATCH_DEADLINE_MS);
  const limit = params.batchLimit ?? DEFAULT_BATCH_LIMIT;
  const leaseSeconds = params.leaseSeconds ?? DEFAULT_LEASE_SECONDS;
  const concurrency = Math.max(1, params.concurrency ?? DEFAULT_CONCURRENCY);

  const jobs = await params.db.claimJobs(params.workerId, limit, leaseSeconds);
  const summary: DispatchSummary = {
    claimed: jobs.length,
    sent: 0,
    retried: 0,
    uncertain: 0,
    deadLettered: 0,
    expired: 0,
    finalizationFailed: 0,
    stoppedByDeadline: false,
  };

  if (jobs.length === 0) {
    return summary;
  }

  let cursor = 0;

  async function workerLoop(): Promise<void> {
    while (true) {
      if (nowFn() >= deadlineAt) {
        summary.stoppedByDeadline = true;
        return;
      }
      const index = cursor;
      cursor += 1;
      if (index >= jobs.length) {
        return;
      }
      await processClaimedJob({
        job: jobs[index],
        db: params.db,
        smtp: params.smtp,
        keyRing: params.keyRing,
        summary,
        nowMs: nowFn,
      });
    }
  }

  const workers = Array.from({ length: Math.min(concurrency, jobs.length) }, () => workerLoop());
  await Promise.all(workers);

  return summary;
}
