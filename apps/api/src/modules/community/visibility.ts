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
 * of the event that the person holds or hosts (sent to a guest: a host stays listed, with their posts, while they host
 * a place; being someone's guest never creates a listing, so it lists nobody by itself; a place held from a host
 * counts only with a listing created or last set to LISTED after the place was sent, `shared_at`, so a leftover
 * listing from an earlier ticket (refunded, passed on) does not bring a real name back because a host sent that number
 * a place: the host could take it back and watch the name come and go). Computed at read time from listing + ticket, never from a stored flag, so a refund, void, transfer,
 * hide, removal or profile deletion hides the person (and their posts) in the same instant it commits. The event's
 * own conditions (community on, the time window) are checked by the caller (see communityWindow).
 */
export function visiblePeopleWhere(eventId: string): Prisma.Sql {
  return visiblePeopleOn(Prisma.sql`${eventId}::uuid`);
}

/** visiblePeopleWhere for an event given as an SQL expression (e.g. `p.event_id`, across events). */
export function visiblePeopleOn(event: Prisma.Sql): Prisma.Sql {
  return Prisma.sql`(
    u.display_name ~ '[^[:space:]]'
    AND u.display_name !~ ${OBVIOUS_PHONE_SQL}
    AND EXISTS (SELECT 1 FROM event_attendee_listings l
                WHERE l.event_id = ${event} AND l.user_id = u.id AND l.state = 'LISTED'
                  AND EXISTS (SELECT 1 FROM tickets t JOIN ticket_types tt ON tt.id = t.ticket_type_id
                              WHERE tt.event_id = ${event} AND t.status IN ('VALID', 'CHECKED_IN')
                                AND (t.host_user_id = u.id
                                     OR (t.holder_user_id = u.id AND (t.host_user_id IS NULL OR l.updated_at >= t.shared_at)))))
  )`;
}

/**
 * SQL prefilters for names (PostgreSQL regular expressions, sent as parameters). Both are exact with respect to
 * hasRealName, so they only save work:
 * - OBVIOUS_PHONE_SQL: only spaces, `+().,/-` and 6 or more ASCII or Myanmar digits. Every such name is phone-like
 *   (isPhoneLike strips those separators), so dropping it in SQL drops nothing hasRealName would keep.
 * - SURE_NAME_SQL: contains an ASCII letter or a Myanmar letter other than wa (U+1000-U+102A without U+101D).
 *   Such a name always has a non-space character and is never phone-like, so it is a real name without the check
 *   in code; only the other names (rare) are read into Node and checked with hasRealName.
 */
export const OBVIOUS_PHONE_SQL = '^[[:space:]+().,/-]*([0-9\u1040-\u1049][[:space:]+().,/-]*){6,}$';
export const SURE_NAME_SQL = '[A-Za-z\u1000-\u101C\u101E-\u102A]';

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
