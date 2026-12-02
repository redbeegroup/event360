import type { Prisma, PrismaClient } from '@prisma/client';

/** Myanmar digits (U+1040–U+1049) to Latin 0–9; everything else as it is. */
export function toLatinDigits(s: string): string {
  return s.replace(/[၀-၉]/g, (d) => String(d.charCodeAt(0) - 0x1040));
}

/**
 * Normalises Myanmar mobile numbers to E.164 (+959XXXXXXX..).
 * Accepts: 09xxxxxxxxx, 959xxxxxxxxx, +959xxxxxxxxx, with spaces/dashes.
 * Returns null when the input is not a plausible Myanmar mobile number.
 */
export function normalizeMyanmarPhone(input: string): string | null {
  const digits = input.replace(/[\s\-()]/g, '');
  let national: string;
  if (/^\+959\d+$/.test(digits)) national = digits.slice(4);
  else if (/^959\d+$/.test(digits)) national = digits.slice(3);
  else if (/^09\d+$/.test(digits)) national = digits.slice(2);
  else return null;
  // Myanmar mobile subscriber numbers are 7–10 digits after the leading 9.
  if (national.length < 7 || national.length > 10) return null;
  return `+959${national}`;
}

/** Finds or creates the account for a normalised phone number (shared by ticket transfers and guest tickets). */
export function upsertUserByPhone(db: { user: Pick<PrismaClient['user'], 'upsert'> }, phone: string) {
  return db.user.upsert({
    where: { phone },
    update: {},
    create: { phone, identities: { create: { provider: 'PHONE', subject: phone } } },
  });
}

/**
 * The account for a normalised phone number, created (with its PHONE identity) if new, and its row locked (FOR NO
 * KEY UPDATE, lock order step 1), inside the caller's transaction: a request that fails later rolls the new account
 * back with everything else. INSERT … ON CONFLICT DO NOTHING makes a second request for the same new number wait for
 * the first and then use its row (or insert it, if the first rolled back) instead of failing on the unique phone.
 * A transaction that takes several locks them in phone order. Direct sales and sending places use it.
 */
export async function lockUserByPhone(tx: Prisma.TransactionClient, phone: string): Promise<string> {
  await tx.$executeRaw`
      WITH u AS (
        INSERT INTO users (id, phone, updated_at) VALUES (gen_random_uuid(), ${phone}, now())
        ON CONFLICT (phone) DO NOTHING
        RETURNING id
      )
      INSERT INTO user_identities (id, user_id, provider, subject)
      SELECT gen_random_uuid(), u.id, 'PHONE', ${phone} FROM u
      ON CONFLICT (provider, subject) DO NOTHING`;
  const [u] = await tx.$queryRaw<{ id: string }[]>`SELECT id::text AS id FROM users WHERE phone = ${phone} FOR NO KEY UPDATE`;
  return u.id;
}
