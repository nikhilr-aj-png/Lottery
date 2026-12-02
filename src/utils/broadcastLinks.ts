export type SupportedLinkPlatform = 'youtube' | 'instagram' | 'facebook';

export interface BroadcastLinkValidationResult {
  valid: boolean;
  hasLink: boolean;
  platform: SupportedLinkPlatform | null;
  cleanUrl: string | null;
  error?: string;
}

const ALLOWED_HOSTS: Record<SupportedLinkPlatform, readonly string[]> = {
  youtube: ['youtube.com', 'www.youtube.com', 'm.youtube.com', 'youtu.be'],
  instagram: ['instagram.com', 'www.instagram.com', 'm.instagram.com'],
  facebook: ['facebook.com', 'www.facebook.com', 'm.facebook.com', 'fb.com', 'www.fb.com', 'fb.watch'],
};

const PLATFORM_LABELS: Record<SupportedLinkPlatform, string> = {
  youtube: 'YouTube',
  instagram: 'Instagram',
  facebook: 'Facebook',
};

export function getSupportedPlatformLabel(platform: SupportedLinkPlatform | string | null | undefined): string {
  if (platform === 'youtube' || platform === 'instagram' || platform === 'facebook') {
    return PLATFORM_LABELS[platform];
  }
  return 'External';
}

export function detectPlatformFromHost(hostname: string): SupportedLinkPlatform | null {
  const host = hostname.trim().toLowerCase();
  if (!host) return null;
  for (const platform of ['youtube', 'instagram', 'facebook'] as const) {
    if (ALLOWED_HOSTS[platform].includes(host)) {
      return platform;
    }
  }
  return null;
}

/**
 * Strictly validates an optional Special Message external link against the
 * YouTube / Instagram / Facebook HTTPS allowlist. Mirrors the PostgreSQL
 * `public._validate_broadcast_link()` enforcement.
 */
export function validateBroadcastLink(
  rawUrl: string | null | undefined,
  expectedPlatform?: SupportedLinkPlatform | '' | null
): BroadcastLinkValidationResult {
  const trimmed = typeof rawUrl === 'string' ? rawUrl.trim() : '';

  if (!trimmed) {
    if (expectedPlatform) {
      return {
        valid: false,
        hasLink: false,
        platform: null,
        cleanUrl: null,
        error: `Please provide a valid ${getSupportedPlatformLabel(expectedPlatform)} HTTPS URL or clear the platform selection.`,
      };
    }
    return {
      valid: true,
      hasLink: false,
      platform: null,
      cleanUrl: null,
    };
  }

  if (trimmed.length > 1000) {
    return {
      valid: false,
      hasLink: true,
      platform: null,
      cleanUrl: null,
      error: 'Link URL exceeds maximum allowed length (1000 characters).',
    };
  }

  // Reject control characters, whitespace inside URL, or backslashes before parsing
  for (let i = 0; i < trimmed.length; i += 1) {
    const code = trimmed.charCodeAt(i);
    if (code <= 32 || code === 127 || code === 92) {
      return {
        valid: false,
        hasLink: true,
        platform: null,
        cleanUrl: null,
        error: 'Malformed URL: whitespace, backslashes, or control characters are not permitted.',
      };
    }
  }

  if (!trimmed.toLowerCase().startsWith('https://')) {
    return {
      valid: false,
      hasLink: true,
      platform: null,
      cleanUrl: null,
      error: 'Only secure https:// links from YouTube, Instagram, or Facebook are allowed.',
    };
  }

  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    return {
      valid: false,
      hasLink: true,
      platform: null,
      cleanUrl: null,
      error: 'Malformed URL. Please enter a valid https:// link.',
    };
  }

  if (parsed.protocol !== 'https:' || parsed.username || parsed.password || parsed.port) {
    return {
      valid: false,
      hasLink: true,
      platform: null,
      cleanUrl: null,
      error: 'Unsafe or malformed URL: credentials and custom ports are not permitted.',
    };
  }

  const host = parsed.hostname.toLowerCase();
  const detected = detectPlatformFromHost(host);
  if (!detected) {
    return {
      valid: false,
      hasLink: true,
      platform: null,
      cleanUrl: null,
      error: 'Unsupported domain. Only YouTube, Instagram, and Facebook links are allowed.',
    };
  }

  if (expectedPlatform && expectedPlatform !== detected) {
    return {
      valid: false,
      hasLink: true,
      platform: null,
      cleanUrl: null,
      error: `URL belongs to ${getSupportedPlatformLabel(detected)}, which does not match selected platform ${getSupportedPlatformLabel(expectedPlatform)}.`,
    };
  }

  return {
    valid: true,
    hasLink: true,
    platform: detected,
    cleanUrl: parsed.toString(),
  };
}
