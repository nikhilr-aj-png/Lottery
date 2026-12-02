import { timingSafeEqual } from 'node:crypto';
import { loadEncryptionKeyRing } from './_lib/crypto.ts';
import { createOutboxDatabase } from './_lib/db.ts';
import { runOutboxDispatchBatch } from './_lib/dispatcher.ts';
import { createGmailSmtpSender, loadGmailSmtpConfig } from './_lib/smtp.ts';
import type { OutboxDatabase, SmtpSender } from './_lib/types.ts';

export interface DispatchEndpointDependencies {
  env?: Record<string, string | undefined>;
  db?: OutboxDatabase;
  smtp?: SmtpSender;
  nowMs?: () => number;
}

function constantTimeEquals(a: string, b: string): boolean {
  const bufA = Buffer.from(a, 'utf8');
  const bufB = Buffer.from(b, 'utf8');
  if (bufA.length === 0 || bufA.length !== bufB.length) {
    return false;
  }
  return timingSafeEqual(bufA, bufB);
}

/**
 * Verifies dedicated `x-outbox-dispatch-secret` header against primary and optional
 * previous rotation secret. Rejects secrets supplied via URL query strings.
 */
export function verifyDispatchSecretHeader(
  request: Request,
  env: Record<string, string | undefined>
): { ok: true } | { ok: false; status: 401 | 500; code: string } {
  const primary = String(env.OUTBOX_DISPATCH_SECRET || '').trim();
  const previous = String(env.OUTBOX_DISPATCH_SECRET_PREVIOUS || '').trim();

  if (!primary) {
    return { ok: false, status: 500, code: 'MISSING_DISPATCH_SECRET_CONFIG' };
  }

  try {
    const url = new URL(request.url);
    if (url.searchParams.has('secret') || url.searchParams.has('token')) {
      return { ok: false, status: 401, code: 'QUERY_SECRET_REJECTED' };
    }
  } catch {
    return { ok: false, status: 401, code: 'INVALID_REQUEST_URL' };
  }

  const provided = (request.headers.get('x-outbox-dispatch-secret') || '').trim();
  if (!provided) {
    return { ok: false, status: 401, code: 'MISSING_DISPATCH_SECRET' };
  }

  const matchesPrimary = constantTimeEquals(provided, primary);
  const matchesPrevious = previous.length > 0 && constantTimeEquals(provided, previous);

  if (!matchesPrimary && !matchesPrevious) {
    return { ok: false, status: 401, code: 'INVALID_DISPATCH_SECRET' };
  }

  return { ok: true };
}

/**
 * Factory creating the recovery dispatcher endpoint invoked by `pg_cron`/`pg_net`.
 */
export function createDispatchOutboxHandler(deps: DispatchEndpointDependencies = {}) {
  return async function handleDispatchOutbox(request: Request): Promise<Response> {
    if (request.method !== 'POST') {
      return Response.json({ ok: false, error: 'Method not allowed.' }, { status: 405 });
    }

    const env = deps.env ?? process.env;
    const auth = verifyDispatchSecretHeader(request, env);
    if (!auth.ok) {
      return Response.json({ ok: false, error: auth.code }, { status: auth.status });
    }

    let keyRing;
    let db: OutboxDatabase;
    let smtp: SmtpSender;
    try {
      keyRing = loadEncryptionKeyRing(
        env.OUTBOX_ENCRYPTION_KEYS,
        env.OUTBOX_ENCRYPTION_ACTIVE_KEY_ID
      );
      db = deps.db ?? createOutboxDatabase(env.OUTBOX_DB_URL || '');
      smtp = deps.smtp ?? createGmailSmtpSender(loadGmailSmtpConfig(env));
    } catch {
      return Response.json(
        { ok: false, error: 'DISPATCHER_CONFIGURATION_INCOMPLETE' },
        { status: 500 }
      );
    }

    const nowFn = deps.nowMs ?? (() => Date.now());
    const workerId = `cron-dispatcher:${nowFn().toString(36)}`;

    try {
      const summary = await runOutboxDispatchBatch({
        db,
        smtp,
        keyRing,
        workerId,
        batchLimit: 3,
        leaseSeconds: 60,
        concurrency: 3,
        batchDeadlineMs: 7_000,
        nowMs: nowFn,
      });

      console.info('[dispatch-email-outbox] batch_complete', {
        workerId,
        ...summary,
      });

      return Response.json({ ok: true, summary }, { status: 200 });
    } catch {
      console.error('[dispatch-email-outbox] batch_failed', { workerId });
      return Response.json({ ok: false, error: 'DISPATCH_BATCH_FAILED' }, { status: 500 });
    }
  };
}

const defaultDispatchHandler = createDispatchOutboxHandler();

export default {
  fetch(request: Request): Promise<Response> {
    return defaultDispatchHandler(request);
  },
};
