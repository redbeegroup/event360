import type { Prisma } from '@prisma/client';
import { hasRealName } from './visibility';

/**
 * Listed by default: called in the transaction that issues an order's tickets through checkout or registration
 * (free registration, free checkout, paid settle). Creates LISTED / DEFAULT only when all of these hold:
 * - the order is the person's own checkout in the app or web app (channel APP or WEB; never COMP guest tickets);
 * - the client said it showed the listed-by-default notice for this order (`listNoticeShown`; old clients never do);
 * - the event has community on and lists attendees by default;
 * - the order was created at or after `attendeeListDefaultSince` (the notice was shown under the current setting);
 * - the buyer has a real name (not empty, not phone-like);
 * - the person has no listing row for the event yet. An existing row (LISTED, HIDDEN or REMOVED) is never changed:
 *   the insert is ON CONFLICT DO NOTHING, so this also holds against a concurrent join or hide.
 * Transfers and guest tickets never call this. Returns true only when this call created the row.
 */
export async function listByDefaultIfDue(tx: Prisma.TransactionClient, orderId: string): Promise<boolean> {
  const o = await tx.order.findUnique({
    where: { id: orderId },
    select: {
      userId: true,
      eventId: true,
      channel: true,
      createdAt: true,
      listNoticeShown: true,
      user: { select: { displayName: true } },
      event: { select: { community: true, attendeeListMode: true, attendeeListDefaultSince: true } },
    },
  });
  if (!o || (o.channel !== 'APP' && o.channel !== 'WEB') || o.listNoticeShown !== true) return false;
  const e = o.event;
  if (!e.community || e.attendeeListMode !== 'DEFAULT_LISTED' || !e.attendeeListDefaultSince) return false;
  if (e.attendeeListDefaultSince.getTime() > o.createdAt.getTime()) return false;
  if (!hasRealName(o.user.displayName)) return false;
  const r = await tx.eventAttendeeListing.createMany({
    data: [{ eventId: o.eventId, userId: o.userId, state: 'LISTED', source: 'DEFAULT' }],
    skipDuplicates: true,
  });
  return r.count === 1;
}
