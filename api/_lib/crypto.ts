import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import type { EmailActionType, RecipientRole, SensitiveOutboxPayload } from './types.ts';

const IV_BYTE_LENGTH = 12; // 96-bit NIST-recommended GCM nonce
const AUTH_TAG_BYTE_LENGTH = 16; // 128-bit authentication tag
const KEY_BYTE_LENGTH = 32; // 256-bit AES key

export class OutboxCryptoError extends Error {
  readonly code: string;

  constructor(code: string, message: string) {
    super(message);
    this.name = 'OutboxCryptoError';
    this.code = code;
  }
}

export interface EncryptionKeyRing {
  activeKeyId: string;
  keys: ReadonlyMap<string, Buffer>;
}

export interface OutboxAadContext {
  invocationUuid: string;
  recipientRole: RecipientRole;
  emailActionType: EmailActionType;
  encKeyId: string;
}

export interface EncryptedEnvelope {
  encryptedPayload: string;
  encryptionIv: string;
  encryptionTag: string;
  encKeyId: string;
}

/**
 * Loads server-side AES-256-GCM keyring from JSON env string (`{"k1":"<b64>", ...}`).
 * Rejects missing active keys or non-256-bit key material.
 */
export function loadEncryptionKeyRing(
  keysJson: string | undefined,
  activeKeyId: string | undefined
): EncryptionKeyRing {
  const rawJson = String(keysJson || '').trim();
  const active = String(activeKeyId || '').trim();

  if (!rawJson) {
    throw new OutboxCryptoError('MISSING_ENCRYPTION_KEYS', 'OUTBOX_ENCRYPTION_KEYS is not configured.');
  }
  if (!active || active.includes(':')) {
    throw new OutboxCryptoError(
      'INVALID_ACTIVE_KEY_ID',
      'OUTBOX_ENCRYPTION_ACTIVE_KEY_ID must be a non-empty identifier without colons.'
    );
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(rawJson);
  } catch {
    throw new OutboxCryptoError('MALFORMED_KEYRING_JSON', 'OUTBOX_ENCRYPTION_KEYS must be valid JSON.');
  }

  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new OutboxCryptoError(
      'MALFORMED_KEYRING_JSON',
      'OUTBOX_ENCRYPTION_KEYS must be a JSON object mapping key IDs to base64 32-byte keys.'
    );
  }

  const keyMap = new Map<string, Buffer>();
  for (const [id, b64] of Object.entries(parsed as Record<string, unknown>)) {
    if (!id || id.includes(':') || typeof b64 !== 'string') {
      throw new OutboxCryptoError('INVALID_KEY_ENTRY', `Invalid key entry for key ID "${id}".`);
    }
    const keyBuf = Buffer.from(b64.trim(), 'base64');
    if (keyBuf.length !== KEY_BYTE_LENGTH) {
      throw new OutboxCryptoError(
        'INVALID_KEY_LENGTH',
        `Encryption key "${id}" must decode to exactly 32 bytes (AES-256).`
      );
    }
    keyMap.set(id, keyBuf);
  }

  if (!keyMap.has(active)) {
    throw new OutboxCryptoError(
      'ACTIVE_KEY_NOT_FOUND',
      `Active encryption key "${active}" is absent from OUTBOX_ENCRYPTION_KEYS.`
    );
  }

  return {
    activeKeyId: active,
    keys: keyMap,
  };
}

/**
 * Constructs canonical AAD binding ciphertext to its exact row identity and key version.
 */
export function buildOutboxAad(ctx: OutboxAadContext): Buffer {
  const parts = [
    ctx.invocationUuid.trim().toLowerCase(),
    ctx.recipientRole,
    ctx.emailActionType,
    ctx.encKeyId,
  ];
  if (parts.some((p) => !p)) {
    throw new OutboxCryptoError('INVALID_AAD_CONTEXT', 'Incomplete AAD context fields.');
  }
  return Buffer.from(parts.join(':'), 'utf8');
}

/**
 * Encrypts sensitive OTP/confirmation payload before persisting to Postgres.
 */
