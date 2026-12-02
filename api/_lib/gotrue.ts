import type {
  EmailActionType,
  RecipientRole,
  RenderedEmailMessage,
  SendEmailHookPayload,
  SensitiveOutboxPayload,
} from './types.ts';
import { normalizeEmail, validateRecipientPolicy, type RecipientPolicyResult } from './policy.ts';

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export const SUPPORTED_EMAIL_ACTIONS = new Set<EmailActionType>([
  'signup',
  'recovery',
  'magiclink',
  'invite',
  'email_change',
  'reauthentication',
  'password_changed_notification',
  'email_changed_notification',
  'phone_changed_notification',
  'mfa_factor_enrolled_notification',
  'mfa_factor_unenrolled_notification',
  'identity_linked_notification',
  'identity_unlinked_notification',
]);

export interface PreparedJobPlan {
  invocationUuid: string;
  recipientRole: RecipientRole;
  emailActionType: EmailActionType;
  recipientEmail: string;
  recipientDomain: string;
  sensitivePayload: SensitiveOutboxPayload;
}

export type HookParseOutcome =
  | {
      ok: true;
      invocationUuid: string;
      emailActionType: EmailActionType;
      jobs: PreparedJobPlan[];
    }
  | {
      ok: false;
      kind: 'malformed_payload' | 'policy_blocked';
      httpCode: number;
      reasonCode: string;
      message: string;
    };

/**
 * Formats GoTrue HTTP v0 hook error body cleanly (`internal/hooks/hookserrors/hookserrors.go`).
 * Returning HTTP 200 with `{ error: { http_code, message } }` aborts GoTrue immediately with 0 retries.
 */
export function buildGoTrueHookErrorBody(httpCode: number, message: string): {
  error: { http_code: number; message: string };
} {
  return {
    error: {
      http_code: httpCode,
      message,
    },
  };
}

function asOptionalNonEmpty(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  const trimmed = value.trim();
  return trimmed.length > 0 ? trimmed : undefined;
}

function buildConfirmationUrl(params: {
  tokenHash: string;
  verifyType: 'invite' | 'email_change' | 'signup' | 'recovery' | 'magiclink';
  redirectTo?: string;
  siteUrl?: string;
  authVerifyBaseUrl?: string;
}): string {
  const baseVerify =
    asOptionalNonEmpty(params.authVerifyBaseUrl) ||
    (asOptionalNonEmpty(params.siteUrl)
      ? `${params.siteUrl!.replace(/\/+$/, '')}/auth/v1/verify`
      : 'https://earnflow.in/auth/v1/verify');

  const query = new URLSearchParams();
  query.set('token', params.tokenHash);
  query.set('type', params.verifyType);
  const redirectTarget = asOptionalNonEmpty(params.redirectTo) || asOptionalNonEmpty(params.siteUrl);
  if (redirectTarget) {
    query.set('redirect_to', redirectTarget);
  }
  const separator = baseVerify.includes('?') ? '&' : '?';
  return `${baseVerify}${separator}${query.toString()}`;
}

function rejectRecipient(res: RecipientPolicyResult): HookParseOutcome {
  return {
    ok: false,
    kind: 'policy_blocked',
    httpCode: 403,
    reasonCode: res.reasonCode || 'RECIPIENT_POLICY_BLOCKED',
    message: res.error || 'This email address cannot receive EarnFlow emails.',
  };
}

/**
 * Parses and validates a GoTrue v2.199.0 Send Email Hook payload, maps exact
 * token/token_hash/token_new/token_hash_new fields, and checks every actual recipient.
 */
