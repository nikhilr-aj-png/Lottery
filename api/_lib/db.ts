import { Pool } from 'pg';
import { attachDatabasePool } from '@vercel/functions';
import type {
  ClaimedOutboxJob,
  EnqueueOutboxJobInput,
  EnqueueOutboxJobResult,
  FailOutboxJobInput,
  OutboxDatabase,
} from './types.ts';

let sharedPool: Pool | null = null;
let sharedPoolUrl = '';

/**
 * Creates or reuses a tightly bounded Postgres pool targeting the Supavisor
 * transaction pooler with the least-privilege `email_outbox_worker_login` role.
 */
export function getOutboxPool(connectionString: string): Pool {
  const cleanUrl = String(connectionString || '').trim();
  if (!cleanUrl) {
    throw new Error('OUTBOX_DB_URL is not configured.');
  }

  if (sharedPool && sharedPoolUrl === cleanUrl) {
    return sharedPool;
  }

  const pool = new Pool({
    connectionString: cleanUrl,
    max: 1,
    idleTimeoutMillis: 15_000,
    connectionTimeoutMillis: 1_800,
    query_timeout: 1_500,
    ssl: {
      rejectUnauthorized: true,
    },
  });

  attachDatabasePool(pool);
  sharedPool = pool;
  sharedPoolUrl = cleanUrl;
  return pool;
}

/**
 * Builds the scoped RPC database client that calls ONLY `outbox_private.*` RPCs.
 */
export function createOutboxDatabase(connectionString: string): OutboxDatabase {
  const pool = getOutboxPool(connectionString);

  return {
    async enqueueJobs(
      jobs: EnqueueOutboxJobInput[],
      signal?: AbortSignal
    ): Promise<EnqueueOutboxJobResult[]> {
      if (signal?.aborted) {
        throw new Error('Enqueue aborted before database acquisition.');
      }

      const client = await pool.connect();
      const abortListener = () => {
        // Note: pg does not safely abort in-flight TLS sockets cleanly mid-handshake;
        // statement_timeout inside the transaction bounds query execution.
      };
      signal?.addEventListener('abort', abortListener, { once: true });

      try {
        await client.query('BEGIN');
        await client.query("SET LOCAL statement_timeout = '1500ms'");
        const res = await client.query<{
          outbox_id: string;
          recipient_role: EnqueueOutboxJobResult['recipient_role'];
          inserted: boolean;
        }>('SELECT outbox_id, recipient_role, inserted FROM outbox_private.enqueue_email_outbox_jobs($1::jsonb)', [
          JSON.stringify(jobs),
        ]);
        await client.query('COMMIT');
        return res.rows;
      } catch (err) {
        try {
          await client.query('ROLLBACK');
        } catch {
          // Ignore rollback failure on dead socket
        }
        throw err;
      } finally {
        signal?.removeEventListener('abort', abortListener);
        client.release();
      }
    },

    async claimJobs(workerId: string, limit: number, leaseSeconds: number): Promise<ClaimedOutboxJob[]> {
      const res = await pool.query<ClaimedOutboxJob>(
        'SELECT outbox_id, invocation_uuid, recipient_role, email_action_type, encrypted_payload, encryption_iv, encryption_tag, enc_key_id, claim_token, attempts, max_attempts, expires_at::text FROM outbox_private.claim_email_outbox_jobs($1::text, $2::integer, $3::integer)',
        [workerId, limit, leaseSeconds]
      );
      return res.rows;
    },

    async completeJob(
      id: string,
      claimToken: string,
      providerMessageId: string | null,
      smtpResponseCode: number
    ): Promise<boolean> {
      const res = await pool.query<{ completed: boolean }>(
        'SELECT outbox_private.complete_email_outbox_job($1::uuid, $2::uuid, $3::text, $4::integer) AS completed',
        [id, claimToken, providerMessageId, smtpResponseCode]
      );
      return Boolean(res.rows[0]?.completed);
    },

    async failJob(input: FailOutboxJobInput): Promise<string | null> {
      const res = await pool.query<{ outcome: string | null }>(
        'SELECT outbox_private.fail_email_outbox_job($1::uuid, $2::uuid, $3::text, $4::text, $5::text, $6::integer, $7::timestamptz) AS outcome',
        [
          input.id,
          input.claimToken,
          input.outcome,
          input.failureCategory,
          input.failureCode,
          input.smtpResponseCode ?? null,
          input.nextRetryAt ?? null,
        ]
      );
      return res.rows[0]?.outcome ?? null;
    },
  };
}
