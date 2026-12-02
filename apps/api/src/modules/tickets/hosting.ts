import { Prisma } from '@prisma/client';

/**
 * Table ticket sharing: a sent place is a real ticket held by its guest, with the person who sent it recorded as
 * its host (`Ticket.hostUserId`). Limits count a place for its host ("counted owner"); access ("has a ticket")
 * accepts the holder or the host. Use these helpers instead of ad-hoc wheres.
 */

/** Places sent in one request. */
export const PLACES_PER_REQUEST = 24;
/** Places one host may send in a Myanmar day, across events (`places_sent:all:<userId>`). */
export const DAILY_PLACES_SENT = 100;
/** Texts one host may ask for in a Myanmar day, across events (`place_texts:all:<userId>`). */
export const DAILY_PLACE_TEXTS = 30;

export type PlaceState = 'NOT_SENT' | 'SENT' | 'OPENED' | 'ARRIVED' | 'GIVEN_AWAY';

/** Tickets counted against `userId`'s limits: held outright, or hosted (sent to a guest). */
export const countedFor = (userId: string): Prisma.TicketWhereInput => ({ OR: [{ holderUserId: userId, hostUserId: null }, { hostUserId: userId }] });

/** Tickets that give `userId` access to an event: held (outright or from a host) or hosted. */
export const heldOrHosted = (userId: string): Prisma.TicketWhereInput => ({ OR: [{ holderUserId: userId }, { hostUserId: userId }] });

/** SQL for the person a ticket counts for; `t` is the tickets table alias, e.g. `COUNTED_OWNER_SQL(Prisma.raw('t'))`. */
export const COUNTED_OWNER_SQL = (t: Prisma.Sql) => Prisma.sql`COALESCE(${t}.host_user_id, ${t}.holder_user_id)`;

/**
 * The state of a place as its host sees it. `GIVEN_AWAY` is not a ticket's own state (it comes from the history),
 * so it is never returned here; REFUNDED, VOID and TRANSFERRED places are left out (null).
 */
export function placeState(t: { status: string; hostUserId: string | null; openedAt: Date | null }): Exclude<PlaceState, 'GIVEN_AWAY'> | null {
  if (t.status === 'CHECKED_IN') return 'ARRIVED';
  if (t.status !== 'VALID') return null;
  if (!t.hostUserId) return 'NOT_SENT';
  return t.openedAt ? 'OPENED' : 'SENT';
}
