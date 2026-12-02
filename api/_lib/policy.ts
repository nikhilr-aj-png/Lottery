import { createHash } from 'node:crypto';

export const PLATFORM_SENDER_GMAIL = 'earnflow.user@gmail.com';
export const PLATFORM_SENDER_NAME = 'EarnFlow VIP Protocol';

const EMAIL_REGEX =
  /^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/;

const BLOCKED_LOCAL_PREFIXES = ['qa_auth', 'rt_probe', 'e2e_', 'test_probe', 'probe_', 'synthetic_'];

const BLOCKED_DOMAINS = new Set([
  'earnflow.in',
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

export interface RecipientPolicyResult {
  valid: boolean;
  cleanEmail: string;
  domain: string;
  reasonCode?: string;
  error?: string;
}

/**
 * Normalizes an email address before policy checks and hashing.
 */
export function normalizeEmail(email: string): string {
  return String(email || '').trim().toLowerCase();
}

/**
 * Enforces the server-side EarnFlow outbound email recipient policy aligned
 * with `src/utils/authEmailGuard.ts` and `public._validate_otp_recipient_email`.
 */
export function validateRecipientPolicy(rawEmail: string): RecipientPolicyResult {
  const cleanEmail = normalizeEmail(rawEmail);
  if (!cleanEmail || !EMAIL_REGEX.test(cleanEmail)) {
    return {
      valid: false,
      cleanEmail,
      domain: '',
      reasonCode: 'INVALID_EMAIL_FORMAT',
      error: 'Recipient email address format is invalid.',
    };
  }

  const atIdx = cleanEmail.indexOf('@');
  const localPart = cleanEmail.slice(0, atIdx);
  const domainPart = cleanEmail.slice(atIdx + 1);
  const topLabel = domainPart.split('.').pop() || '';

  if (!localPart || !domainPart || !domainPart.includes('.') || topLabel.length < 2) {
    return {
      valid: false,
      cleanEmail,
      domain: domainPart,
      reasonCode: 'INVALID_EMAIL_DOMAIN',
      error: 'Recipient email domain is invalid.',
    };
  }

  if (domainPart === 'earnflow.in' || domainPart.endsWith('.earnflow.in')) {
    return {
      valid: false,
      cleanEmail,
      domain: domainPart,
      reasonCode: 'UNROUTABLE_PLATFORM_DOMAIN',
      error:
        'Email addresses under @earnflow.in do not have mailboxes and cannot receive authentication emails.',
    };
  }

  const baseLocalPart = localPart.split('+')[0] || localPart;
  if (
    BLOCKED_LOCAL_PREFIXES.some(
      (prefix) => localPart.startsWith(prefix) || baseLocalPart.startsWith(prefix)
    )
  ) {
    return {
      valid: false,
      cleanEmail,
      domain: domainPart,
      reasonCode: 'SYNTHETIC_QA_PREFIX_BLOCKED',
      error: 'Synthetic QA/probe addresses are not permitted to receive emails.',
    };
  }

  if (
    BLOCKED_DOMAINS.has(domainPart) ||
    /\.(test|invalid|local|localhost|example)$/.test(domainPart)
  ) {
    return {
      valid: false,
      cleanEmail,
      domain: domainPart,
      reasonCode: 'RESERVED_OR_DISPOSABLE_DOMAIN',
      error: 'Test or disposable email domains are not permitted.',
    };
  }

  return {
    valid: true,
    cleanEmail,
    domain: domainPart,
  };
}

/**
 * Produces a redacted audit representation (`ve***@gmail.com`) without leaking full PII.
 */
export function maskEmailAddress(email: string): string {
  const clean = normalizeEmail(email);
  const atIdx = clean.indexOf('@');
  if (atIdx <= 0) {
    return '***';
  }
  const local = clean.slice(0, atIdx);
  const domain = clean.slice(atIdx + 1);
  const visiblePrefix = local.length <= 2 ? local.slice(0, 1) : local.slice(0, 2);
  return `${visiblePrefix}***@${domain}`;
}

/**
 * Computes deterministic lowercase SHA-256 hex digest for indexed diagnostics without plaintext PII.
 */
export function hashEmailSha256(email: string): string {
  return createHash('sha256').update(normalizeEmail(email), 'utf8').digest('hex');
}
