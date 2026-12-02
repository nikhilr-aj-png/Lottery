import { waitUntil as vercelWaitUntil } from '@vercel/functions';
import { encryptOutboxPayload, loadEncryptionKeyRing } from './_lib/crypto.ts';
import { createOutboxDatabase } from './_lib/db.ts';
import { runOutboxDispatchBatch } from './_lib/dispatcher.ts';
import { buildGoTrueHookErrorBody, parseAndPlanGoTrueSendEmailHook } from './_lib/gotrue.ts';
import { hashEmailSha256, maskEmailAddress } from './_lib/policy.ts';
import { createGmailSmtpSender, loadGmailSmtpConfig } from './_lib/smtp.ts';
import type { EnqueueOutboxJobInput, OutboxDatabase, SmtpSender } from './_lib/types.ts';
import { verifyStandardWebhookRequest } from './_lib/webhooks.ts';

const DEFAULT_DB_DEADLINE_MS = 2_800;
const DEFAULT_OTP_TTL_SECONDS = 3_600;
const DEFAULT_MAX_ATTEMPTS = 5;

export interface AuthSendEmailDependencies {
  env?: Record<string, string | undefined>;
  db?: OutboxDatabase;
  smtp?: SmtpSender | null;
  smtpFactory?: (env: Record<string, string | undefined>) => SmtpSender | null;
  waitUntil?: (promise: Promise<unknown>) => void;
  nowMs?: () => number;
  dbDeadlineMs?: number;
}

class DbDeadlineError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'DbDeadlineError';
  }
}

async function runWithDeadline<T>(
  operation: (signal: AbortSignal) => Promise<T>,
  deadlineMs: number
): Promise<T> {
  const controller = new AbortController();
  let timer: ReturnType<typeof setTimeout> | undefined;

  const timeoutPromise = new Promise<never>((_, reject) => {
    timer = setTimeout(() => {
      controller.abort();
      reject(new DbDeadlineError(`Outbox enqueue exceeded ${deadlineMs}ms deadline.`));
    }, deadlineMs);
  });

  try {
    return await Promise.race([operation(controller.signal), timeoutPromise]);
  } finally {
    if (timer !== undefined) {
      clearTimeout(timer);
    }
  }
}

function defaultSmtpFactory(env: Record<string, string | undefined>): SmtpSender | null {
  try {
    const config = loadGmailSmtpConfig(env);
    return createGmailSmtpSender(config);
  } catch {
    return null;
  }
}

/**
 * Factory creating the GoTrue v2.199.0 Send Email Hook HTTP handler with injectable
 * runtime dependencies for offline mocked verification.
 */
