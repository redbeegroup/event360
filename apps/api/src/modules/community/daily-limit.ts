import { HttpException, HttpStatus } from '@nestjs/common';
import type { Prisma } from '@prisma/client';

/** Daily caps per person per event (Myanmar day). */
export const DAILY_PERSON_VIEWS = 300; // a holder opening people's pages (contacts)
export const DAILY_STAFF_PERSON_VIEWS = 300; // a staff member opening people's pages
export const DAILY_POSTS = 20; // new posts, so delete-and-repost cannot keep someone at the top

const MMT_MS = 6.5 * 3600e3;
const mmtDay = (d = new Date()) => new Date(d.getTime() + MMT_MS).toISOString().slice(0, 10);

type Db = Pick<Prisma.TransactionClient, '$queryRaw' | '$executeRaw'>;

/**
 * Adds `by` (one unless given; a positive whole number) to today's count for `key` (`<what>:<eventId>:<userId>`) and returns the new count.
 * Only a number is stored, never who was viewed. Inside a transaction that then fails, the count rolls back with it.
 */
export async function countToday(db: Db, key: string, by = 1): Promise<number> {
  // A count never goes down or stands still (a zero or negative `by` would let a caller undo its own limit)
  if (!Number.isInteger(by) || by <= 0) throw new Error(`countToday: by must be a positive whole number (${by})`);
  const day = mmtDay();
  const r = await db.$queryRaw<{ count: number }[]>`
    INSERT INTO community_daily_counters (key, day, count) VALUES (${key}, ${day}::date, ${by}::int)
    ON CONFLICT (key, day) DO UPDATE SET count = community_daily_counters.count + ${by}::int
    RETURNING count`;
  // Now and then, drop counts older than yesterday (they are never read again): never inside the caller's
  // transaction (the DELETE would hold its locks until the whole request commits), on the root client's own
  // connection, not awaited, and a failure is ignored
  if (Math.random() < 0.01) dropOldCounts(db, day);
  return r[0].count;
}

/** The application's root client (not a transaction), for the clean-up; `PrismaService` registers itself. */
let rootClient: Db | null = null;

/** Registers the root client used for the clean-up; returns the call that unregisters it. */
export function useForCounterCleanup(db: Db): () => void {
  rootClient = db;
  return () => {
    if (rootClient === db) rootClient = null;
  };
}

/** A transaction client has no `$transaction` of its own; the root client has. */
const isRootClient = (db: Db) => typeof (db as { $transaction?: unknown }).$transaction === 'function';

function dropOldCounts(db: Db, day: string) {
  const root = isRootClient(db) ? db : rootClient;
  if (!root) return;
  try {
    void Promise.resolve(root.$executeRaw`DELETE FROM community_daily_counters WHERE day < ${day}::date - 1`).catch(() => undefined);
  } catch {
    // best effort
  }
}

/** Today's count for `key` (0 when nothing was counted today), without counting. */
export async function countSoFar(db: Pick<Prisma.TransactionClient, '$queryRaw'>, key: string): Promise<number> {
  const r = await db.$queryRaw<{ count: number }[]>`SELECT count FROM community_daily_counters WHERE key = ${key} AND day = ${mmtDay()}::date`;
  return r[0]?.count ?? 0;
}

/** 429 with a reason code, e.g. VIEW_LIMIT or POST_LIMIT_DAY. */
export const dailyLimit = (reasonCode: string, message: string) => new HttpException({ message, reasonCode }, HttpStatus.TOO_MANY_REQUESTS);
