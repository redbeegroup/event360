import { ConflictException, HttpException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { maskPhone } from '../../common/util';

/**
 * Table ticket sharing: a sent place is a real ticket held by its guest, with the person who sent it recorded as
 * its host (`Ticket.hostUserId`). Limits count a place for its host ("counted owner"); access ("has a ticket")
 * accepts the holder or the host. Use these helpers instead of ad-hoc wheres.
 */

/** Places sent in one request. */
export const PLACES_PER_REQUEST = 24;
/** Places one host may send in a Myanmar day, across events (`places_sent:all:<userId>`). */
export const DAILY_PLACES_SENT = 100;
/** Take-backs and send-tos one host may make in a Myanmar day, across events (`place_changes:all:<userId>`). */
export const DAILY_PLACE_CHANGES = 100;
/** Texts one host may ask for in a Myanmar day, across events (`place_texts:all:<userId>`). */
export const DAILY_PLACE_TEXTS = 30;
/**
 * Texts of this kind one receiving number may be asked for in a Myanmar day, across all hosts
 * (`place_texts_to:all:<guestUserId>`, one per guest per request). Counted when asked, so it tells nobody anything;
 * past it the request goes on as usual and the text is simply not sent.
 */
export const DAILY_TEXTS_PER_NUMBER = 2;
/**
 * Safety ceiling: texts of this kind the whole platform sends in a Myanmar day (`PLATFORM_TEXTS_KEY`). Counted when
 * a text is about to be sent; past it texts are silently not sent (one warning line a day), requests still succeed.
 */
export const PLATFORM_DAILY_PLACE_TEXTS = 500;
export const PLATFORM_TEXTS_KEY = 'place_texts:platform';
/** A guest a text was asked for, for one place: the text goes only while that guest still holds that place. */
export interface PlaceTextAsk {
  ticketId: string;
  guestId: string;
}

/**
 * Who sent a ticket on, as the organizer's lists name them ("Guest of …"): for a guest (complimentary) ticket the
 * organizer's own name for that guest, else the host's profile name, else their masked number. A bought ticket has
 * no organizer guest name. The door has its own rule (`CheckinService`) and does not use this.
 */
export function guestOfName(t: { isComplimentary: boolean; guestName: string | null }, host: { displayName: string | null; phone: string | null }): string {
  return (t.isComplimentary && t.guestName) || host.displayName || maskPhone(host.phone) || '';
}

export type PlaceState = 'NOT_SENT' | 'SENT' | 'OPENED' | 'ARRIVED' | 'GIVEN_AWAY';

/** Tickets that still count or give access: VALID or CHECKED_IN (a VOID, REFUNDED or TRANSFERRED ticket never does). */
const LIVE: Prisma.TicketWhereInput = { status: { in: ['VALID', 'CHECKED_IN'] } };

/** Live tickets counted against `userId`'s limits: held outright, or hosted (sent to a guest). */
export const countedFor = (userId: string): Prisma.TicketWhereInput => ({ ...LIVE, OR: [{ holderUserId: userId, hostUserId: null }, { hostUserId: userId }] });

/** Live tickets that give `userId` access to an event: held (outright or from a host) or hosted. */
export const heldOrHosted = (userId: string): Prisma.TicketWhereInput => ({ ...LIVE, OR: [{ holderUserId: userId }, { hostUserId: userId }] });

/**
 * SQL for the person a ticket counts for; `t` is the tickets table alias, e.g. `COUNTED_OWNER_SQL(Prisma.raw('t'))`.
 * An expression, not a filter: add `LIVE_SQL(t)` (or use `COUNTED_FOR_SQL`) so a VOID ticket never counts.
 */
export const COUNTED_OWNER_SQL = (t: Prisma.Sql) => Prisma.sql`COALESCE(${t}.host_user_id, ${t}.holder_user_id)`;
/** SQL filter: the ticket is VALID or CHECKED_IN. */
export const LIVE_SQL = (t: Prisma.Sql) => Prisma.sql`${t}.status IN ('VALID', 'CHECKED_IN')`;
/** SQL filter: a live ticket counted for `userId` (the SQL twin of `countedFor`). */
export const COUNTED_FOR_SQL = (t: Prisma.Sql, userId: string) => Prisma.sql`(${COUNTED_OWNER_SQL(t)} = ${userId}::uuid AND ${LIVE_SQL(t)})`;

/**
 * SQL: the ticket's current holder got the place through a host: hosted now, or given away fully to them (a RELEASE
 * row to the current holder). Their number is one a host typed, which the organizer never had. `t` is the tickets alias.
 */
export const CAME_THROUGH_HOST_SQL = (t: Prisma.Sql) =>
  Prisma.sql`(${t}.host_user_id IS NOT NULL OR EXISTS (SELECT 1 FROM ticket_transfers x WHERE x.ticket_id = ${t}.id AND x.to_user_id = ${t}.holder_user_id AND x.kind = 'RELEASE'))`;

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

/** What a change of hands read about a place before changing it; the update only lands if all of it still holds. */
export interface PlaceRead {
  id: string;
  eventId: string;
  holderUserId: string;
  hostUserId: string | null;
  qrVersion: number;
}

/** What a change of hands writes. `bumpQr`: QR version + 1 (the old code stops); `countPass`: transferCount + 1. */
export interface PlaceChange {
  holderUserId?: string;
  hostUserId?: string | null;
  shareName?: string | null;
  sharedAt?: Date | null;
  openedAt?: Date | null;
  groupsOverridden?: false;
  bumpQr?: true;
  countPass?: true;
}

export const placeChanged = () => new ConflictException({ message: 'This place changed meanwhile; please refresh', reasonCode: 'PLACE_CHANGED' });

/**
 * The one way a place changes hands (send, take back, release): a conditional update on everything that was read —
 * id, still VALID, the same holder, the same host (or none), the same QR version, the same event. Zero rows means
 * a refund, a removal, a door scan or another request got there first: it throws (`onMiss`'s answer, else
 * 409 PLACE_CHANGED), so the caller's transaction rolls back whole. Returns what now holds.
 */
export async function changeHands(tx: Prisma.TransactionClient, read: PlaceRead, change: PlaceChange, onMiss?: () => Promise<HttpException>): Promise<PlaceRead> {
  const { bumpQr, countPass, ...fields } = change;
  const n = await tx.ticket.updateMany({
    where: { id: read.id, status: 'VALID', holderUserId: read.holderUserId, hostUserId: read.hostUserId, qrVersion: read.qrVersion, ticketType: { eventId: read.eventId } },
    data: { ...fields, ...(bumpQr ? { qrVersion: { increment: 1 } } : {}), ...(countPass ? { transferCount: { increment: 1 } } : {}) },
  });
  if (n.count !== 1) throw onMiss ? await onMiss() : placeChanged();
  return {
    ...read,
    holderUserId: change.holderUserId ?? read.holderUserId,
    hostUserId: change.hostUserId === undefined ? read.hostUserId : change.hostUserId,
    qrVersion: read.qrVersion + (bumpQr ? 1 : 0),
  };
}

/**
 * The organizer's optional cut-off for changes to shared places: from `startsAt - hours` on (inclusive, and for the
 * whole run) a host can no longer take a place back or send it to someone else. Null hours = off, always open.
 * Sending an unsent place, renaming a guest and giving a place away fully are never affected.
 */
type CutOff = { startsAt: Date; placeChangesCloseHours: number | null };
export function changesCloseAt(e: CutOff): Date | null {
  return e.placeChangesCloseHours === null ? null : new Date(e.startsAt.getTime() - e.placeChangesCloseHours * 3600e3);
}
export function changesClosed(e: CutOff, now: Date = new Date()): boolean {
  const at = changesCloseAt(e);
  return at !== null && now.getTime() >= at.getTime();
}
export const changesClosedError = () => new ConflictException({ message: 'Changes to sent places are closed for this event', reasonCode: 'PLACE_CHANGES_CLOSED' });
