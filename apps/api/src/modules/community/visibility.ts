import { Prisma } from '@prisma/client';
import { isPhoneLike } from './names';

/** Ticket statuses that make a person a holder of an event ("usable"). */
export const USABLE_TICKET_STATUSES = ['VALID', 'CHECKED_IN'] as const;

/** 7 days: the list, people's pages and posts stay readable this long after the event ends. */
export const READABLE_AFTER_END_MS = 7 * 86400e3;

/**
 * SQL condition (on a `users` row aliased `u`): this person is visible to other holders of `eventId` right now.
 * A LISTED listing for the event, a name with at least one non-space character (the phone-like check is done in
 * application code with hasRealName on every row read), and a VALID or CHECKED_IN ticket
 * of the event. Computed at read time from listing + ticket, never from a stored flag, so a refund, void, transfer,
 * hide, removal or profile deletion hides the person (and their posts) in the same instant it commits. The event's
 * own conditions (community on, the time window) are checked by the caller (see communityWindow).
 */
export function visiblePeopleWhere(eventId: string): Prisma.Sql {
  return Prisma.sql`(
    u.display_name ~ '[^[:space:]]'
    AND EXISTS (SELECT 1 FROM event_attendee_listings l
                WHERE l.event_id = ${eventId}::uuid AND l.user_id = u.id AND l.state = 'LISTED')
    AND EXISTS (SELECT 1 FROM tickets t JOIN ticket_types tt ON tt.id = t.ticket_type_id
                WHERE t.holder_user_id = u.id AND tt.event_id = ${eventId}::uuid AND t.status IN ('VALID', 'CHECKED_IN'))
  )`;
}

/**
 * True when a display name is a real name: not null, not empty or whitespace-only, and not phone-like (names stored
 * before this feature or set through other paths were never checked). SQL cannot run isPhoneLike, so every read
 * path filters the rows of visiblePeopleWhere through this too.
 */
export const hasRealName = (s: string | null | undefined): s is string => !!s && /\S/.test(s) && !isPhoneLike(s);

/**
 * The community's time window: readable until 7 days after the end and closed at once when cancelled; posting
 * only until the end.
 */
export function communityWindow(e: { status: string; endsAt: Date }, now = new Date()): { readable: boolean; postingOpen: boolean } {
  const readable = e.status !== 'CANCELLED' && now.getTime() < e.endsAt.getTime() + READABLE_AFTER_END_MS;
  return { readable, postingOpen: readable && now.getTime() < e.endsAt.getTime() };
}
