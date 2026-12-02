import type { Prisma } from '@prisma/client';
import { mmk } from '../../common/util';
import type { PrismaService } from '../prisma/prisma.service';

/** Orders that are never revenue: guest tickets (COMP) and direct sales (DIRECT, amount typed by the organizer). */
export const NOT_REVENUE: string[] = ['COMP', 'DIRECT'];
/** Places of an order line: a seated line's seats (a whole table counts its places), else its quantity. */
export const linePlaces = (i: { quantity: number; seatKeys: string[] }) => i.seatKeys.length || i.quantity;

/**
 * An event's live direct sales for the organizer's reports, apart from revenue: how many, their places and the
 * amounts the organizer typed. null when there are none (the key is then left out).
 */
export async function directSalesOfEvent(db: Prisma.TransactionClient | PrismaService, eventId: string): Promise<{ count: number; places: number; amountMmk: number } | null> {
  const [r] = await db.$queryRaw<{ n: number; places: number; amount: bigint }[]>`
    SELECT count(*)::int AS n, COALESCE(sum(o.total_mmk), 0)::bigint AS amount,
      COALESCE(sum((SELECT count(*) FROM tickets t WHERE t.order_id = o.id)), 0)::int AS places
    FROM direct_sales d JOIN orders o ON o.id = d.order_id
    WHERE d.event_id = ${eventId}::uuid AND d.cancelled_at IS NULL`;
  return r.n ? { count: r.n, places: r.places, amountMmk: mmk(r.amount) } : null;
}
