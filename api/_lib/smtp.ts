import nodemailer from 'nodemailer';
import { PLATFORM_SENDER_GMAIL, PLATFORM_SENDER_NAME } from './policy.ts';
import type { RenderedEmailMessage, SmtpSender, SmtpSendResult } from './types.ts';

export interface GmailSmtpConfig {
  host: string;
  port: number;
  user: string;
  password: string;
}

export interface SmtpFailureClassification {
  outcome: 'retry_pending' | 'uncertain_smtp' | 'dead_letter';
  category: string;
  code: string;
  smtpResponseCode: number | null;
}

interface NodemailerErrorLike {
  code?: unknown;
  originalCode?: unknown;
  command?: unknown;
  timeoutType?: unknown;
  responseCode?: unknown;
}

/**
 * Only explicit pre-DATA SMTP commands are treated as guaranteed pre-DATA.
 * IMPORTANT: In Nodemailer 10.x (`smtp-connection`), `_onSocketError`, `_onClose`,
 * and `_onTimeout` hardcode `command = 'CONN'` even while streaming DATA or
 * awaiting the final `250 OK`. Therefore `'CONN'` MUST NOT be trusted as pre-DATA.
 */
const EXPLICIT_PRE_DATA_COMMANDS = new Set([
  'EHLO',
  'HELO',
  'LHLO',
  'STARTTLS',
  'AUTH',
  'MAIL FROM',
  'RCPT TO',
  'RSET',
]);

/**
 * OS-level errors that can only occur during initial TCP/DNS connection setup
 * before an SMTP session or DATA transmission exists.
 */
const PRE_DATA_CONNECT_ERROR_CODES = new Set([
  'ENOTFOUND',
  'EAI_AGAIN',
  'ECONNREFUSED',
  'EHOSTUNREACH',
  'ENETUNREACH',
  'EADDRNOTAVAIL',
]);

/**
 * Nodemailer phase timeout identifiers that fire strictly before MAIL FROM / DATA.
 * `SOCKET_TIMEOUT` is excluded because it can fire while awaiting 250 OK after DATA.
 */
const PRE_DATA_TIMEOUT_TYPES = new Set([
  'CONNECT_TIMEOUT',
  'GREETING_TIMEOUT',
  'UPGRADE_TIMEOUT',
]);

/**
 * Classifies SMTP failures conservatively using verified Nodemailer error fields:
 * - Explicit 5xx SMTP reply -> `dead_letter` (server rejected message)
 * - Explicit 4xx SMTP reply -> `retry_pending` (server rejected transaction pre-acceptance)
 * - Deterministic pre-DATA connect/handshake errors (`originalCode` in DNS/TCP connect set,
 *   `timeoutType` in connect/greeting/TLS-upgrade, or explicit pre-DATA SMTP command without
 *   ambiguous socket error) -> `retry_pending`
 * - Everything else (including `ETIMEDOUT`/`SOCKET_TIMEOUT`, `ECONNECTION`, `ESOCKET`,
 *   `ECONNRESET`, `EPIPE`, `command === 'CONN'`, `command === 'DATA'`) -> `uncertain_smtp`
 */
