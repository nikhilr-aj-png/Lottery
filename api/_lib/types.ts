export type EmailActionType =
  | 'signup'
  | 'recovery'
  | 'magiclink'
  | 'invite'
  | 'email_change'
  | 'reauthentication'
  | 'password_changed_notification'
  | 'email_changed_notification'
  | 'phone_changed_notification'
  | 'mfa_factor_enrolled_notification'
  | 'mfa_factor_unenrolled_notification'
  | 'identity_linked_notification'
  | 'identity_unlinked_notification';

export type RecipientRole = 'primary' | 'current' | 'new';

export type OutboxJobStatus =
  | 'queued'
  | 'sending'
  | 'sent'
  | 'retry_pending'
  | 'uncertain_smtp'
  | 'dead_letter'
  | 'expired';

export interface GoTrueHookMetadata {
  uuid: string;
  time?: string;
  name?: string;
  ip_address?: string;
}

export interface GoTrueHookUser {
  id: string;
  email?: string;
  new_email?: string;
  phone?: string;
  new_phone?: string;
  user_metadata?: Record<string, unknown>;
}

export interface GoTrueHookEmailData {
  token?: string;
  token_hash?: string;
  redirect_to?: string;
  email_action_type: EmailActionType | string;
  site_url?: string;
  token_new?: string;
  token_hash_new?: string;
  old_email?: string;
  old_phone?: string;
  provider?: string;
  factor_type?: string;
}

export interface SendEmailHookPayload {
  metadata: GoTrueHookMetadata;
  user: GoTrueHookUser;
  email_data: GoTrueHookEmailData;
}

export interface SensitiveOutboxPayload {
  to: string;
  emailActionType: EmailActionType;
  recipientRole: RecipientRole;
  token?: string;
  tokenHash?: string;
  redirectTo?: string;
  siteUrl?: string;
  confirmationUrl?: string;
  email?: string;
  oldEmail?: string;
  newEmail?: string;
  oldPhone?: string;
  phone?: string;
  factorType?: string;
  provider?: string;
}

export interface EnqueueOutboxJobInput {
  invocation_uuid: string;
  recipient_role: RecipientRole;
  email_action_type: EmailActionType;
  recipient_masked: string;
  recipient_hash: string;
  recipient_domain: string;
  encrypted_payload: string;
  encryption_iv: string;
  encryption_tag: string;
  enc_key_id: string;
  max_attempts: number;
  expires_at: string;
}

export interface EnqueueOutboxJobResult {
  outbox_id: string;
  recipient_role: RecipientRole;
  inserted: boolean;
}

export interface ClaimedOutboxJob {
  outbox_id: string;
  invocation_uuid: string;
  recipient_role: RecipientRole;
  email_action_type: EmailActionType;
  encrypted_payload: string;
  encryption_iv: string;
  encryption_tag: string;
  enc_key_id: string;
  claim_token: string;
  attempts: number;
  max_attempts: number;
  expires_at: string;
}

export interface FailOutboxJobInput {
  id: string;
  claimToken: string;
  outcome: 'retry_pending' | 'uncertain_smtp' | 'dead_letter' | 'expired';
  failureCategory: string;
  failureCode: string;
  smtpResponseCode?: number | null;
  nextRetryAt?: string | null;
}

export interface OutboxDatabase {
  enqueueJobs(jobs: EnqueueOutboxJobInput[], signal?: AbortSignal): Promise<EnqueueOutboxJobResult[]>;
  claimJobs(workerId: string, limit: number, leaseSeconds: number): Promise<ClaimedOutboxJob[]>;
  completeJob(
    id: string,
    claimToken: string,
    providerMessageId: string | null,
    smtpResponseCode: number
  ): Promise<boolean>;
  failJob(input: FailOutboxJobInput): Promise<string | null>;
}

export interface RenderedEmailMessage {
  to: string;
  subject: string;
  text: string;
  html: string;
}

export interface SmtpSendResult {
  accepted: boolean;
  messageId: string | null;
  responseCode: number;
}

export interface SmtpSender {
  sendMail(message: RenderedEmailMessage): Promise<SmtpSendResult>;
}
