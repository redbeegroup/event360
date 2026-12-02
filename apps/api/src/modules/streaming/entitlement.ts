import { Logger } from '@nestjs/common';
import { Prisma, PrismaClient } from '@prisma/client';

type Db = Pick<PrismaClient, '$executeRaw' | 'ticket'>;
const logger = new Logger('StreamEntitlement');

/**
 * SQL: the person `user` (an SQL expression for a user id) may watch the streams of `event`, by the same rule as
 * StreamingService.assertEntitled: a VALID or CHECKED_IN ticket of the event held or hosted, a membership of the
 * event's organization, or the platform admin role.
 */
export const ENTITLED_SQL = (user: Prisma.Sql, event: Prisma.Sql) => Prisma.sql`(
  EXISTS (SELECT 1 FROM tickets t JOIN ticket_types tt ON tt.id = t.ticket_type_id
          WHERE tt.event_id = ${event} AND (t.holder_user_id = ${user} OR t.host_user_id = ${user}) AND t.status IN ('VALID', 'CHECKED_IN'))
  OR EXISTS (SELECT 1 FROM organization_members m JOIN events e ON e.organization_id = m.organization_id
             WHERE e.id = ${event} AND m.user_id = ${user})
  OR EXISTS (SELECT 1 FROM users pu WHERE pu.id = ${user} AND 'PLATFORM_ADMIN' = ANY(pu.platform_roles))
)`;

/**
 * Ends the watch sessions (live channels and recordings of `eventId`) of those of `userIds` who may no longer watch
 * it: a guest whose place was taken back or sent to someone else, a holder or host of a refunded, cancelled or
 * removed place — unless they still hold or host a live ticket of the event (or are its organizer staff or an
 * admin). Their next heartbeat answers 403 at once, their media requests within the playback session cache (15 s),
 * and a new token is refused by assertEntitled. Run after the commit that took the place away; never throws (the
 * change itself has committed), so a failure is only logged.
 */
export async function endPlaybackWithoutTicket(db: Db, eventId: string, userIds: string[]): Promise<number> {
  const ids = [...new Set(userIds.filter(Boolean))];
  if (!ids.length) return 0;
  try {
    return await db.$executeRaw`
      UPDATE playback_sessions ps SET revoked_at = now()
      WHERE ps.revoked_at IS NULL AND ps.user_id = ANY(${ids}::uuid[])
        AND ps.target_id IN (SELECT c.id FROM live_channels c WHERE c.event_id = ${eventId}::uuid
                             UNION ALL SELECT a.id FROM vod_assets a WHERE a.event_id = ${eventId}::uuid)
        AND NOT ${ENTITLED_SQL(Prisma.sql`ps.user_id`, Prisma.sql`${eventId}::uuid`)}`;
  } catch (e) {
    logger.warn(`end playback: ${(e as Error).message}`);
    return 0;
  }
}

/** endPlaybackWithoutTicket for every holder and host of these (now REFUNDED / VOID) tickets, event by event. */
export async function endPlaybackForPlaces(db: Db, ticketIds: string[]): Promise<void> {
  if (!ticketIds.length) return;
  try {
    const rows = await db.ticket.findMany({ where: { id: { in: ticketIds } }, select: { holderUserId: true, hostUserId: true, ticketType: { select: { eventId: true } } } });
    const byEvent = new Map<string, string[]>();
    for (const t of rows) {
      const list = byEvent.get(t.ticketType.eventId) ?? [];
      list.push(t.holderUserId, ...(t.hostUserId ? [t.hostUserId] : []));
      byEvent.set(t.ticketType.eventId, list);
    }
    for (const [eventId, users] of byEvent) await endPlaybackWithoutTicket(db, eventId, users);
  } catch (e) {
    logger.warn(`end playback: ${(e as Error).message}`);
  }
}