export function classifySmtpFailure(err: unknown): SmtpFailureClassification {
  const obj = (err && typeof err === 'object' ? err : {}) as NodemailerErrorLike;
  const rawCode = typeof obj.code === 'string' ? obj.code.trim().toUpperCase() : 'SMTP_UNKNOWN';
  const originalCode =
    typeof obj.originalCode === 'string' ? obj.originalCode.trim().toUpperCase() : '';
  const command = typeof obj.command === 'string' ? obj.command.trim().toUpperCase() : '';
  const timeoutType =
    typeof obj.timeoutType === 'string' ? obj.timeoutType.trim().toUpperCase() : '';
  const responseCode =
    typeof obj.responseCode === 'number' && Number.isFinite(obj.responseCode)
      ? Math.trunc(obj.responseCode)
      : null;

  const diagnosticCode = originalCode || rawCode || 'SMTP_UNKNOWN';

  // 1. Explicit SMTP 5xx permanent rejection from peer
  if (responseCode !== null && responseCode >= 500 && responseCode < 600) {
    return {
      outcome: 'dead_letter',
      category: 'smtp_permanent_5xx',
      code: `${diagnosticCode}_${responseCode}`,
      smtpResponseCode: responseCode,
    };
  }

  // 2. Explicit SMTP 4xx reply from peer (server explicitly declined without accepting 250 OK)
  if (responseCode !== null && responseCode >= 400 && responseCode < 500) {
    return {
      outcome: 'retry_pending',
      category: 'smtp_transient_4xx',
      code: `${diagnosticCode}_${responseCode}`,
      smtpResponseCode: responseCode,
    };
  }

  // 3. Deterministic pre-DATA DNS / TCP connect refusal (never reached SMTP session)
  if (PRE_DATA_CONNECT_ERROR_CODES.has(originalCode) || PRE_DATA_CONNECT_ERROR_CODES.has(rawCode)) {
    return {
      outcome: 'retry_pending',
      category: 'smtp_pre_data_connect',
      code: diagnosticCode,
      smtpResponseCode: null,
    };
  }

  // 4. Deterministic Nodemailer pre-DATA handshake timers
  if (PRE_DATA_TIMEOUT_TYPES.has(timeoutType)) {
    return {
      outcome: 'retry_pending',
      category: 'smtp_pre_data_handshake_timeout',
      code: timeoutType,
      smtpResponseCode: null,
    };
  }

  // 5. Explicit pre-DATA SMTP command protocol rejection/error (never `'CONN'`, never socket timeout/reset)
  const isExplicitPreDataCmd =
    EXPLICIT_PRE_DATA_COMMANDS.has(command) || command.startsWith('AUTH ');
  const isAmbiguousSocketFailure =
    timeoutType === 'SOCKET_TIMEOUT' ||
    rawCode === 'ESOCKET' ||
    rawCode === 'ECONNECTION' ||
    rawCode === 'ECONNRESET' ||
    rawCode === 'EPIPE';

  if (isExplicitPreDataCmd && !isAmbiguousSocketFailure) {
    return {
      outcome: 'retry_pending',
      category: 'smtp_pre_data_command',
      code: diagnosticCode,
      smtpResponseCode: null,
    };
  }

  // 6. Conservative default: drop/timeout during open socket, DATA, or post-DATA wait -> NEVER resend
  return {
    outcome: 'uncertain_smtp',
    category:
      command === 'DATA' || command === 'EOM'
        ? 'smtp_during_or_after_data'
        : timeoutType === 'SOCKET_TIMEOUT'
          ? 'smtp_socket_timeout_ambiguous'
          : 'smtp_ambiguous_network',
    code: timeoutType || diagnosticCode,
    smtpResponseCode: responseCode,
  };
}

/**
 * Loads Gmail-only SMTP configuration from server-only environment variables.
 */
export function loadGmailSmtpConfig(env: Record<string, string | undefined>): GmailSmtpConfig {
  const host = String(env.GMAIL_SMTP_HOST || 'smtp.gmail.com').trim();
  const port = Number(env.GMAIL_SMTP_PORT || '465');
  const user = String(env.GMAIL_SMTP_USER || '').trim().toLowerCase();
  const password = String(env.GMAIL_SMTP_PASSWORD || '');

  if (!host || !Number.isInteger(port) || port <= 0 || port > 65535) {
    throw new Error('Invalid GMAIL_SMTP_HOST or GMAIL_SMTP_PORT configuration.');
  }
  if (!user || user !== PLATFORM_SENDER_GMAIL) {
    throw new Error(`GMAIL_SMTP_USER must match platform sender ${PLATFORM_SENDER_GMAIL}.`);
  }
  if (!password) {
    throw new Error('GMAIL_SMTP_PASSWORD is required.');
  }

  return { host, port, user, password };
}

/**
 * Creates a strict-timeout Nodemailer Gmail SMTP sender aligned inside the 10s Hobby safety budget.
 */
export function createGmailSmtpSender(config: GmailSmtpConfig): SmtpSender {
  const transporter = nodemailer.createTransport({
    host: config.host,
    port: config.port,
    secure: config.port === 465,
    requireTLS: config.port === 587,
    auth: {
      user: config.user,
      pass: config.password,
    },
    connectionTimeout: 2_500,
    greetingTimeout: 2_000,
    socketTimeout: 3_500,
  });

  return {
    async sendMail(message: RenderedEmailMessage): Promise<SmtpSendResult> {
      const info = await transporter.sendMail({
        from: `"${PLATFORM_SENDER_NAME}" <${PLATFORM_SENDER_GMAIL}>`,
        sender: PLATFORM_SENDER_GMAIL,
        replyTo: PLATFORM_SENDER_GMAIL,
        to: message.to,
        subject: message.subject,
        text: message.text,
        html: message.html,
      });

      const responseStr = typeof info.response === 'string' ? info.response : '';
      const codeMatch = responseStr.match(/^(\d{3})\b/);
      const responseCode = codeMatch ? Number(codeMatch[1]) : 250;
      const accepted =
        Array.isArray(info.accepted) &&
        info.accepted.length > 0 &&
        responseCode >= 200 &&
        responseCode < 300;

      if (!accepted) {
        const rejectionErr = new Error('SMTP server did not accept recipient with 2xx.') as Error & {
          code?: string;
          command?: string;
          responseCode?: number;
        };
        rejectionErr.code = 'SMTP_NOT_ACCEPTED';
        rejectionErr.command = 'DATA';
        rejectionErr.responseCode = responseCode;
        throw rejectionErr;
      }

      return {
        accepted: true,
        messageId: typeof info.messageId === 'string' ? info.messageId : null,
        responseCode,
      };
    },
  };
}
