import { BadRequestException } from '@nestjs/common';

const MY_ZERO = '၀'; // ၀ Myanmar digit zero
const MY_WA = 'ဝ'; // ဝ Myanmar letter wa, typed as a zero by many people
const DIGIT_RUN = /[\p{Nd}ဝ]+/gu;

/**
 * True when a string is nothing but a phone number. It is normalised first (NFKC folds full-width digits, format
 * characters such as zero-width spaces are dropped, every punctuation / space / symbol character counts as a
 * separator, and a Myanmar letter wa inside a run of digits counts as a zero); what is left must be 6 or more digits
 * and nothing else. A display name must never be one (the account phone is never a name).
 */
export function isPhoneLike(s: string): boolean {
  const t = s
    .normalize('NFKC')
    .replace(/[\p{Cf}\p{Cc}\p{M}\p{P}\p{Z}\p{S}]/gu, '') // marks are invisible padding here
    .replace(DIGIT_RUN, (run) => (/\p{Nd}/u.test(run) ? run.split(MY_WA).join(MY_ZERO) : run));
  return Array.from(t).length >= 6 && /^\p{Nd}+$/u.test(t);
}

/**
 * Free text a person types: no control characters (NUL, newlines, tabs), no invisible format characters (bidi
 * overrides, zero-width space...) except the zero-width (non-)joiners Myanmar shaping needs. 400 otherwise.
 */
export function assertPlainText(s: string, what: string): void {
  // U+034F and the variation selectors are invisible combining marks (used to pad a phone number); other marks,
  // which Myanmar text is full of, are fine
  if (/[\p{Cc}\p{Cf}\u2028\u2029\u034f\ufe00-\ufe0f\u{e0100}-\u{e01ef}]/u.test(s.replace(/[\u200c\u200d]/g, ''))) {
    throw new BadRequestException(`${what} contains characters that are not allowed`);
  }
}

/** The account's one display name: trimmed, 1-60 characters, plain text, not phone-like. 400 otherwise. */
export function cleanDisplayName(s: unknown): string {
  if (typeof s !== 'string') throw new BadRequestException('displayName must be a string');
  const v = s.trim();
  const len = Array.from(v).length;
  if (len < 1) throw new BadRequestException('Name is required');
  if (len > 60) throw new BadRequestException('Name must be at most 60 characters');
  assertPlainText(v, 'Name');
  if (isPhoneLike(v)) throw new BadRequestException('Name cannot be a phone number');
  return v;
}
