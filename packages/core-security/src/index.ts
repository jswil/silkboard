/**
 * Shared input validation and safety helpers.
 *
 * These run on the client for fast feedback. The database enforces the same
 * limits with CHECK constraints, so the server never relies on the client.
 */

export const LIMITS = {
  boardTitle: 120,
  listTitle: 120,
  cardTitle: 300,
  cardDescription: 20_000,
  displayName: 80,
} as const;

export type ValidationResult = { ok: true; value: string } | { ok: false; error: string };

/** Characters that can be used to spoof text direction or hide content. */
const UNSAFE_CHARS = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F\u202A-\u202E\u2066-\u2069]/g;

/** Remove control and bidirectional-override characters and trim whitespace. */
export function cleanText(input: string): string {
  return input.normalize('NFC').replace(UNSAFE_CHARS, '').trim();
}

function validateTitle(input: unknown, max: number, label: string): ValidationResult {
  if (typeof input !== 'string') return { ok: false, error: `${label} must be text.` };
  const value = cleanText(input).replace(/\s+/g, ' ');
  if (value.length === 0) return { ok: false, error: `${label} can't be empty.` };
  if (value.length > max)
    return { ok: false, error: `${label} must be ${max} characters or fewer.` };
  return { ok: true, value };
}

export const validateBoardTitle = (v: unknown) => validateTitle(v, LIMITS.boardTitle, 'Board name');
export const validateListTitle = (v: unknown) => validateTitle(v, LIMITS.listTitle, 'List name');
export const validateCardTitle = (v: unknown) => validateTitle(v, LIMITS.cardTitle, 'Card title');
export const validateDisplayName = (v: unknown) => validateTitle(v, LIMITS.displayName, 'Name');

export function validateCardDescription(input: unknown): ValidationResult {
  if (typeof input !== 'string') return { ok: false, error: 'Description must be text.' };
  // Keep line breaks in descriptions; only strip unsafe characters.
  const value = input.normalize('NFC').replace(UNSAFE_CHARS, '');
  if (value.length > LIMITS.cardDescription) {
    return {
      ok: false,
      error: `Description must be ${LIMITS.cardDescription} characters or fewer.`,
    };
  }
  return { ok: true, value };
}

/**
 * Only http(s) and mailto links may be rendered as clickable links.
 * Blocks javascript:, data:, vbscript:, file: and similar schemes.
 */
export function isSafeLink(href: string): boolean {
  let url: URL;
  try {
    url = new URL(href.trim());
  } catch {
    return false;
  }
  return url.protocol === 'https:' || url.protocol === 'http:' || url.protocol === 'mailto:';
}

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

export function validateEmail(input: unknown): ValidationResult {
  if (typeof input !== 'string') return { ok: false, error: 'Email must be text.' };
  const value = input.trim().toLowerCase();
  if (value.length > 254 || !EMAIL.test(value)) {
    return { ok: false, error: 'Enter a valid email address.' };
  }
  return { ok: true, value };
}