export function parseAndPlanGoTrueSendEmailHook(
  rawBody: string,
  options?: { authVerifyBaseUrl?: string }
): HookParseOutcome {
  let parsed: unknown;
  try {
    parsed = JSON.parse(rawBody);
  } catch {
    return {
      ok: false,
      kind: 'malformed_payload',
      httpCode: 400,
      reasonCode: 'INVALID_JSON',
      message: 'Malformed Send Email Hook JSON payload.',
    };
  }

  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    return {
      ok: false,
      kind: 'malformed_payload',
      httpCode: 400,
      reasonCode: 'INVALID_PAYLOAD_SHAPE',
      message: 'Send Email Hook payload must be a JSON object.',
    };
  }

  const payload = parsed as Partial<SendEmailHookPayload>;
  const invocationUuid = asOptionalNonEmpty(payload.metadata?.uuid);
  if (!invocationUuid || !UUID_REGEX.test(invocationUuid)) {
    return {
      ok: false,
      kind: 'malformed_payload',
      httpCode: 400,
      reasonCode: 'MISSING_INVOCATION_UUID',
      message: 'Send Email Hook payload requires a valid metadata.uuid.',
    };
  }

  const rawAction = asOptionalNonEmpty(payload.email_data?.email_action_type);
  if (!rawAction || !SUPPORTED_EMAIL_ACTIONS.has(rawAction as EmailActionType)) {
    return {
      ok: false,
      kind: 'malformed_payload',
      httpCode: 400,
      reasonCode: 'UNSUPPORTED_EMAIL_ACTION',
      message: 'Unsupported email_action_type in Send Email Hook payload.',
    };
  }
  const emailActionType = rawAction as EmailActionType;
  const user = payload.user ?? { id: '' };
  const emailData = payload.email_data!;

  const primaryEmail = asOptionalNonEmpty(user.email);
  const newEmail = asOptionalNonEmpty(user.new_email);
  const token = asOptionalNonEmpty(emailData.token);
  const tokenHash = asOptionalNonEmpty(emailData.token_hash);
  const tokenNew = asOptionalNonEmpty(emailData.token_new);
  const tokenHashNew = asOptionalNonEmpty(emailData.token_hash_new);
  const redirectTo = asOptionalNonEmpty(emailData.redirect_to);
  const siteUrl = asOptionalNonEmpty(emailData.site_url);
  const oldEmail = asOptionalNonEmpty(emailData.old_email);
  const oldPhone = asOptionalNonEmpty(emailData.old_phone);
  const provider = asOptionalNonEmpty(emailData.provider);
  const factorType = asOptionalNonEmpty(emailData.factor_type);

  // Special handling for `email_change`: GoTrue v2.199.0 `internal/api/mail.go:818-856`
  if (emailActionType === 'email_change') {
    if (!newEmail) {
      return {
        ok: false,
        kind: 'malformed_payload',
        httpCode: 400,
        reasonCode: 'MISSING_NEW_EMAIL',
        message: 'email_change hook payload requires user.new_email.',
      };
    }

    const isSecureDualChange = Boolean(primaryEmail && (tokenNew || tokenHashNew));
    const newCheck = validateRecipientPolicy(newEmail);
    if (!newCheck.valid) {
      return rejectRecipient(newCheck);
    }

    if (isSecureDualChange && primaryEmail) {
      const currentCheck = validateRecipientPolicy(primaryEmail);
      if (!currentCheck.valid) {
        // Atomic rejection before ANY DB write prevents partial confirmation leaks
        return rejectRecipient(currentCheck);
      }

      if (!tokenHashNew || !tokenHash) {
        return {
          ok: false,
          kind: 'malformed_payload',
          httpCode: 400,
          reasonCode: 'MISSING_EMAIL_CHANGE_HASHES',
          message: 'Secure email_change payload requires both token_hash_new and token_hash.',
        };
      }

      // Per GoTrue mail.go:824-828 when SecureEmailChangeEnabled && current email exists:
      // - Current email gets `token` (otpCurrent) & `token_hash_new` (EmailChangeTokenCurrent)
      // - New email gets `token_new` (otpNew) & `token_hash` (EmailChangeTokenNew)
      const currentConfirmationUrl = buildConfirmationUrl({
        tokenHash: tokenHashNew,
        verifyType: 'email_change',
        redirectTo,
        siteUrl,
        authVerifyBaseUrl: options?.authVerifyBaseUrl,
      });

      const newConfirmationUrl = buildConfirmationUrl({
        tokenHash,
        verifyType: 'email_change',
        redirectTo,
        siteUrl,
        authVerifyBaseUrl: options?.authVerifyBaseUrl,
      });

      return {
        ok: true,
        invocationUuid: invocationUuid.toLowerCase(),
        emailActionType,
        jobs: [
          {
            invocationUuid: invocationUuid.toLowerCase(),
            recipientRole: 'current',
            emailActionType,
            recipientEmail: currentCheck.cleanEmail,
            recipientDomain: currentCheck.domain,
            sensitivePayload: {
              to: currentCheck.cleanEmail,
              emailActionType,
              recipientRole: 'current',
              token,
              tokenHash: tokenHashNew,
              redirectTo,
              siteUrl,
              confirmationUrl: currentConfirmationUrl,
              email: currentCheck.cleanEmail,
              newEmail: newCheck.cleanEmail,
            },
          },
          {
            invocationUuid: invocationUuid.toLowerCase(),
            recipientRole: 'new',
            emailActionType,
            recipientEmail: newCheck.cleanEmail,
            recipientDomain: newCheck.domain,
            sensitivePayload: {
              to: newCheck.cleanEmail,
              emailActionType,
              recipientRole: 'new',
              token: tokenNew,
              tokenHash,
              redirectTo,
              siteUrl,
              confirmationUrl: newConfirmationUrl,
              email: primaryEmail ? normalizeEmail(primaryEmail) : newCheck.cleanEmail,
              newEmail: newCheck.cleanEmail,
            },
          },
        ],
      };
    }

    // Single-target email_change (SecureEmailChange disabled or user had empty primary email)
    if (!tokenHash && !token) {
      return {
        ok: false,
        kind: 'malformed_payload',
        httpCode: 400,
        reasonCode: 'MISSING_EMAIL_CHANGE_TOKEN',
        message: 'email_change payload requires token_hash or token.',
      };
    }

    const singleConfirmationUrl = tokenHash
      ? buildConfirmationUrl({
          tokenHash,
          verifyType: 'email_change',
          redirectTo,
          siteUrl,
          authVerifyBaseUrl: options?.authVerifyBaseUrl,
        })
      : undefined;

    return {
      ok: true,
      invocationUuid: invocationUuid.toLowerCase(),
      emailActionType,
      jobs: [
        {
          invocationUuid: invocationUuid.toLowerCase(),
          recipientRole: 'new',
          emailActionType,
          recipientEmail: newCheck.cleanEmail,
          recipientDomain: newCheck.domain,
          sensitivePayload: {
            to: newCheck.cleanEmail,
            emailActionType,
            recipientRole: 'new',
            token,
            tokenHash,
            redirectTo,
            siteUrl,
            confirmationUrl: singleConfirmationUrl,
            email: primaryEmail ? normalizeEmail(primaryEmail) : newCheck.cleanEmail,
            newEmail: newCheck.cleanEmail,
          },
        },
      ],
    };
  }

  // All non-email_change flows target `user.email`
  if (!primaryEmail) {
    return {
      ok: false,
      kind: 'malformed_payload',
      httpCode: 400,
      reasonCode: 'MISSING_RECIPIENT_EMAIL',
      message: 'Hook payload requires user.email for this action type.',
    };
  }

  const check = validateRecipientPolicy(primaryEmail);
  if (!check.valid) {
    return rejectRecipient(check);
  }

  // OTP actions must have `.Token` matching live EarnFlow templates
  if (
    emailActionType === 'signup' ||
    emailActionType === 'recovery' ||
    emailActionType === 'magiclink' ||
    emailActionType === 'reauthentication'
  ) {
    if (!token) {
      return {
        ok: false,
        kind: 'malformed_payload',
        httpCode: 400,
        reasonCode: 'MISSING_OTP_TOKEN',
        message: `${emailActionType} payload requires email_data.token.`,
      };
    }

    return {
      ok: true,
      invocationUuid: invocationUuid.toLowerCase(),
      emailActionType,
      jobs: [
        {
          invocationUuid: invocationUuid.toLowerCase(),
          recipientRole: 'primary',
          emailActionType,
          recipientEmail: check.cleanEmail,
          recipientDomain: check.domain,
          sensitivePayload: {
            to: check.cleanEmail,
            emailActionType,
            recipientRole: 'primary',
            token,
            tokenHash,
            redirectTo,
            siteUrl,
            email: check.cleanEmail,
          },
        },
      ],
    };
  }

  if (emailActionType === 'invite') {
    if (!tokenHash) {
      return {
        ok: false,
        kind: 'malformed_payload',
        httpCode: 400,
        reasonCode: 'MISSING_INVITE_TOKEN_HASH',
        message: 'invite payload requires email_data.token_hash.',
      };
    }

    const inviteConfirmationUrl = buildConfirmationUrl({
      tokenHash,
      verifyType: 'invite',
      redirectTo,
      siteUrl,
      authVerifyBaseUrl: options?.authVerifyBaseUrl,
    });

    return {
      ok: true,
      invocationUuid: invocationUuid.toLowerCase(),
      emailActionType,
      jobs: [
        {
          invocationUuid: invocationUuid.toLowerCase(),
          recipientRole: 'primary',
          emailActionType,
          recipientEmail: check.cleanEmail,
          recipientDomain: check.domain,
          sensitivePayload: {
            to: check.cleanEmail,
            emailActionType,
            recipientRole: 'primary',
            token,
            tokenHash,
            redirectTo,
            siteUrl,
            confirmationUrl: inviteConfirmationUrl,
            email: check.cleanEmail,
          },
        },
      ],
    };
  }

  // Notification action types (password_changed, email_changed, phone_changed, mfa_factor_*, identity_*)
  return {
    ok: true,
    invocationUuid: invocationUuid.toLowerCase(),
    emailActionType,
    jobs: [
      {
        invocationUuid: invocationUuid.toLowerCase(),
        recipientRole: 'primary',
        emailActionType,
        recipientEmail: check.cleanEmail,
        recipientDomain: check.domain,
        sensitivePayload: {
          to: check.cleanEmail,
          emailActionType,
          recipientRole: 'primary',
          siteUrl,
          email: check.cleanEmail,
          oldEmail: oldEmail ? normalizeEmail(oldEmail) : undefined,
          oldPhone,
          phone: asOptionalNonEmpty(user.phone),
          factorType,
          provider,
        },
      },
    ],
  };
}

