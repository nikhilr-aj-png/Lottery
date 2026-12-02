import { createHmac, timingSafeEqual } from 'node:crypto';

export interface WebhookVerificationErrorInfo {
  status: 401 | 500;
  code: string;
  message: string;
}

export interface WebhookVerificationResult {
  ok: true;
  webhookId: string;
  timestampSeconds: number;
}

export interface WebhookVerificationFailure {
  ok: false;
  error: WebhookVerificationErrorInfo;
}

export type WebhookCheckOutput = WebhookVerificationResult | WebhookVerificationFailure;

/**
 * Extracts raw HMAC secret bytes from a Standard Webhooks / Supabase Auth hook secret
 * (`v1,whsec_<base64>`, `whsec_<base64>`, or bare base64/UTF-8).
 */
export function decodeStandardWebhookSecret(rawSecret: string): Buffer {
  const trimmed = String(rawSecret || '').trim();
  if (!trimmed) {
    throw new Error('SEND_EMAIL_HOOK_SECRET is empty.');
  }

  let normalized = trimmed;
  if (normalized.startsWith('v1,')) {
    normalized = normalized.slice(3);
  }
  if (normalized.startsWith('whsec_')) {
    normalized = normalized.slice(6);
    const decoded = Buffer.from(normalized, 'base64');
    if (decoded.length === 0) {
      throw new Error('Invalid base64 webhook secret material.');
    }
    return decoded;
  }

  // Fallback for raw base64 secret without prefix
  const base64Pattern = /^[A-Za-z0-9+/=]+$/;
  if (base64Pattern.test(normalized) && normalized.length % 4 === 0) {
    const decoded = Buffer.from(normalized, 'base64');
    if (decoded.length > 0) {
      return decoded;
    }
  }

  return Buffer.from(normalized, 'utf8');
}

function readHeaderCaseInsensitive(headers: Headers | Record<string, string | undefined>, name: string): string {
  if (typeof (headers as Headers).get === 'function') {
    return ((headers as Headers).get(name) || '').trim();
  }
  const lowerTarget = name.toLowerCase();
  const record = headers as Record<string, string | undefined>;
  for (const [k, v] of Object.entries(record)) {
    if (k.toLowerCase() === lowerTarget && typeof v === 'string') {
      return v.trim();
    }
  }
  return '';
}

/**
 * Verifies Supabase Send Email Hook requests signed with Standard Webhooks
 * against the exact raw request body string and rejects replayed/stale timestamps.
 */
export function verifyStandardWebhookRequest(params: {
  rawBody: string;
  headers: Headers | Record<string, string | undefined>;
  secret: string;
  nowMs?: number;
  toleranceSeconds?: number;
}): WebhookCheckOutput {
  const secretValue = String(params.secret || '').trim();
  if (!secretValue) {
    return {
      ok: false,
      error: {
        status: 500,
        code: 'MISSING_WEBHOOK_SECRET',
        message: 'Hook signing secret is not configured.',
      },
    };
  }

  const webhookId = readHeaderCaseInsensitive(params.headers, 'webhook-id');
  const webhookTimestamp = readHeaderCaseInsensitive(params.headers, 'webhook-timestamp');
  const webhookSignature = readHeaderCaseInsensitive(params.headers, 'webhook-signature');

  if (!webhookId || !webhookTimestamp || !webhookSignature) {
    return {
      ok: false,
      error: {
        status: 401,
        code: 'MISSING_WEBHOOK_HEADERS',
        message: 'Required Standard Webhooks authentication headers are missing.',
      },
    };
  }

  if (!/^-?\d+$/.test(webhookTimestamp)) {
    return {
      ok: false,
      error: {
        status: 401,
        code: 'INVALID_WEBHOOK_TIMESTAMP',
        message: 'Webhook timestamp header is invalid.',
      },
    };
  }

  const tsSeconds = Number(webhookTimestamp);
  if (!Number.isSafeInteger(tsSeconds) || tsSeconds <= 0) {
    return {
      ok: false,
      error: {
        status: 401,
        code: 'INVALID_WEBHOOK_TIMESTAMP',
        message: 'Webhook timestamp value is out of bounds.',
      },
    };
  }

  const nowSeconds = Math.floor((params.nowMs ?? Date.now()) / 1000);
  const tolerance = params.toleranceSeconds ?? 300;
  if (Math.abs(nowSeconds - tsSeconds) > tolerance) {
    return {
      ok: false,
      error: {
        status: 401,
        code: 'STALE_WEBHOOK_TIMESTAMP',
        message: 'Webhook timestamp fell outside allowed replay window.',
      },
    };
  }

  let secretBytes: Buffer;
  try {
    secretBytes = decodeStandardWebhookSecret(secretValue);
  } catch {
    return {
      ok: false,
      error: {
        status: 500,
        code: 'MALFORMED_WEBHOOK_SECRET',
        message: 'Hook signing secret configuration is malformed.',
      },
    };
  }

  const signedContent = `${webhookId}.${webhookTimestamp}.${params.rawBody}`;
  const expectedDigestBase64 = createHmac('sha256', secretBytes)
    .update(signedContent, 'utf8')
    .digest('base64');
  const expectedBuf = Buffer.from(expectedDigestBase64, 'utf8');

  const candidateTokens = webhookSignature.split(/\s+/).filter(Boolean);
  let matched = false;

  for (const token of candidateTokens) {
    const commaIdx = token.indexOf(',');
    if (commaIdx <= 0) continue;
    const version = token.slice(0, commaIdx);
    const sigValue = token.slice(commaIdx + 1);
    if (version !== 'v1' || !sigValue) continue;

    const candidateBuf = Buffer.from(sigValue, 'utf8');
    if (candidateBuf.length === expectedBuf.length && timingSafeEqual(candidateBuf, expectedBuf)) {
      matched = true;
      break;
    }
  }

  if (!matched) {
    return {
      ok: false,
      error: {
        status: 401,
        code: 'INVALID_WEBHOOK_SIGNATURE',
        message: 'Webhook HMAC signature verification failed.',
      },
    };
  }

  return {
    ok: true,
    webhookId,
    timestampSeconds: tsSeconds,
  };
}

/**
 * Generates a valid Standard Webhooks signature header (used by test harnesses).
 */
export function signStandardWebhookPayload(params: {
  webhookId: string;
  timestampSeconds: number;
  rawBody: string;
  secret: string;
}): string {
  const secretBytes = decodeStandardWebhookSecret(params.secret);
  const signedContent = `${params.webhookId}.${params.timestampSeconds}.${params.rawBody}`;
  const digest = createHmac('sha256', secretBytes).update(signedContent, 'utf8').digest('base64');
  return `v1,${digest}`;
}