export function createAuthSendEmailHandler(deps: AuthSendEmailDependencies = {}) {
  return async function handleAuthSendEmail(request: Request): Promise<Response> {
    if (request.method !== 'POST') {
      return Response.json(
        { error: { http_code: 405, message: 'Method not allowed.' } },
        { status: 405 }
      );
    }

    const env = deps.env ?? process.env;
    const nowFn = deps.nowMs ?? (() => Date.now());
    const startedAt = nowFn();
    const hookSecret = env.SEND_EMAIL_HOOK_SECRET || '';

    const rawBody = await request.text();
    const sigCheck = verifyStandardWebhookRequest({
      rawBody,
      headers: request.headers,
      secret: hookSecret,
      nowMs: startedAt,
      toleranceSeconds: 300,
    });

    if (!sigCheck.ok) {
      return Response.json(
        buildGoTrueHookErrorBody(sigCheck.error.status, sigCheck.error.message),
        { status: sigCheck.error.status }
      );
    }

    const planned = parseAndPlanGoTrueSendEmailHook(rawBody, {
      authVerifyBaseUrl: env.AUTH_VERIFY_URL,
    });

    if (!planned.ok) {
      if (planned.kind === 'policy_blocked') {
        console.info('[auth-send-email] policy_blocked', {
          reasonCode: planned.reasonCode,
        });
        return Response.json(buildGoTrueHookErrorBody(403, planned.message), { status: 200 });
      }
      return Response.json(buildGoTrueHookErrorBody(400, planned.message), { status: 400 });
    }

    let keyRing;
    try {
      keyRing = loadEncryptionKeyRing(
        env.OUTBOX_ENCRYPTION_KEYS,
        env.OUTBOX_ENCRYPTION_ACTIVE_KEY_ID
      );
    } catch (err) {
      const code = err instanceof Error ? err.name : 'CRYPTO_CONFIG_ERROR';
      console.error('[auth-send-email] encryption_config_failed', {
        invocationUuid: planned.invocationUuid,
        code,
      });
      return Response.json(
        buildGoTrueHookErrorBody(500, 'Email encryption configuration unavailable.'),
        { status: 500 }
      );
    }

    const expiresAtIso = new Date(nowFn() + DEFAULT_OTP_TTL_SECONDS * 1_000).toISOString();
    let enqueueRows: EnqueueOutboxJobInput[];
    try {
      enqueueRows = planned.jobs.map((job) => {
        const envelope = encryptOutboxPayload(
          job.sensitivePayload,
          {
            invocationUuid: job.invocationUuid,
            recipientRole: job.recipientRole,
            emailActionType: job.emailActionType,
          },
          keyRing
        );

        return {
          invocation_uuid: job.invocationUuid,
          recipient_role: job.recipientRole,
          email_action_type: job.emailActionType,
          recipient_masked: maskEmailAddress(job.recipientEmail),
          recipient_hash: hashEmailSha256(job.recipientEmail),
          recipient_domain: job.recipientDomain,
          encrypted_payload: envelope.encryptedPayload,
          encryption_iv: envelope.encryptionIv,
          encryption_tag: envelope.encryptionTag,
          enc_key_id: envelope.encKeyId,
          max_attempts: DEFAULT_MAX_ATTEMPTS,
          expires_at: expiresAtIso,
        };
      });
    } catch {
      console.error('[auth-send-email] payload_encryption_failed', {
        invocationUuid: planned.invocationUuid,
      });
      return Response.json(
        buildGoTrueHookErrorBody(500, 'Failed to protect email outbox payload.'),
        { status: 500 }
      );
    }

    let db: OutboxDatabase;
    try {
      db = deps.db ?? createOutboxDatabase(env.OUTBOX_DB_URL || '');
    } catch {
      console.error('[auth-send-email] db_config_failed', {
        invocationUuid: planned.invocationUuid,
      });
      return Response.json(
        buildGoTrueHookErrorBody(503, 'Outbox database configuration unavailable.'),
        { status: 503 }
      );
    }

    let enqueueResults;
    try {
      const deadlineMs = deps.dbDeadlineMs ?? DEFAULT_DB_DEADLINE_MS;
      enqueueResults = await runWithDeadline(
        (signal) => db.enqueueJobs(enqueueRows, signal),
        deadlineMs
      );
    } catch (err) {
      const isTimeout = err instanceof DbDeadlineError;
      console.error('[auth-send-email] enqueue_failed', {
        invocationUuid: planned.invocationUuid,
        timeout: isTimeout,
      });
      return Response.json(
        buildGoTrueHookErrorBody(
          503,
          'Authentication email queue is temporarily unavailable. Please try again.'
        ),
        { status: 503 }
      );
    }

    const newlyInsertedCount = enqueueResults.filter((r) => r.inserted).length;
    const waitUntilFn = deps.waitUntil ?? vercelWaitUntil;

    if (newlyInsertedCount > 0) {
      const smtpClient =
        deps.smtp === null
          ? null
          : deps.smtp ?? (deps.smtpFactory ?? defaultSmtpFactory)(env);
      if (smtpClient) {
        const backgroundTask = runOutboxDispatchBatch({
          db,
          smtp: smtpClient,
          keyRing,
          workerId: `hook-fastpath:${planned.invocationUuid.slice(0, 8)}`,
          batchLimit: Math.max(2, newlyInsertedCount),
          leaseSeconds: 60,
          concurrency: 2,
          batchDeadlineMs: 7_000,
          nowMs: nowFn,
        })
          .then((summary) => {
            console.info('[auth-send-email] fastpath_done', {
              invocationUuid: planned.invocationUuid,
              ...summary,
            });
          })
          .catch(() => {
            console.error('[auth-send-email] fastpath_error', {
              invocationUuid: planned.invocationUuid,
            });
          });

        waitUntilFn(backgroundTask);
      }
    }

    console.info('[auth-send-email] enqueued', {
      invocationUuid: planned.invocationUuid,
      actionType: planned.emailActionType,
      jobsPlanned: enqueueRows.length,
      inserted: newlyInsertedCount,
      elapsedMs: nowFn() - startedAt,
    });

    return Response.json({}, { status: 200 });
  };
}

const defaultHandler = createAuthSendEmailHandler();

export default {
  fetch(request: Request): Promise<Response> {
    return defaultHandler(request);
  },
};