function escapeHtml(raw: string): string {
  return raw
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function wrapEarnFlowHtml(title: string, bodyHtml: string): string {
  return [
    '<!doctype html>',
    '<html lang="en">',
    '<body style="margin:0;padding:24px;background:#0b1020;color:#e5e7eb;font-family:Arial,Helvetica,sans-serif;">',
    '<div style="max-width:520px;margin:0 auto;background:#111827;border:1px solid #1f2937;border-radius:12px;padding:28px;">',
    '<p style="margin:0 0 8px;font-size:12px;letter-spacing:1.4px;text-transform:uppercase;color:#f59e0b;font-weight:700;">EarnFlow VIP Protocol</p>',
    `<h1 style="margin:0 0 16px;font-size:20px;color:#ffffff;">${escapeHtml(title)}</h1>`,
    bodyHtml,
    '<hr style="border:none;border-top:1px solid #1f2937;margin:24px 0 16px;" />',
    '<p style="margin:0;font-size:12px;color:#9ca3af;">Need help? Contact earnflow.user@gmail.com. If you did not request this action, ignore this email or change your password immediately.</p>',
    '</div>',
    '</body>',
    '</html>',
  ].join('');
}

function renderOtpHtml(intro: string, token: string): string {
  return [
    `<p style="margin:0 0 16px;font-size:14px;line-height:1.5;color:#d1d5db;">${escapeHtml(intro)}</p>`,
    `<div style="margin:16px 0;padding:14px 18px;background:#0b1020;border:1px solid #374151;border-radius:8px;text-align:center;font-size:28px;font-weight:700;letter-spacing:6px;color:#fbbf24;">${escapeHtml(token)}</div>`,
    '<p style="margin:0;font-size:13px;color:#9ca3af;">This code expires in 60 minutes. Never share it with anyone.</p>',
  ].join('');
}

function renderLinkHtml(intro: string, url: string, buttonLabel: string): string {
  const safeUrl = escapeHtml(url);
  return [
    `<p style="margin:0 0 18px;font-size:14px;line-height:1.5;color:#d1d5db;">${escapeHtml(intro)}</p>`,
    `<p style="margin:0 0 18px;"><a href="${safeUrl}" style="display:inline-block;padding:12px 20px;background:#f59e0b;color:#111827;text-decoration:none;font-weight:700;border-radius:8px;">${escapeHtml(buttonLabel)}</a></p>`,
    `<p style="margin:0;font-size:12px;word-break:break-all;color:#9ca3af;">Or paste this link in your browser:<br />${safeUrl}</p>`,
  ].join('');
}

/**
 * Renders an email matching the live EarnFlow Supabase Auth template variables.
 */
export function renderEarnFlowTransactionalEmail(payload: SensitiveOutboxPayload): RenderedEmailMessage {
  const to = payload.to;

  switch (payload.emailActionType) {
    case 'signup': {
      const token = payload.token || '';
      return {
        to,
        subject: 'EarnFlow Verification Code (Signup)',
        text: `Your EarnFlow signup verification code is: ${token}\n\nThis code expires in 60 minutes. Never share this code with anyone.`,
        html: wrapEarnFlowHtml(
          'Verify your EarnFlow account',
          renderOtpHtml('Enter this verification code to confirm your new EarnFlow account:', token)
        ),
      };
    }
    case 'recovery': {
      const token = payload.token || '';
      return {
        to,
        subject: 'EarnFlow Password Reset Code',
        text: `Your EarnFlow password recovery code is: ${token}\n\nThis code expires in 60 minutes. If you did not request a reset, ignore this email.`,
        html: wrapEarnFlowHtml(
          'Reset your EarnFlow password',
          renderOtpHtml('Enter this code to complete your EarnFlow password reset:', token)
        ),
      };
    }
    case 'magiclink': {
      const token = payload.token || '';
      return {
        to,
        subject: 'EarnFlow Sign-In Code',
        text: `Your EarnFlow one-time sign-in code is: ${token}\n\nThis code expires in 60 minutes.`,
        html: wrapEarnFlowHtml(
          'Your one-time sign-in code',
          renderOtpHtml('Enter this one-time code to sign in to EarnFlow:', token)
        ),
      };
    }
    case 'reauthentication': {
      const token = payload.token || '';
      return {
        to,
        subject: 'EarnFlow Security Reauthentication Code',
        text: `Your EarnFlow security verification code is: ${token}\n\nThis code expires in 60 minutes.`,
        html: wrapEarnFlowHtml(
          'Confirm it is you',
          renderOtpHtml('Enter this code to confirm your sensitive account change:', token)
        ),
      };
    }
    case 'invite': {
      const url = payload.confirmationUrl || payload.siteUrl || 'https://earnflow.in';
      return {
        to,
        subject: 'You have been invited to EarnFlow',
        text: `Accept your EarnFlow invitation by opening this link:\n${url}\n\nSite: ${payload.siteUrl || 'https://earnflow.in'}`,
        html: wrapEarnFlowHtml(
          'Accept your invitation',
          renderLinkHtml(
            `You have been invited to join EarnFlow (${payload.siteUrl || 'https://earnflow.in'}).`,
            url,
            'Accept Invitation'
          )
        ),
      };
    }
    case 'email_change': {
      const url = payload.confirmationUrl || 'https://earnflow.in';
      const oldEmail = payload.email || '';
      const targetEmail = payload.newEmail || to;
      return {
        to,
        subject: 'Confirm Email Address Change — EarnFlow',
        text: `Confirm changing your EarnFlow account email from ${oldEmail} to ${targetEmail}:\n${url}`,
        html: wrapEarnFlowHtml(
          'Confirm email address change',
          renderLinkHtml(
            `Follow the link below to confirm updating your EarnFlow email from ${oldEmail} to ${targetEmail}:`,
            url,
            'Confirm Email Change'
          )
        ),
      };
    }
    case 'password_changed_notification':
      return {
        to,
        subject: 'Your EarnFlow password was changed',
        text: `The password for your EarnFlow account (${payload.email || to}) was recently changed.`,
        html: wrapEarnFlowHtml(
          'Password changed',
          `<p style="margin:0;font-size:14px;line-height:1.5;color:#d1d5db;">The password for ${escapeHtml(payload.email || to)} was changed. If this was not you, contact earnflow.user@gmail.com immediately.</p>`
        ),
      };
    case 'email_changed_notification':
      return {
        to,
        subject: 'Your EarnFlow email address was changed',
        text: `Your EarnFlow account email changed from ${payload.oldEmail || 'previous address'} to ${payload.email || to}.`,
        html: wrapEarnFlowHtml(
          'Email address changed',
          `<p style="margin:0;font-size:14px;line-height:1.5;color:#d1d5db;">Your EarnFlow email changed from ${escapeHtml(payload.oldEmail || 'your previous email')} to ${escapeHtml(payload.email || to)}.</p>`
        ),
      };
    case 'phone_changed_notification':
      return {
        to,
        subject: 'Your EarnFlow phone number was changed',
        text: `The phone number for ${payload.email || to} changed from ${payload.oldPhone || 'previous'} to ${payload.phone || 'updated'}.`,
        html: wrapEarnFlowHtml(
          'Phone number changed',
          `<p style="margin:0;font-size:14px;line-height:1.5;color:#d1d5db;">Phone number on ${escapeHtml(payload.email || to)} updated from ${escapeHtml(payload.oldPhone || 'previous')} to ${escapeHtml(payload.phone || 'new number')}.</p>`
        ),
      };
    case 'mfa_factor_enrolled_notification':
      return {
        to,
        subject: 'New MFA factor enrolled on EarnFlow',
        text: `A new MFA factor (${payload.factorType || 'factor'}) was added to ${payload.email || to}.`,
        html: wrapEarnFlowHtml(
          'MFA factor enrolled',
          `<p style="margin:0;font-size:14px;line-height:1.5;color:#d1d5db;">A new multi-factor authenticator (${escapeHtml(payload.factorType || 'factor')}) was enrolled on ${escapeHtml(payload.email || to)}.</p>`
        ),
      };
    case 'mfa_factor_unenrolled_notification':
      return {
        to,
        subject: 'MFA factor removed from EarnFlow',
        text: `An MFA factor (${payload.factorType || 'factor'}) was removed from ${payload.email || to}.`,
        html: wrapEarnFlowHtml(
          'MFA factor removed',
          `<p style="margin:0;font-size:14px;line-height:1.5;color:#d1d5db;">A multi-factor authenticator (${escapeHtml(payload.factorType || 'factor')}) was removed from ${escapeHtml(payload.email || to)}.</p>`
        ),
      };
    case 'identity_linked_notification':
      return {
        to,
        subject: 'New sign-in provider linked to EarnFlow',
        text: `Provider ${payload.provider || 'external'} was linked to ${payload.email || to}.`,
        html: wrapEarnFlowHtml(
          'Identity provider linked',
          `<p style="margin:0;font-size:14px;line-height:1.5;color:#d1d5db;">Sign-in provider ${escapeHtml(payload.provider || 'external')} was linked to ${escapeHtml(payload.email || to)}.</p>`
        ),
      };
    case 'identity_unlinked_notification':
      return {
        to,
        subject: 'Sign-in provider unlinked from EarnFlow',
        text: `Provider ${payload.provider || 'external'} was unlinked from ${payload.email || to}.`,
        html: wrapEarnFlowHtml(
          'Identity provider unlinked',
          `<p style="margin:0;font-size:14px;line-height:1.5;color:#d1d5db;">Sign-in provider ${escapeHtml(payload.provider || 'external')} was unlinked from ${escapeHtml(payload.email || to)}.</p>`
        ),
      };
  }
}
