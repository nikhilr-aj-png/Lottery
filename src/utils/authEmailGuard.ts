export const PLATFORM_SENDER_GMAIL = 'earnflow.user@gmail.com';

export type EmailDeliveryStage =
  | 'request_accepted'
  | 'auth_provider_accepted'
  | 'smtp_handoff_attempted'
  | 'delivery_confirmed'
  | 'bounce_received'
  | 'delivery_status_unknown'
  | 'blocked_before_dispatch'
  | 'provider_rejected'
  | 'dry_run_sandbox';

const EMAIL_REGEX =
  /^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$/;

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

export const OTP_COOLDOWN_SECONDS = 60;
const COOLDOWN_STORAGE_PREFIX = 'ef_otp_cd_v1';

const COMMON_WEAK_PASSWORDS = new Set([
  '12345678',
  '123456789',
  '1234567890',
  'password',
  'password1',
  'password123',
  'qwerty123',
  'qwertyuiop',
  '00000000',
  '11111111',
  'admin123',
  'letmein1',
]);

export function validateSignupPassword(password: string): string | null {
  if (!password || password.length < 8) {
    return 'Password must be at least 8 characters long.';
  }
  const normalized = password.trim().toLowerCase();
  if (COMMON_WEAK_PASSWORDS.has(normalized) || /^(.)\1{7,}$/.test(password)) {
    return 'Please choose a stronger password (avoid common or repeated-character passwords).';
  }
  return null;
}

export type OtpOperationType = 'signup' | 'resend_signup' | 'recovery';

export function normalizeAuthEmail(email: string): string {
  return (email || '').trim().toLowerCase();
}

export const normalizeEmailAddress = normalizeAuthEmail;

export function getAppAuthEnvironment(): 'production' | 'qa' | 'sandbox' {
  const viteEnv =
    typeof import.meta !== 'undefined' && import.meta.env
      ? String(import.meta.env.VITE_APP_ENV || '').trim().toLowerCase()
      : '';
  const sandboxFlag =
    typeof import.meta !== 'undefined' && import.meta.env
      ? String(import.meta.env.VITE_QA_AUTH_SANDBOX || '').trim().toLowerCase()
      : '';

  if (sandboxFlag === 'true' || sandboxFlag === '1' || viteEnv === 'qa' || viteEnv === 'sandbox' || viteEnv === 'test') {
    return viteEnv === 'qa' ? 'qa' : 'sandbox';
  }
  return 'production';
}

export interface EmailPolicyValidationResult {
  valid: boolean;
  cleanEmail: string;
  reasonCode?: string;
  error?: string;
}

export function validateOutboundEmailRecipient(email: string): EmailPolicyValidationResult {
  const cleanEmail = normalizeAuthEmail(email);
  if (!cleanEmail || !EMAIL_REGEX.test(cleanEmail)) {
    return {
      valid: false,
      cleanEmail,
      reasonCode: 'INVALID_EMAIL_FORMAT',
      error: 'Please enter a valid email address (e.g. name@gmail.com).',
    };
  }

  const [localPart = '', domainPart = ''] = cleanEmail.split('@');
  const topDomain = domainPart.split('.').pop() || '';
  if (!localPart || !domainPart || !domainPart.includes('.') || topDomain.length < 2) {
    return {
      valid: false,
      cleanEmail,
      reasonCode: 'INVALID_EMAIL_DOMAIN',
      error: 'Please enter a valid email domain name.',
    };
  }

  if (domainPart === 'earnflow.in' || domainPart.endsWith('.earnflow.in')) {
    return {
      valid: false,
      cleanEmail,
      reasonCode: 'UNROUTABLE_PLATFORM_DOMAIN',
      error:
        'Email addresses ending in @earnflow.in do not have an active mailbox and cannot receive emails. Please use your personal email (e.g. Gmail or Outlook).',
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
      reasonCode: 'SYNTHETIC_QA_PREFIX_BLOCKED',
      error: 'Automated QA/probe test addresses are blocked from receiving emails.',
    };
  }

  if (
    BLOCKED_DOMAINS.has(domainPart) ||
    /\.(test|invalid|local|localhost|example)$/.test(domainPart)
  ) {
    return {
      valid: false,
      cleanEmail,
      reasonCode: 'RESERVED_OR_DISPOSABLE_DOMAIN',
      error: 'Test or disposable email domains cannot receive platform emails.',
    };
  }

  return { valid: true, cleanEmail };
}

export function validateOtpRecipientEmail(email: string): EmailPolicyValidationResult {
  return validateOutboundEmailRecipient(email);
}

export function validatePlatformSupportEmail(email: string): EmailPolicyValidationResult {
  return validateOutboundEmailRecipient(email);
}

function getCooldownGroup(operation: OtpOperationType): 'signup' | 'recovery' {
  return operation === 'recovery' ? 'recovery' : 'signup';
}

function getCooldownStorageKey(operation: OtpOperationType, email?: string): string {
  const group = getCooldownGroup(operation);
  const clean = normalizeAuthEmail(email || '');
  return clean ? `${COOLDOWN_STORAGE_PREFIX}:${group}:${clean}` : `${COOLDOWN_STORAGE_PREFIX}:${group}`;
}

export function getRemainingOtpCooldown(operation: OtpOperationType, email?: string): number {
  if (typeof window === 'undefined') return 0;
  try {
    const clean = normalizeAuthEmail(email || '');
    const key = getCooldownStorageKey(operation, clean || undefined);
    const expiresAt = Number(window.localStorage.getItem(key) || 0);
    const now = Date.now();
    if (expiresAt > now) {
      return Math.ceil((expiresAt - now) / 1000);
    }
    if (expiresAt > 0) {
      window.localStorage.removeItem(key);
    }
    return 0;
  } catch {
    return 0;
  }
}

export function setOtpCooldown(
  operation: OtpOperationType,
  seconds: number = OTP_COOLDOWN_SECONDS,
  email?: string
): void {
  if (typeof window === 'undefined' || seconds <= 0) return;
  try {
    const clean = normalizeAuthEmail(email || '');
    const expiresAt = String(Date.now() + seconds * 1000);
    window.localStorage.setItem(getCooldownStorageKey(operation, clean || undefined), expiresAt);
  } catch {
    // Ignore storage quota / private-mode restrictions
  }
}

export function clearOtpCooldown(operation: OtpOperationType, email?: string): void {
  if (typeof window === 'undefined') return;
  try {
    const clean = normalizeAuthEmail(email || '');
    if (clean) {
      window.localStorage.removeItem(getCooldownStorageKey(operation, clean));
    }
    window.localStorage.removeItem(getCooldownStorageKey(operation));
  } catch {
    // Ignore storage quota / private-mode restrictions
  }
}

export function createOtpIdempotencyKey(operation: OtpOperationType, email: string): string {
  const clean = normalizeAuthEmail(email);
  const rand =
    typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
      ? crypto.randomUUID()
      : `${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 10)}`;
  return `otp_${operation}_${clean.length}_${rand}`.slice(0, 120);
}

export function buildClientFingerprint(): string {
  if (typeof window === 'undefined' || typeof navigator === 'undefined') return 'server';
  try {
    const tz = Intl.DateTimeFormat().resolvedOptions().timeZone || '';
    const raw = `${navigator.platform || ''}|${screen.width}x${screen.height}|${navigator.language || ''}|${tz}`;
    return btoa(unescape(encodeURIComponent(raw))).slice(0, 64);
  } catch {
    return 'web-browser';
  }
}
