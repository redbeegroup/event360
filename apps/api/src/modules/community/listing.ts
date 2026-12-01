import type { Prisma } from '@prisma/client';
import { hasName } from './visibility';

/**
 * Listed by default: called in the transaction that issues an order's tickets through checkout or registration
 * (free registration, free checkout, paid settle). Creates LISTED / DEFAULT only when all of these hold:
 * - the order is the person's own checkout in the app or web app (channel APP or WEB; never COMP guest tickets);
 * - the event has community on and lists attendees by default;
 * - the order was created at or after `attendeeListDefaultSince` (the person saw the notice before checkout);
 * - the buyer has a name (null, empty or whitespace-only never is one);
 * - the person has no listing row for the event yet. An existing row (LISTED, HIDDEN or REMOVED) is never changed:
 *   the insert is ON CONFLICT DO NOTHING, so this also holds against a concurrent join or hide.
 * Transfers and guest tickets never call this.
 */
export async function listByDefaultIfDue(tx: Prisma.TransactionClient, orderId: string): Promise<void> {
  const o = await tx.order.findUnique({
    where: { id: orderId },
    select: {
      userId: true,
      eventId: true,
      channel: true,
      createdAt: true,
      user: { select: { displayName: true } },
      event: { select: { community: true, attendeeListMode: true, attendeeListDefaultSince: true } },
    },
  });
  if (!o || (o.channel !== 'APP' && o.channel !== 'WEB')) return;
  const e = o.event;
  if (!e.community || e.attendeeListMode !== 'DEFAULT_LISTED' || !e.attendeeListDefaultSince) return;
  if (e.attendeeListDefaultSince.getTime() > o.createdAt.getTime()) return;
  if (!hasName(o.user.displayName)) return;
  await tx.eventAttendeeListing.createMany({
    data: [{ eventId: o.eventId, userId: o.userId, state: 'LISTED', source: 'DEFAULT' }],
    skipDuplicates: true,
  });
}
