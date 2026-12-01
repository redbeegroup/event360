import { BadRequestException } from '@nestjs/common';

const DIGITS = /^[0-9၀-၉]+$/; // 0-9 and Myanmar digits ၀-၉

/**
 * True when a string is nothing but a phone number: once spaces, `-`, `.`, `(`, `)` and a leading `+` are removed,
 * 6 or more digits (0-9 or ၀-၉) and nothing else. A display name must never be one (the account phone is never a name).
 */
export function isPhoneLike(s: string): boolean {
  const stripped = s.trim().replace(/^\+/, '').replace(/[\s\-.()]/g, '');
  return Array.from(stripped).length >= 6 && DIGITS.test(stripped);
}

/** The account's one display name: trimmed, 1-60 characters, not phone-like. 400 otherwise. */
export function cleanDisplayName(s: unknown): string {
  if (typeof s !== 'string') throw new BadRequestException('displayName must be a string');
  const v = s.trim();
  const len = Array.from(v).length;
  if (len < 1) throw new BadRequestException('Name is required');
  if (len > 60) throw new BadRequestException('Name must be at most 60 characters');
  if (isPhoneLike(v)) throw new BadRequestException('Name cannot be a phone number');
  return v;
}
