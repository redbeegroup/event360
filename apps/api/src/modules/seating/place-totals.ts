import type { Prisma } from '@prisma/client';
import type { PrismaService } from '../prisma/prisma.service';

type Db = Prisma.TransactionClient | PrismaService;

/**
 * Places for the event-wide totals: seated types count places from event_seats (comps out, as in the recount),
 * standing and unseated types count their own counters. A TABLE type on no table yet is left out: its quota counts
 * tables it cannot sell until it is assigned. `capacityPlaces` is what is on offer (available, held, reserved or
 * sold), `soldPlaces` the paid or direct-sold places.
 */
export async function placeTotals(db: Db, eventId: string): Promise<{ soldPlaces: number; capacityPlaces: number }> {
  const [seated] = await db.$queryRaw<{ capacity: number; sold: number }[]>`
    SELECT count(*) FILTER (WHERE s.status IN ('AVAILABLE', 'CHECKOUT_HOLD', 'WAITLIST_HOLD') OR (s.status = 'SOLD' AND NOT COALESCE(t.is_complimentary, false)))::int AS capacity,
      count(*) FILTER (WHERE s.status = 'SOLD' AND NOT COALESCE(t.is_complimentary, false))::int AS sold
    FROM event_seats s JOIN ticket_types tt ON tt.id = s.ticket_type_id LEFT JOIN tickets t ON t.id = s.ticket_id
    WHERE s.event_id = ${eventId}::uuid`;
  const [counted] = await db.$queryRaw<{ capacity: number; sold: number }[]>`
    SELECT COALESCE(sum(tt.quota), 0)::int AS capacity, COALESCE(sum(tt.sold), 0)::int AS sold
    FROM ticket_types tt
    WHERE tt.event_id = ${eventId}::uuid AND tt.unit <> 'TABLE' AND NOT EXISTS (SELECT 1 FROM event_seats x WHERE x.ticket_type_id = tt.id)`;
  return { soldPlaces: seated.sold + counted.sold, capacityPlaces: seated.capacity + counted.capacity };
}