export function encryptOutboxPayload(
  payload: SensitiveOutboxPayload,
  context: Omit<OutboxAadContext, 'encKeyId'>,
  keyRing: EncryptionKeyRing
): EncryptedEnvelope {
  const key = keyRing.keys.get(keyRing.activeKeyId);
  if (!key) {
    throw new OutboxCryptoError(
      'ACTIVE_KEY_NOT_FOUND',
      `Active key "${keyRing.activeKeyId}" unavailable during encryption.`
    );
  }

  const iv = randomBytes(IV_BYTE_LENGTH);
  const aad = buildOutboxAad({ ...context, encKeyId: keyRing.activeKeyId });

  const cipher = createCipheriv('aes-256-gcm', key, iv, {
    authTagLength: AUTH_TAG_BYTE_LENGTH,
  });
  cipher.setAAD(aad);

  const plaintext = Buffer.from(JSON.stringify(payload), 'utf8');
  const ciphertext = Buffer.concat([cipher.update(plaintext), cipher.final()]);
  const authTag = cipher.getAuthTag();

  return {
    encryptedPayload: ciphertext.toString('base64'),
    encryptionIv: iv.toString('base64'),
    encryptionTag: authTag.toString('base64'),
    encKeyId: keyRing.activeKeyId,
  };
}

/**
 * Decrypts sensitive outbox payload strictly inside the trusted worker and verifies AAD + 128-bit GCM tag.
 */
export function decryptOutboxPayload(
  envelope: {
    encryptedPayload: string;
    encryptionIv: string;
    encryptionTag: string;
    encKeyId: string;
  },
  context: Omit<OutboxAadContext, 'encKeyId'>,
  keyRing: EncryptionKeyRing
): SensitiveOutboxPayload {
  const key = keyRing.keys.get(envelope.encKeyId);
  if (!key) {
    throw new OutboxCryptoError(
      'UNKNOWN_KEY_ID',
      `Decryption key "${envelope.encKeyId}" is unavailable in OUTBOX_ENCRYPTION_KEYS.`
    );
  }

  if (!envelope.encryptedPayload || !envelope.encryptionIv || !envelope.encryptionTag) {
    throw new OutboxCryptoError('MALFORMED_ENVELOPE', 'Encrypted payload fields are incomplete.');
  }

  const iv = Buffer.from(envelope.encryptionIv, 'base64');
  const tag = Buffer.from(envelope.encryptionTag, 'base64');
  const ciphertext = Buffer.from(envelope.encryptedPayload, 'base64');

  if (iv.length !== IV_BYTE_LENGTH) {
    throw new OutboxCryptoError('INVALID_IV_LENGTH', 'Encrypted payload IV length is invalid.');
  }
  if (tag.length !== AUTH_TAG_BYTE_LENGTH) {
    throw new OutboxCryptoError('INVALID_TAG_LENGTH', 'Encrypted payload auth tag length is invalid.');
  }
  if (ciphertext.length === 0) {
    throw new OutboxCryptoError('EMPTY_CIPHERTEXT', 'Encrypted payload ciphertext is empty.');
  }

  const aad = buildOutboxAad({ ...context, encKeyId: envelope.encKeyId });

  try {
    const decipher = createDecipheriv('aes-256-gcm', key, iv, {
      authTagLength: AUTH_TAG_BYTE_LENGTH,
    });
    decipher.setAAD(aad);
    decipher.setAuthTag(tag);
    const decrypted = Buffer.concat([decipher.update(ciphertext), decipher.final()]).toString('utf8');
    const parsed = JSON.parse(decrypted) as SensitiveOutboxPayload;

    if (!parsed || typeof parsed.to !== 'string' || !parsed.emailActionType) {
      throw new OutboxCryptoError('INVALID_DECRYPTED_PAYLOAD', 'Decrypted payload schema mismatch.');
    }
    return parsed;
  } catch (err) {
    if (err instanceof OutboxCryptoError) {
      throw err;
    }
    throw new OutboxCryptoError(
      'DECRYPTION_AUTH_FAILED',
      'AES-256-GCM decryption or authentication tag verification failed.'
    );
  }
}
